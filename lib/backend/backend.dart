import 'dart:async';

import '../local/diff_parse.dart' show parseCombinedDiff;
import '../local/git_repo.dart' show GitException;
import '../rpc/client.dart';
import '../timing/ui_timing.dart';
import 'models.dart';
import 'repo_backend.dart';

/// The relay is older than the call (`remote_branches`, `fetch_start`, `fast_forward`): the UI shows
/// no remote sections and turns auto-fetch off.
class RelayLacks implements Exception {
  RelayLacks(this.fn);
  final String fn;
  @override
  String toString() => 'the relay has no nvimos.git.$fn; update it';
}

/// The backend plugin, relay (`~/es/nvimos-poc-backend`), over one RPC connection. It is both the
/// [RepoBackend] and the [EditorSession]: the editor is the Neovim the plugin runs in.
class NvimBackend implements RepoBackend, EditorSession {
  NvimBackend._(this.rpc, this.chan) {
    _sub = rpc.notifications.listen((n) {
      if (n.method == 'nvimos' && n.args.isNotEmpty) handleEvent(asMap(n.args[0]));
    });
  }

  final NvimRpc rpc;
  final int chan;
  late final StreamSubscription<RpcNotification> _sub;
  final _events = StreamController<NvimEvent>.broadcast();
  final _seq = <String, int>{};
  final _resyncing = <String>{};

  static const apiVersion = 1;

  /// Connect and check the plugin; fails after [timeout] when the peer accepts but never answers
  /// (a hung Neovim, or another program on the port). The socket is closed on every failure.
  /// [cancelled] completing closes the socket too, so a request still waiting on it fails at once.
  static Future<NvimBackend> connect(String host, int port,
      {Duration timeout = const Duration(seconds: 8), Future<void>? cancelled}) async {
    final rpc = await NvimRpc.connect(host, port, timeout: timeout, cancelled: cancelled);
    cancelled?.then((_) => rpc.close());
    try {
      return await _handshake(rpc).timeout(timeout);
    } on NvimError catch (e) {
      await rpc.close();
      if (e.message.contains("module 'nvimos' not found")) {
        throw NvimError('connect', 'the nvimos plugin is not loaded in this Neovim');
      }
      rethrow;
    } catch (_) {
      await rpc.close();
      rethrow;
    }
  }

  static Future<NvimBackend> _handshake(NvimRpc rpc) async {
    final info = asList(await rpc.request('nvim_get_api_info'));
    final b = NvimBackend._(rpc, intOr(info.first));
    final v = await b._lua('nvimos', 'version');
    if (v != apiVersion) {
      throw NvimError('version', 'backend API v$v, this app speaks v$apiVersion');
    }
    return b;
  }

  /// One RPC stream with its seq and resync; [events] and [cursors] are its two owners' views.
  Stream<NvimEvent> get allEvents => _events.stream;

  @override
  Stream<NvimEvent> get events => _events.stream.where((e) => e.domain == 'git' || e.domain == 'jobs');

  @override
  Stream<Cursor> get cursors => _events.stream
      .where((e) => e.domain == 'windows' && e.reason != 'win_closed')
      .map((e) => Cursor(e.reason == 'snapshot' ? asMap(e.data['current']) : e.data));

  /// The relay's planning watcher (`nvimos.domain.git`, libuv) sends its paths with the `git`
  /// hint: reason `files` (relative to the planning folder) and `write` (a saved buffer, absolute).
  /// A resync or a move to another repo may have lost some: everything.
  @override
  Stream<PlanningChange> get planningChanges =>
      _events.stream.where((e) => e.domain == 'git').expand(planningOf);

  /// The planning change a `git` event carries, if any. Public for tests.
  static Iterable<PlanningChange> planningOf(NvimEvent e) {
    if (e.reason == 'snapshot' || e.reason == 'repo') return const [PlanningChange.all()];
    final why = asList(e.data['why']).map(str).toSet();
    if (!why.contains('files') && !why.contains('write')) return const [];
    final paths = asList(e.data['paths']).map(str).toSet();
    return paths.isEmpty ? const [] : [PlanningChange(paths)];
  }

  @override
  Future<void> get done => rpc.done;

  /// Every backend call goes through here, so each one is timed as `rpc <module>.<fn>`.
  Future<Object?> _lua(String module, String fn, [List<Object?> args = const []]) =>
      UiTiming.instance.time('rpc $module.$fn', () => rpc.lua("return require('$module').$fn(...)", args));

