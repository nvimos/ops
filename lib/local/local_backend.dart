import 'dart:async';
import 'dart:io';

import '../backend/models.dart';
import '../backend/repo_backend.dart';
import 'diff_parse.dart';
import 'files.dart';
import 'git_repo.dart';
import 'ignored_paths.dart';
import 'jobs.dart';
import 'local_ignore.dart';
import 'local_merges.dart';
import 'local_planning.dart';
import 'local_status.dart';
import 'local_worktrees.dart';
import 'merge_beside.dart';
import 'paths.dart';
import 'planning_watcher.dart';
import 'repo.dart';
import 'repo_watcher.dart';
import 'system.dart';

/// The repository without an editor: git, files, jobs and tracking through the
/// local seams. Read-only for now; staging and commits arrive in TASK-163.
class LocalBackend with LocalMergeCalls, LocalWorktreeCalls implements RepoBackend {
  LocalBackend._(this.root, this.repo, this.files, this.jobs) {
    _planning = LocalPlanning(
      rootOf: () => root,
      tracking: () => files.tracking(),
      isClosed: () => _closed,
    );
  }

  /// Absolute working-tree root, with forward slashes.
  @override
  String root;

  @override
  Repo repo;
  LocalFiles files;
  LocalJobs jobs;

  /// Where merge worktrees go (`<mergeTemp>/nvimos-ops/<repo>/merge-<branch>`); null: `%TEMP%`.
  /// Tests set a folder of their own.
  String? mergeTemp;

  /// Whether a new merge worktree goes beside the main checkout (Settings: Merge worktrees); the
  /// session reads it from the settings at each merge.
  bool Function() mergeBeside = () => false;

  @override
  LocalMerge get merges => LocalMerge(root, repo.git, tempRoot: mergeTemp, beside: mergeBeside());
  LocalStatus get _status => LocalStatus(root, repo, _git);
  LocalIgnore get _ignore => LocalIgnore(root, repo);
  late final LocalPlanning _planning;

  final _events = StreamController<NvimEvent>.broadcast();
  final _done = Completer<void>();
  int _jobSeq = 0;
  int _noticeSeq = 0;
  bool _closed = false;

  /// Open the repository at [path].
  static Future<LocalBackend> open(
    String path, {
    ProcessRunner? runner,
  }) async {
    final repo = await Repo.open(path, runner: runner ?? const SystemProcessRunner());
    final root = canonicalPath(repo.path);
    LocalBackend? backend;
    final localJobs = LocalJobs(root, onEvent: (job) => backend?._onJob(job));
    backend = LocalBackend._(root, repo, LocalFiles(root), localJobs);
    repo.git.onHooks = backend._onHooks;
    return backend;
  }

  @override
  Stream<NvimEvent> get events => _events.stream;

  @override
  Future<void> get done => _done.future;

  RepoWatcher? _watcher;
  StreamSubscription<RepoChange>? _watchSub;
  final _mergeWatchers = <String, ({RepoWatcher watcher, StreamSubscription<RepoChange> sub})>{};
  int _gitSeq = 0;

  /// The watcher of this repository while [watch] is on; History subscribes to its `changes` for
  /// refs, the same signal the git events come from.
  RepoWatcher? get watcher => _watcher;

  /// What git ignores here: the watcher drops writes there, so a home folder whose `.gitignore`
  /// leaves out `AppData/` doesn't reload on every app's write (TASK-250).
  late final ignoredPaths = IgnoredPaths(() async => IgnoredPaths.parse(
      (await _git(['ls-files', '--others', '--ignored', '--exclude-standard', '--directory', '-z'])).stdout));

  /// Start the repository watcher: what changes on disk (an edit, a commit in a terminal) arrives
  /// on [events] as a `git` event, the one the Neovim backend raises, once per burst. Stops with
  /// [close]. [watcher] is for tests.
  void watch({RepoWatcher? watcher}) {
    if (_closed || _watcher != null) return;
    unawaited(ignoredPaths.reload());
    final w = _watcher = watcher ?? RepoWatcher(root, ignored: ignoredPaths.contains);
    _watchSub = w.changes.listen((c) {
      if (_closed) return;
      if (IgnoredPaths.touchesRules(c.paths)) unawaited(ignoredPaths.reload());
      _planning.fromRepo(c.paths);
      _events.add(NvimEvent('git', 'changed', ++_gitSeq, {
        'cwd': root,
        'root': root,
        'head': w.head(),
        'detached': w.detached(),
        'paths': [...c.paths],
        'refs': c.refs,
        'index': c.index,
      }));
    });
  }

  // The merge worktree is watched on its own: the main watcher sees its index under `.git/worktrees`,
  // not edits to the files in it. Its changes arrive as git hints, so the open conflict refreshes.
  void _watchMerge(String path) {
    if (_closed) return;
    final normalized = canonicalPath(path);
    if (_mergeWatchers.containsKey(normalized)) return;
    final watcher = RepoWatcher(normalized);
    final sub = watcher.changes.listen((c) {
      if (_closed) return;
      _events.add(NvimEvent('git', 'changed', ++_gitSeq, {
        'cwd': root,
        'root': root,
        'head': _watcher?.head(),
        'detached': _watcher?.detached(),
        'paths': const <String>[],
        'refs': c.refs,
        'index': c.index,
        'merge': normalized,
      }));
      if (!Directory(normalized).existsSync()) unawaited(_unwatchMerge(normalized));
    });
    _mergeWatchers[normalized] = (watcher: watcher, sub: sub);
  }

  Future<void> _unwatchMerge(String path) async {
    final normalized = canonicalPath(path);
    final m = _mergeWatchers.remove(normalized);
    if (m == null) return;
    await m.sub.cancel();
    await m.watcher.close();
  }

  @override
  Future<MergeStart> mergeStart(String base, String head) async {
    final s = await merges.start(base, head);
    _watchMerge(s.path);
    return s;
  }

  @override
  Future<MergeWaiting?> mergeWaiting(String base, String head) async {
    final w = await merges.waiting(base, head);
    if (w != null && w.path.isNotEmpty) _watchMerge(w.path);
    return w;
  }

  @override
  Future<void> mergeAbort(String path) async {
    await merges.abort(path);
    await _unwatchMerge(path);
  }

  @override
  Future<MergeOutcome> mergeFinish(String base, String head, String path, {MergeHow how = MergeHow.refuse}) async {
    final r = await merges.finish(base, head, path, how);
    await _unwatchMerge(path);
    return r;
  }

  @override
  Future<MergeOutcome> mergeInto(String base, String head, String path, {MergeHow how = MergeHow.refuse}) async {
    final r = await merges.into(base, head, path, how);
    await _unwatchMerge(path);
    return r;
  }

  @override
  Future<BackStep> mergeBack(String base, String head, String path, BackWay way) async {
    final r = await merges.back(base, head, path, way);
    if (r.done) await _unwatchMerge(path);
    return r;
  }

  @override
  Future<BackStep> mergeBackContinue(String base, String head, String path) async {
    final r = await merges.backContinue(base, head, path);
    if (r.done) await _unwatchMerge(path);
    return r;
  }

  /// Makes the planning watcher; for tests.
  PlanningWatcher Function(String root) get makePlanningWatcher => _planning.makeWatcher;
  set makePlanningWatcher(PlanningWatcher Function(String root) value) => _planning.makeWatcher = value;

  /// The planning folders where `.nvimos` puts them (`../nvimos-meta`), watched on their own: the
  /// repo watcher sees only this repo. In the repo itself, the repo watcher's paths serve.
  @override
  Stream<PlanningChange> get planningChanges => _planning.changes;