  /// Subscribe; returns each domain's snapshot. Events after it arrive on [events] / [cursors].
  Future<Map<String, Map<String, Object?>>> attach(List<String> domains) async {
    final r = asMap(
      await _lua('nvimos', 'attach', [
        {'chan': chan, 'domains': domains},
      ]),
    );
    final seq = asMap(r['seq']);
    final snaps = asMap(r['snapshot']);
    for (final d in domains) {
      _seq[d] = intOr(seq[d]);
    }
    return {for (final d in domains) d: asMap(snaps[d])};
  }

  /// Order events per domain: drop stale ones, resync on a gap. Public for tests.
  void handleEvent(Map<String, Object?> ev) {
    final domain = str(ev['domain']);
    final seq = intOr(ev['seq']);
    final last = _seq[domain];
    if (last == null || _resyncing.contains(domain) || seq <= last) return;
    if (seq != last + 1) {
      _resync(domain);
      return;
    }
    _seq[domain] = seq;
    _events.add(NvimEvent(domain, str(ev['reason']), seq, ev));
  }

  Future<void> _resync(String domain) async {
    _resyncing.add(domain);
    try {
      final r = asMap(await _lua('nvimos', 'resync', [domain]));
      _seq[domain] = intOr(r['seq']);
      _events.add(NvimEvent(domain, 'snapshot', intOr(r['seq']), asMap(r['snapshot'])));
    } catch (_) {
      // Connection gone; nothing to resync.
    } finally {
      _resyncing.remove(domain);
    }
  }

  @override
  Future<void> close() async {
    await _sub.cancel();
    await _events.close();
    await rpc.close();
  }

  // Editor ------------------------------------------------------------------------------------

  @override
  Future<List<String>> getText(int buf) async =>
      asList(asMap(await _lua('nvimos', 'get_text', [buf]))['lines']).map(str).toList();

  @override
  Future<void> open(String path, int line) => _lua('nvimos', 'open', [path, line, 0]);

  @override
  Future<void> show(String rev, String path, int line) => _lua('nvimos', 'show', [rev, path, line, 0]);

  // Git ---------------------------------------------------------------------------------------

  Future<Object?> _git(String fn, [List<Object?> args = const []]) => _lua('nvimos.git', fn, args);

  @override
  Future<Branches> branches() async => Branches(asMap(await _git('branches')));
  @override
  Future<List<String>> tags() async => asList(await _git('tags')).map(str).toList();
  /// A relay older than the call answers a Lua error ("a nil value"); that becomes [RelayLacks].
  Future<Object?> _newGit(String fn, [List<Object?> args = const []]) => _newLua('nvimos.git', fn, args);

  Future<Object?> _newLua(String module, String fn, List<Object?> args) async {
    try {
      return await _lua(module, fn, args);
    } on NvimError catch (e) {
      if (e.message.contains('a nil value') && e.message.contains(fn)) throw RelayLacks(fn);
      rethrow;
    }
  }

  @override
  Future<RemoteBranches> remoteBranches() async => RemoteBranches(asMap(await _newGit('remote_branches')));

  /// How often a running fetch is asked whether it is done.
  Duration fetchPoll = const Duration(milliseconds: 150);

  /// The relay runs the fetch processes without blocking Neovim (`fetch_start`), and Ops asks
  /// `fetch_poll` until it is done: an RPC cannot be answered later from Lua.
  @override
  Future<FetchResult> fetch({String? remote}) async {
    final id = await _newGit('fetch_start', [remote]);
    while (true) {
      final r = asMap(await _git('fetch_poll', [id]));
      if (r['done'] == true) {
        final res = FetchResult(r);
        final total = intOr(r['total'], 1);
        if (res.failed.isNotEmpty && res.failed.length >= total) {
          throw StateError(res.failed.entries.map((e) => '${e.key}: ${e.value}').join('\n'));
        }
        return res;
      }
      await Future<void>.delayed(fetchPoll);
    }
  }

  @override
  Future<String?> fastForward(String branch, {CheckoutHow? how}) async {
    final r = await _newGit('fast_forward', [branch, if (how != null) how.name]);
    return r is String ? r : null; // an older relay returns true
  }
  @override
  Future<List<Commit>> log(String base, String head) async =>
      asList(await _git('log', [base, head])).map((e) => Commit(asMap(e))).toList();
  @override
  Future<List<BranchCommit>> branchMessages(String base, {int limit = 5000}) async =>
      asList(await _git('branch_messages', [base, limit])).map((e) => BranchCommit(asMap(e))).toList();
  @override
  Future<Set<String>> merged(String base) async => asList(await _git('merged', [base])).map(str).toSet();
  @override
  Future<List<Worktree>> worktrees() async =>
      [for (final e in asList(await _git('worktrees', const []))) Worktree.from(asMap(e))];
  @override
  Future<List<String>> worktreeChanges(String path) async =>
      asList(await _git('worktree_changes', [path])).map(str).toList();
  @override
  Future<void> detachWorktree(String path) async {
    await _git('detach_worktree', [path]);
  }
  @override
  Future<List<GraphCommit>> graph({
    int limit = 500,
    int skip = 0,
    String since = '',
    String path = '',
    List<String> revs = const [],
  }) async {
    final opts = {'skip': skip, 'since': since, 'path': path, 'revs': revs};
    return asList(await _git('graph', [limit, opts])).map((e) => GraphCommit(asMap(e))).toList();
  }

  /// A combined diff comes back as git's text (`raw`) and is parsed here, as the local backend does.
  @override
  Future<CommitInfo> commitInfo(String sha, {bool combined = false}) async {
    final m = asMap(await _git('commit_info', [sha, combined]));
    final info = CommitInfo(m);
    final raw = m['raw'];
    return raw is String ? CommitInfo.withFiles(info, parseCombinedDiff(raw), combined: true) : info;
  }
  @override
  Future<PrDiff> diff(String base, String head) async => PrDiff(asMap(await _git('diff', [base, head])));
  @override
  Future<Status> status() async => Status(asMap(await _git('status')));
  @override
  Future<DiffFile?> diffFile(String path, {required bool staged, bool? untracked}) async {
    final r = await _git('diff_file', [path, staged]);
    return r is Map ? DiffFile(asMap(r)) : null;
  }

  /// A relay older than `diff_all` has none: the files load one by one.
  @override
  Future<List<DiffFile>?> diffAll({required bool staged}) async {
    try {
      return asList(await _newGit('diff_all', [staged])).map((e) => DiffFile(asMap(e))).toList();
    } on RelayLacks {
      return null;
    }
  }

  @override
  Future<void> stage(String path) => _git('stage', [path]);
  @override
  Future<void> unstage(String path) => _git('unstage', [path]);
  @override
  Future<void> discard(String path) => _git('discard', [path]);
  @override
  Future<void> stageHunk(String path, Hunk h) => _git('stage_hunk', [path, h.ref]);
  @override
  Future<void> unstageHunk(String path, Hunk h) => _git('unstage_hunk', [path, h.ref]);
  // [Hunk.shownRef] adds a `lines` list to the old `ref` payload, so the relay must read it: an
  // older relay ignores the lines and discards the hunk by position. The relay is `nvimos/nvim`,
  // outside this repository, so version-gate the payload there if it lands before the relay does.
  @override
  Future<void> discardHunk(String path, Hunk h) => _git('discard_hunk', [path, h.shownRef]);
  @override
  Future<void> checkout(String branch, {CheckoutHow? how}) => _git('checkout', [branch, if (how != null) how.name]);

  @override
  Future<void> checkoutTracking(String remoteRef, String name, {CheckoutHow? how}) =>
      _newGit('checkout_tracking', [remoteRef, name, if (how != null) how.name]);
  @override
  Future<MergeOutcome> merge(String base, String head, {MergeHow how = MergeHow.refuse}) async =>
      MergeOutcome.from(await _git('merge', [base, head, how.name]));
  @override
  Future<String> rebase(String base, String head) async => str(await _git('rebase', [base, head]));
  @override
  Future<String> mergeRebase(String base, String head) async => str(await _lua('nvimos.merge', 'rebase', [base, head]));
  @override
  Future<String> commit(String message) async => str(await _git('commit', [message]));

  /// A relay without `merge.check` (older than the merge choices): nothing to ask, the merge itself
  /// refuses a dirty folder as it always did.
  @override
  Future<MergeCheck> mergeCheck(String base, String head, [String? path]) async {
    try {
      return MergeCheck.from(asMap(await _lua('nvimos.merge', 'check', [base, head, path])));
    } catch (_) {
      return const MergeCheck();
    }
  }

  @override
  Future<void> openBufferInTab(int buf) => _lua('nvimos.merge', 'open_buffer', [buf]);