  /// The planning folder the watcher is on (null: none, or the repo itself). For tests.
  String? get planningRoot => _planning.planningRoot;

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _watchSub?.cancel();
    await _watcher?.close();
    _watcher = null;
    for (final p in [..._mergeWatchers.keys]) {
      await _unwatchMerge(p);
    }
    await _planning.close();
    await files.close();
    _cancelJobs();
    await _events.close();
    if (!_done.isCompleted) _done.complete();
  }

  void _onJob(Job job) {
    if (_closed) return;
    _events.add(NvimEvent('jobs', job.running ? 'started' : 'finished', ++_jobSeq, {
      'id': job.id,
      'label': job.label,
      'running': job.running,
      'code': job.code,
      'stdout': job.stdout,
      'stderr': job.stderr,
    }));
  }

  /// The repository has hooks the app does not run: a `notice` event, for the session to show.
  void _onHooks(String message, String detail) {
    if (_closed) return;
    _events.add(NvimEvent('notice', 'hooks', ++_noticeSeq, {'message': message, 'detail': detail}));
  }

  void _cancelJobs() {
    for (final job in jobs.list()) {
      if (job.running) jobs.cancel(job.id);
    }
  }

  /// Run git in [root]; throw [GitException] for an exit code outside [ok].
  Future<ProcessOutput> _git(List<String> args, {Set<int> ok = const {0}, String? stdin}) async {
    final result = await repo.git.run(args, cwd: root, stdin: stdin);
    if (!ok.contains(result.exitCode)) {
      throw GitException(
        'git ${args.first} failed (exit ${result.exitCode}):\n${result.stderr}',
        detail: 'command: git ${args.join(' ')}\ncwd: $root',
      );
    }
    return result;
  }

  // Git ---------------------------------------------------------------------------------------

  /// The text of [path] (relative to the root) as of [rev]: what `git show rev:path` prints. The
  /// external editor opens it as a copy, where Neovim would show a read-only buffer.
  Future<String> fileAt(String rev, String path) async => (await _git(['show', '--no-color', '$rev:$path', '--'])).stdout;

  // Remote branches (ops-remote-branches) -----------------------------------------------------

  /// How long one remote may take to fetch before it is killed and reported as timed out.
  Duration fetchLimit = const Duration(seconds: 30);

  /// The remotes and their branches as read, with the [_remoteStamp] they were read at; kept until
  /// that changes (a fetch, a push or `git remote add` from a terminal) or [fetch] drops it. The
  /// upstream and track part is read on every call: it is one cheap `for-each-ref refs/heads`.
  ({String stamp, Future<Map<String, Object?>> read})? _remoteCache;
  String? _commonDir;

  /// What the remote part of the repository looks like on disk: its config, `packed-refs` and every
  /// loose file under `refs/remotes`, by size and time. A walk of the files, no git process.
  Future<String> _remoteStamp() async {
    final dir = _commonDir ??= await _gitCommonDir();
    final parts = <String>[];
    for (final name in ['config', 'packed-refs']) {
      final s = await File('$dir/$name').stat();
      parts.add('$name ${s.size} ${s.modified.microsecondsSinceEpoch}');
    }
    final refs = Directory('$dir/refs/remotes');
    if (await refs.exists()) {
      await for (final e in refs.list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final s = await e.stat();
        parts.add('${e.path} ${s.size} ${s.modified.microsecondsSinceEpoch}');
      }
    }
    return (parts..sort()).join('\n');
  }

  Future<String> _gitCommonDir() async {
    final out = (await _git(['rev-parse', '--git-common-dir'])).stdout.trim();
    final dir = Directory(out).isAbsolute ? out : '$root/$out';
    return dir.replaceAll(r'\', '/');
  }

  /// The remotes with their URLs, from the configuration.
  Future<List<Map<String, Object?>>> _readRemotes() async {
    final out = (await _git(['config', '-z', '--get-regexp', r'^remote\..+\.url$'], ok: {0, 1})).stdout;
    return [
      for (final record in out.split('\u0000'))
        if (record.startsWith('remote.') && record.contains('\n'))
          if (record.substring(0, record.indexOf('\n')) case final key when key.endsWith('.url'))
            {'name': key.substring(7, key.length - 4), 'url': record.substring(record.indexOf('\n') + 1)},
    ];
  }

  Future<Map<String, Object?>> _readRemoteBranches() async {
    final remotes = await _readRemotes();
    final names = [for (final r in remotes) r['name'] as String]..sort((a, b) => b.length.compareTo(a.length));
    final result = await _git([
      'for-each-ref',
      '--format=%(refname)%1f%(objectname)%1f%(committerdate:unix)%1f%(subject)%1e',
      'refs/remotes',
    ]);
    const prefix = 'refs/remotes/';
    final branches = <Map<String, Object?>>[];
    for (final record in result.stdout.split('\u001e')) {
      final text = record.trim();
      final fields = text.split('\u001f');
      if (fields.length < 4 || !fields[0].startsWith(prefix)) continue;
      final rest = fields[0].substring(prefix.length);
      final remote = names.firstWhere((n) => rest.startsWith('$n/'), orElse: () => rest.split('/').first);
      if (!rest.startsWith('$remote/')) continue;
      final name = rest.substring(remote.length + 1);
      if (name == 'HEAD') continue; // `refs/remotes/<r>/HEAD` is a pointer, not a branch
      branches.add({
        'remote': remote,
        'name': name,
        'sha': fields[1],
        'date': int.tryParse(fields[2].trim()) ?? 0,
        'subject': fields[3].trim(),
      });
    }
    return {'remotes': remotes, 'branches': branches};
  }

  @override
  Future<RemoteBranches> remoteBranches() async {
    final stamp = await _remoteStamp();
    var cache = _remoteCache;
    if (cache == null || cache.stamp != stamp) {
      final read = _readRemoteBranches();
      cache = _remoteCache = (stamp: stamp, read: read);
      read.catchError((Object _) {
        if (identical(_remoteCache, cache)) _remoteCache = null;
        return <String, Object?>{};
      });
    }
    final remote = await cache.read;
    final heads = await _git([
      'for-each-ref',
      '--format=%(refname:lstrip=2)%1f%(upstream:lstrip=2)%1f%(upstream:track)%1e',
      'refs/heads',
    ]);
    final upstream = <String, String>{};
    final track = <String, String>{};
    for (final record in heads.stdout.split('\u001e')) {
      final fields = record.trim().split('\u001f');
      if (fields.length < 3 || fields[1].isEmpty) continue;
      upstream[fields[0]] = fields[1];
      track[fields[0]] = fields[2].trim();
    }
    return RemoteBranches({...remote, 'upstream': upstream, 'track': track});
  }

  Future<String> _remoteRefsSnapshot() async =>
      (await _git(['for-each-ref', '--format=%(refname) %(objectname)', 'refs/remotes'])).stdout;

  @override
  Future<FetchResult> fetch({String? remote}) async {
    final targets = remote != null ? [remote] : [for (final r in await _readRemotes()) r['name'] as String];
    if (targets.isEmpty) return FetchResult({'failed': <String, String>{}, 'moved': false});
    final before = await _remoteRefsSnapshot();
    final reasons = await Future.wait([for (final r in targets) _fetchOne(r)]);
    _remoteCache = null;
    final failed = {for (var i = 0; i < targets.length; i++) if (reasons[i] != null) targets[i]: reasons[i]!};
    if (failed.length == targets.length) {
      throw GitException(
        'nvimos: fetch failed:\n${[for (final e in failed.entries) '${e.key}: ${e.value}'].join('\n')}',
        detail: 'cwd: $root',
      );
    }
    return FetchResult({'failed': failed, 'moved': before != await _remoteRefsSnapshot()});
  }

  /// Why [remote] could not be fetched, null when it was.
  Future<String?> _fetchOne(String remote) async {
    try {
      final result = await repo.git.fetch(remote, cwd: root, limit: fetchLimit);
      if (result.ok) return null;
      final lines = result.stderr.trim().split('\n').where((l) => l.trim().isNotEmpty);
      return 'unreachable: ${lines.isEmpty ? 'exit ${result.exitCode}' : lines.last.trim()}';
    } on TimeoutException {
      return 'timed out after ${fetchLimit.inSeconds} s';
    } on GitException catch (e) {
      return e.message;
    } on ProcessException catch (e) {
      return 'unreachable: ${e.message}';
    }
  }

  @override
  Future<String?> fastForward(String branch, {CheckoutHow? how}) async {
    final upstream = (await _git(['for-each-ref', '--format=%(upstream)', 'refs/heads/$branch'])).stdout.trim();
    if (upstream.isEmpty) throw GitException('nvimos: $branch has no upstream to fast-forward to');
    if (await repo.currentBranch() != branch) {
      // git refuses a refspec that is not a fast-forward
      await _git(['fetch', '.', '$upstream:refs/heads/$branch']);
      return null;
    }
    await repo.git.preflight('merge', root);
    final dirty = (await _git(['status', '--porcelain', '--untracked-files=no'])).stdout.trim().isNotEmpty;
    if (dirty && how == null) {
      throw GitException('nvimos: commit or discard your changes before fast-forwarding $branch');
    }
    if (dirty && how == CheckoutHow.force) {
      await _git(['merge-base', '--is-ancestor', 'HEAD', upstream], ok: {0, 1}).then((r) {
        if (r.exitCode != 0) throw GitException('nvimos: $branch cannot be fast-forwarded to $upstream');
      });
      await _git(['reset', '--hard', '-q', upstream]);
      return null;
    }
    if (!dirty) {
      await _git(['merge', '--ff-only', '-q', upstream]);
      return null;
    }
    // Unlike a switch, the changes come back: the branch is the same one, only further on (as the
    // relay does). They come back only when they merge cleanly with what the fast-forward brought:
    // a conflicting pop writes git's markers into the user's file (verify run of 2026-12-10,
    // verify-remote-fast-forward). A three-way merge in memory decides, so edits to other lines of
    // a file the fast-forward changed come back too; a clash stays in the stash, with a note.
    final message = 'nvimos: before fast-forwarding $branch';
    Future<String> stashTip() async => (await _git(['rev-parse', '-q', '--verify', 'refs/stash'], ok: {0, 1})).stdout.trim();
    final older = await stashTip();
    await _git(['stash', 'push', '-q', '-m', message]);
    // a change stash cannot save (a submodule's own edits) makes no entry: then stash@{0} is an older
    // stash of the user's, never to be popped here (a review, 2026-12-11)
    final stashed = await stashTip() != older;
    try {
      await _git(['merge', '--ff-only', '-q', upstream]);
    } on Object catch (e) {
      if (!stashed) rethrow;
      if ((await _git(['stash', 'pop', '-q'], ok: {0, 1})).exitCode == 0) rethrow;
      // the tree was HEAD before the pop and the stash is still there: nothing of the user's is lost
      await _git(['reset', '--hard', '-q', 'HEAD']);
      throw GitException('$e\nYour changes are kept in the stash as stash@{0} "$message".');
    }
    if (!stashed) return null;
    // exit 0: clean, 1: conflicts, anything else (a git before 2.40 has no --merge-base): try the pop
    final check = await _git(
      ['-c', 'core.quotepath=false', 'merge-tree', '--write-tree', '--name-only', '--merge-base=stash@{0}^1', 'HEAD', 'stash@{0}'],
      ok: {for (var i = 0; i < 256; i++) i},
    );
    if (check.exitCode != 1) {
      final popped = await _git(['stash', 'pop', '-q'], ok: {0, 1});
      if (popped.exitCode == 0) return null;
      await _git(['reset', '--hard', '-q', 'HEAD']); // as above: the stash still has it all
    }
    return stashKeptNote(branch, message, check.exitCode == 1 ? clashedFiles(check.stdout) : const []);
  }

  /// The note for edits a fast-forward of [branch] left in the stash [message]: [files] clashed.
  static String stashKeptNote(String branch, String message, List<String> files) =>
      'Fast-forwarded $branch. Your changes clash with it${files.isEmpty ? '' : ' in ${files.join(', ')}'}; '
      'they are kept in the stash as stash@{0} "$message" (git stash pop, after a commit or in a worktree).';

  /// The conflicted files of `git merge-tree --write-tree --name-only`: the lines after the tree id
  /// up to the first blank line.
  static List<String> clashedFiles(String out) {
    final lines = out.split('\n').map((l) => l.trimRight()).toList();
    final end = lines.indexOf('', 1);
    return {...lines.sublist(1, end < 0 ? lines.length : end).where((l) => l.isNotEmpty)}.toList();
  }

  @override
  Future<Branches> branches() async {
    const sep = '\u001f';
    const end = '\u001e';
    final result = await _git([
      'for-each-ref',
      '--format=%(refname:lstrip=2)%1f%(objectname)%1f%(upstream:lstrip=2)%1f%(HEAD)%1f%(committerdate:unix)%1f%(subject)%1e',
      'refs/heads',
    ]);
    final list = <Map<String, Object?>>[];
    String? current;
    for (final record in result.stdout.split(end)) {
      final text = record.trim();
      if (text.isEmpty) continue;
      final fields = text.split(sep);
      if (fields.length < 6) continue;
      final isCurrent = fields[3].trim() == '*';
      if (isCurrent) current = fields[0];
      list.add({
        'name': fields[0],
        'sha': fields[1],
        'upstream': fields[2],
        'current': isCurrent,
        'date': int.tryParse(fields[4].trim()) ?? 0,
        'subject': fields[5].trim(),
      });
    }
    return Branches({
      'current': current ?? await repo.currentBranch(),
      'branches': list,
    });
  }

  @override
  Future<List<String>> tags() async {
    final result = await _git(['for-each-ref', '--sort=-creatordate', '--format=%(refname:lstrip=2)', 'refs/tags']);
    return [for (final line in result.stdout.split('\n')) if (line.trim().isNotEmpty) line.trim()];
  }

  @override
  Future<Set<String>> merged(String base) async {
    final tip = (await _git(['rev-parse', base])).stdout.trim();
    final result = await _git(['for-each-ref', '--merged=$base', '--format=%(refname:lstrip=2)%1f%(objectname)', 'refs/heads']);
    return {
      for (final line in result.stdout.split('\n'))
        if (line.trim().split('\u001f') case [final name, final sha] when name != base && sha != tip) name,
    };
  }

  @override
  Future<List<Commit>> log(String base, String head) async {
    final range = base.trim().isEmpty ? head : '$base..$head';
    final result = await _git([
      'log',
      '--no-color',
      '--format=%H%x1f%h%x1f%an%x1f%at%x1f%s%x1f%B%x1e',
      range,
      '--',
    ]);
    final commits = <Commit>[];
    for (final record in result.stdout.split('\u001e')) {
      final text = record.trim();
      if (text.isEmpty) continue;
      final fields = text.split('\u001f');
      if (fields.length < 5) continue;
      commits.add(Commit({
        'sha': fields[0],
        'short': fields[1],
        'author': fields[2],
        'date': int.tryParse(fields[3].trim()) ?? 0,
        'subject': fields[4],
        'message': fields.length > 5 ? fields[5].trim() : '',
      }));
    }
    return commits;
  }

  @override
  Future<List<BranchCommit>> branchMessages(String base, {int limit = 5000}) async {
    final result = await _git([
      'log',
      '--no-color',
      '--topo-order',
      '-n',
      '$limit',
      '--format=%H%x1f%P%x1f%D%x1f%B%x1e',
      '--decorate=full',
      '--decorate-refs=refs/heads',
      '--branches',
      '^$base',
      '--',
    ]);
    return [
      for (final record in result.stdout.split('\u001e'))
        if (record.trim().split('\u001f') case [final sha, final parents, final refs, final message])
          BranchCommit({
            'sha': sha,
            'parents': parents.split(' '),
            'branches': _headNames(refs),
            'message': message.trim(),
          }),
    ];
  }

  /// The branch names in a full decoration (`HEAD -> refs/heads/main, refs/heads/PR-a`).
  static List<String> _headNames(String refs) {
    const heads = 'refs/heads/';
    return [
      for (final ref in refs.split(', '))
        if (ref.replaceFirst('HEAD -> ', '') case final name when name.startsWith(heads)) name.substring(heads.length),
    ];
  }

  static const _emptyTree = '4b825dc642cb6eb9a060e54bf8d69288fbee4904';

  @override
  Future<List<GraphCommit>> graph({
    int limit = 500,
    int skip = 0,
    String since = '',
    String path = '',
    List<String> revs = const [],
  }) async {
    final origin = revs.isNotEmpty
        ? revs
        : [
            '--branches',
            for (final name in ['main', 'master'])
              if ((await _git(['rev-parse', '--verify', '-q', 'refs/remotes/origin/$name'], ok: {0, 1})).exitCode == 0)
                'refs/remotes/origin/$name',
          ];
    final result = await _git([
      'log',
      '--no-color',
      '--topo-order',
      '-n',
      '$limit',
      if (skip > 0) '--skip=$skip',
      if (since.isNotEmpty) '--since=$since',
      if (path.isNotEmpty) '--parents',
      '--format=%H%x1f%P%x1f%an%x1f%at%x1f%s%x1f%D%x1f%ct%x1e',
      '--decorate-refs=refs/heads',
      '--decorate-refs=refs/remotes',
      '--decorate-refs=refs/tags',
      ...origin,
      '--',
      if (path.isNotEmpty) path,
    ]);
    final records = [
      for (final record in result.stdout.split('\u001e'))
        if (record.trim().split('\u001f') case final fields when fields.length >= 7) fields,
    ];
    // With a path the parents above are rewritten, so git says which commits are merges.
    final merges = path.isEmpty ? null : await _mergesAmong([for (final f in records) f[0]]);
    return [
      for (final f in records)
        GraphCommit({
          'sha': f[0],
          'parents': f[1].split(' '),
          'author': f[2],
          'date': int.tryParse(f[3].trim()) ?? 0,
          'subject': f[4],
          'refs': f[5].split(', '),
          'cdate': int.tryParse(f[6].trim()) ?? 0,
          if (merges != null) 'merge': merges.contains(f[0]),
        }),
    ];
  }

  /// Which of [shas] have more than one parent; in batches, to stay below Windows' command length.
  Future<Set<String>> _mergesAmong(List<String> shas) async {
    const batch = 400;
    final merges = <String>{};
    for (var i = 0; i < shas.length; i += batch) {
      final result = await _git(['rev-list', '--no-walk=unsorted', '--min-parents=2', ...shas.skip(i).take(batch)]);
      merges.addAll(result.stdout.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty));
    }
    return merges;
  }

  @override
  Future<CommitInfo> commitInfo(String sha, {bool combined = false}) async {
    final show = await _git(['show', '-s', '--no-color', '--format=%H%x1f%P%x1f%an%x1f%ae%x1f%at%x1f%cn%x1f%ct%x1f%B', sha, '--']);
    final f = show.stdout.split('\u001f');
    if (f.length < 8) throw GitException('git show $sha: unexpected output', detail: show.stdout);
    final parents = f[1].split(' ').where((p) => p.isNotEmpty).toList();
    final List<DiffFile> files;
    if (combined && parents.length > 1) {
      final cc = await _git(['show', '--no-color', '--cc', '--format=', f[0], '--']);
      files = parseCombinedDiff(cc.stdout);
    } else {
      files = parseDiff((await _diffAgainst(parents.isEmpty ? _emptyTree : parents.first, f[0])).stdout);
    }
    return CommitInfo({
      'sha': f[0],
      'parents': parents,
      'author': f[2],
      'email': f[3],
      'date': int.tryParse(f[4].trim()) ?? 0,
      'committer': f[5],
      'committer_date': int.tryParse(f[6].trim()) ?? 0,
      'message': f.sublist(7).join('\u001f').trim(),
      'combined': combined && parents.length > 1,
      'files': [for (final file in files) fileMap(file)],
    });
  }

  Future<ProcessOutput> _diffAgainst(String base, String sha) => _git([
      'diff',
      '--no-color',
      '-M',
      '--src-prefix=a/',
      '--dst-prefix=b/',
      base,
      sha,
      '--',
    ]);

  @override
  Future<PrDiff> diff(String base, String head) async {
    final mergeBase = await _git(['merge-base', base, head]);
    final result = await _git([
      'diff',
      '--no-color',
      '-M',
      '--src-prefix=a/',
      '--dst-prefix=b/',
      '$base...$head',
      '--',
    ]);
    final files = parseDiff(result.stdout);
    return PrDiff({
      'base': base,
      'head': head,
      'merge_base': mergeBase.stdout.trim(),
      'files': [for (final file in files) fileMap(file)],
    });
  }

  @override
  Future<Status> status() => _status.status();

  @override
  Future<DiffFile?> diffFile(String path, {required bool staged, bool? untracked}) =>
      _status.diffFile(path, staged: staged, untracked: untracked);

  @override
  Future<List<DiffFile>?> diffAll({required bool staged}) => _status.diffAll(staged: staged);

  @override
  Future<void> stage(String path) => _status.stage(path);

  @override
  Future<void> unstage(String path) => _status.unstage(path);

  @override
  Future<void> discard(String path) => _status.discard(path);

  @override
  Future<void> stageHunk(String path, Hunk h) => _status.stageHunk(path, h);

  @override
  Future<void> unstageHunk(String path, Hunk h) => _status.unstageHunk(path, h);

  @override
  Future<void> discardHunk(String path, Hunk h) => _status.discardHunk(path, h);

  @override
  /// As the relay does: uncommitted changes to tracked files refuse the switch unless [how] says
  /// what to do with them; `stash` leaves them in a stash (put back only when the checkout
  /// fails), `force` throws them away.
  Future<void> checkout(String branch, {CheckoutHow? how}) => _switch([branch], branch, how);

  @override
  Future<void> checkoutTracking(String remoteRef, String name, {CheckoutHow? how}) =>
      _switch(['--track', '-b', name, remoteRef], name, how);

  /// `git checkout <target>` behind the guard of [checkout]; [label] names the switch in a stash.
  Future<void> _switch(List<String> target, String label, CheckoutHow? how) async {
    await repo.git.preflight('checkout', root);
    if (how == CheckoutHow.force) {
      await _git(['checkout', '-q', '-f', ...target]);
      return;
    }
    final dirty = (await _git(['status', '--porcelain', '--untracked-files=no'])).stdout.trim().isNotEmpty;
    if (how == null) {
      if (dirty) throw GitException('nvimos: commit or discard your changes before switching branches');
      await _git(['checkout', '-q', ...target]);
      return;
    }
    if (!dirty) {
      await _git(['checkout', '-q', ...target]);
      return;
    }
    await _git(['stash', 'push', '-q', '-m', 'nvimos: before switching to $label']);
    try {
      await _git(['checkout', '-q', ...target]);
    } on Object {
      await _git(['stash', 'pop', '-q'], ok: {0, 1});
      rethrow;
    }
  }

  /// Beside the checkout; a head checked out here is rebased in place ([rebase]).
  @override
  Future<String> mergeRebase(String base, String head) async =>
      await repo.currentBranch() == head ? rebase(base, head) : merges.rebase(base, head);

  @override
  Future<String> rebase(String base, String head) async {
    if (await repo.currentBranch() != head) {
      throw GitException('nvimos: $head is not the checked-out branch; rebase works only on it');
    }
    final behind = (await _git(['rev-list', '--count', '$head..$base'])).stdout.trim();
    if (behind == '0') return RepoBackend.upToDate;
    try {
      await _git(['rebase', base]);
    } on GitException {
      await _git(['rebase', '--abort'], ok: {0, 128});
      throw GitException('nvimos: the rebase conflicts; finish it in the Neovim backend');
    }
    return (await _git(['rev-parse', 'HEAD'])).stdout.trim();
  }

  @override
  Future<String> commit(String message) async {
    await _git(['commit', '-q', '-F', '-'], stdin: message);
    return (await _git(['rev-parse', 'HEAD'])).stdout.trim();
  }

  // Files (Tasks mode) ------------------------------------------------------------------------

  @override
  Future<List<FileEntry>> listFiles(List<String> dirs) => files.listFiles(dirs);

  @override
  Future<List<FileText>> readFiles(List<String> paths) => files.readFiles(paths);

  @override
  Future<void> setLines(String path, List<LineEdit> edits) => files.setLines(path, edits);

  @override
  Future<void> create(String path, List<String> lines) => files.create(path, lines);

  @override
  Future<void> move(String from, String to) => files.move(from, to);

  @override
  Future<bool> pathExists(String path) => files.pathExists(path);

  @override
  Future<List<int>?> readBytes(String path) => files.readBytes(path);

  @override
  Future<void> writeBytes(String path, List<int> bytes) => files.writeBytes(path, bytes);

  @override
  Future<void> deleteFile(String path) => files.deleteFile(path);

  // Ignore files ------------------------------------------------------------------------------

  @override
  Future<IgnoreSnapshot> loadIgnorePanes({IgnoreFileRef? selected}) =>
      _ignore.loadPanes(selected: selected);

  @override
  Future<List<IgnoreFileRef>> untrackedIgnoreFiles() => _ignore.untrackedFiles();

  @override
  Future<String> readIgnoreFile(IgnoreFileRef file) => _ignore.readFile(file);

  @override
  Future<List<IgnoreAppend>> appendIgnoreLines(IgnoreFileRef file, List<String> patterns) =>
      _ignore.appendLines(file, patterns);

  @override
  Future<bool> replaceIgnoreLine(
    IgnoreFileRef file,
    int number,
    String expected,
    String? replacement,
  ) => _ignore.replaceLine(file, number, expected, replacement);

  @override
  Future<void> insertIgnoreLine(IgnoreFileRef file, int number, String text) =>
      _ignore.insertLine(file, number, text);

  @override
  Future<void> createIgnoreFile(IgnoreFileRef file) => _ignore.createFile(file);

  // Jobs --------------------------------------------------------------------------------------

  /// [stdin] has no local seam yet: [LocalJobs.start] does not take it.
  @override
  Future<int> startJob(String cmd, List<String> args, {String? stdin, String? label}) =>
      jobs.start(cmd, args, stdin: stdin, label: label);

  @override
  Future<void> cancelJob(int id) async => jobs.cancel(id);

  @override
  Future<CliResult> cli(String cmd, List<String> args) => jobs.cli(cmd, args);

  // Directories and tracking ------------------------------------------------------------------

  @override
  Future<StartDirs> dirs() async => StartDirs({
    'source': 'local',
    'dirs': [root],
  });

  @override
  Future<String> cd(String path) async {
    final repo = await Repo.open(path, git: this.repo.git);
    final root = canonicalPath(repo.path);
    if (root.toLowerCase() == this.root.toLowerCase()) return this.root;

    _cancelJobs();
    this.repo = repo;
    files = LocalFiles(root);
    jobs = jobs.repoRoot.toLowerCase() == root.toLowerCase()
        ? jobs
        : LocalJobs(root, onEvent: _onJob);
    this.root = root;
    if (_planning.hasListener) {
      unawaited(_planning.watch().then((_) {
        if (!_closed) _planning.add(const PlanningChange.all());
      }));
    }
    return root;
  }

  @override
  Future<Tracking> tracking() => files.tracking();

  @override
  Future<String?> pluginRoot() async => null;
}