  @override
  Future<List<String>> mergePreflight(String base, String head) async =>
      asList(await _lua('nvimos.merge', 'preflight', [base, head])).map(str).toList();
  @override
  Future<MergeStart> mergeStart(String base, String head) async =>
      MergeStart(asMap(await _lua('nvimos.merge', 'start', [base, head])));

  /// A relay without it cannot tell: the user is asked before every start.
  @override
  Future<MergeWaiting?> mergeWaiting(String base, String head) async {
    try {
      final r = await _newLua('nvimos.merge', 'waiting', [base, head]);
      return r is Map ? MergeWaiting.from(asMap(r)) : null;
    } on RelayLacks {
      return const MergeWaiting.unknown();
    }
  }

  /// Null on a relay without it: the dialog says it cannot list them.
  @override
  Future<List<String>?> checkoutOverwrites(String ref) async {
    try {
      return asList(await _newGit('checkout_overwrites', [ref])).map(str).toList();
    } on RelayLacks {
      return null;
    }
  }

  @override
  Future<List<String>?> rebaseOverwrites(String base, String head) async {
    try {
      return asList(await _newGit('rebase_overwrites', [base, head])).map(str).toList();
    } on RelayLacks {
      return null;
    }
  }

  @override
  Future<List<String>?> mergeWork(String path) async {
    try {
      final r = await _newLua('nvimos.merge', 'work', [path]);
      return r == null ? null : asList(r).map(str).toList();
    } on RelayLacks {
      return null;
    }
  }

  @override
  Future<List<String>> mergeUnmerged(String path) async =>
      asList(await _lua('nvimos.merge', 'unmerged', [path])).map(str).toList();
  @override
  Future<List<ConflictHunk>> mergeHunks(String path, String file) async =>
      asList(await _lua('nvimos.merge', 'hunks', [path, file])).map((e) => ConflictHunk(asMap(e))).toList();
  @override
  Future<void> mergePick(String path, String file, int index, String side) =>
      _lua('nvimos.merge', 'pick', [path, file, index + 1, side]);
  @override
  Future<void> mergeAdd(String path, String file) => _lua('nvimos.merge', 'add', [path, file]);
  @override
  Future<MergeSides> mergeSides(String path, String file) async =>
      throw GitException('nvimos: the relay has no merge view yet; open the repository in local mode');
  @override
  Future<void> mergeWrite(String path, String file, String text) async =>
      throw GitException('nvimos: the relay has no merge view yet; open the repository in local mode');
  @override
  Future<MergeOutcome> mergeFinish(String base, String head, String path, {MergeHow how = MergeHow.refuse}) async =>
      MergeOutcome.from(await _lua('nvimos.merge', 'finish', [base, head, path, how.name]));
  /// The relay has no merge steps yet (OpenSpec change `ops-merge-finish-split`): Finish only.
  static const _noSteps = 'nvimos: the relay cannot commit a merge apart from finishing it yet; use finish, '
      'or open the repository in local mode';

  @override
  Future<String> mergeCommit(String base, String head, String path) async {
    try {
      return str(await _newLua('nvimos.merge', 'commit', [base, head, path]));
    } on RelayLacks {
      throw GitException(_noSteps);
    }
  }

  @override
  Future<MergeOutcome> mergeInto(String base, String head, String path, {MergeHow how = MergeHow.refuse}) async {
    try {
      return MergeOutcome.from(await _newLua('nvimos.merge', 'into', [base, head, path, how.name]));
    } on RelayLacks {
      throw GitException(_noSteps);
    }
  }

  @override
  Future<String> mergeRebaseCommitted(String base, String head, String path) async {
    try {
      return str(await _newLua('nvimos.merge', 'rebase_committed', [base, head, path]));
    } on RelayLacks {
      throw GitException(_noSteps);
    }
  }

  @override
  Future<BackStep> mergeBack(String base, String head, String path, BackWay way) async => throw GitException(_noSteps);

  @override
  Future<BackStep> mergeBackContinue(String base, String head, String path) async => throw GitException(_noSteps);

  @override
  Future<void> mergeBackAbort(String head, String path) async => throw GitException(_noSteps);

  @override
  Future<void> mergeAbort(String path) => _lua('nvimos.merge', 'abort', [path]);

  // Files (Tasks mode) ------------------------------------------------------------------------

  Future<Object?> _files(String fn, [List<Object?> args = const []]) => _lua('nvimos.files', fn, args);

  @override
  Future<List<FileEntry>> listFiles(List<String> dirs) async =>
      asList(await _files('list', [dirs])).map((e) => FileEntry(asMap(e))).toList();
  @override
  Future<List<FileText>> readFiles(List<String> paths) async =>
      paths.isEmpty ? [] : asList(await _files('read', [paths])).map((e) => FileText(asMap(e))).toList();
  @override
  Future<void> setLines(String path, List<LineEdit> edits) =>
      _files('set_lines', [path, edits.map((e) => e.toMap()).toList()]);
  @override
  Future<void> move(String from, String to) => _files('move', [from, to]);
  @override
  Future<void> create(String path, List<String> lines) => _files('create', [path, lines]);

  @override
  Future<bool> pathExists(String path) async => await _files('path_exists', [path]) == true;

  @override
  Future<List<int>?> readBytes(String path) async {
    final v = await _files('read_bytes', [path]);
    if (v == null) return null;
    return [for (final b in asList(v)) b is int ? b : (b as num).toInt()];
  }

  @override
  Future<void> writeBytes(String path, List<int> bytes) => _files('write_bytes', [path, bytes]);

  @override
  Future<void> deleteFile(String path) => _files('delete_file', [path]);

  // Ignore files --------------------------------------------------------------------------------

  Future<Object?> _ignore(String fn, [List<Object?> args = const []]) =>
      _lua('nvimos.gitignore', fn, args);

  static IgnoreFileRef? _ignoreRef(Object? v) => v is Map ? IgnoreFileRef.fromMap(asMap(v)) : null;

  @override
  Future<IgnoreSnapshot> loadIgnorePanes({IgnoreFileRef? selected}) async {
    final r = asMap(await _ignore('load', [if (selected != null) selected.toMap()]));
    return IgnoreSnapshot(
      files: asList(r['files']).map((e) => IgnoreFileRef.fromMap(asMap(e))).toList(),
      selected: _ignoreRef(r['selected']),
      text: r['text'] is String ? r['text'] as String : null,
    );
  }

  @override
  Future<List<IgnoreFileRef>> untrackedIgnoreFiles() async =>
      asList(await _ignore('untracked')).map((e) => IgnoreFileRef.fromMap(asMap(e))).toList();

  @override
  Future<String> readIgnoreFile(IgnoreFileRef file) async => str(await _ignore('read', [file.toMap()]));

  @override
  Future<List<IgnoreAppend>> appendIgnoreLines(IgnoreFileRef file, List<String> patterns) async =>
      asList(await _ignore('append', [file.toMap(), patterns]))
          .map((e) => str(e) == 'duplicate' ? IgnoreAppend.duplicate : IgnoreAppend.added)
          .toList();

  @override
  Future<bool> replaceIgnoreLine(
    IgnoreFileRef file,
    int number,
    String expected,
    String? replacement,
  ) async => await _ignore('replace', [file.toMap(), number, expected, replacement]) == true;

  @override
  Future<void> insertIgnoreLine(IgnoreFileRef file, int number, String text) async =>
      _ignore('insert', [file.toMap(), number, text]);

  @override
  Future<void> createIgnoreFile(IgnoreFileRef file) async => _ignore('create', [file.toMap()]);

  // Jobs ---------------------------------------------------------------------------------------

  @override
  Future<int> startJob(String cmd, List<String> args, {String? stdin, String? label}) async => intOr(
    await _lua('nvimos.jobs', 'start', [
      cmd,
      args,
      {'stdin': ?stdin, 'label': ?label},
    ]),
  );

  @override
  Future<void> cancelJob(int id) => _lua('nvimos.jobs', 'cancel', [id]);

  @override
  Future<CliResult> cli(String cmd, List<String> args) async => CliResult(asMap(await _files('cli', [cmd, args])));

  // Directories --------------------------------------------------------------------------------

  @override
  Future<StartDirs> dirs() async => StartDirs(asMap(await _lua('nvimos.dirs', 'list')));

  /// `:cd` there; returns the new cwd.
  @override
  Future<String> cd(String path) async => str(await _lua('nvimos.dirs', 'set', [path]));

  @override
  Future<Tracking> tracking() async => Tracking(asMap(await _lua('nvimos.tracking', 'info')));

  @override
  Future<String?> pluginRoot() async {
    final r = await _lua('nvimos.dirs', 'plugin_root');
    return r is String ? r : null;
  }
}
