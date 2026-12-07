import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../backend/models.dart';
import '../backend/repo_backend.dart';
import 'diff_parse.dart';
import 'files.dart';
import 'git_repo.dart';
import 'ignored_paths.dart';
import 'jobs.dart';
import 'merge_beside.dart';
import 'paths.dart';
import 'planning_watcher.dart';
import 'repo.dart';
import 'repo_watcher.dart';
import 'status.dart';
import 'system.dart';

/// The repository without an editor: git, files, jobs and tracking through the
/// local seams. Read-only for now; staging and commits arrive in TASK-163.
class LocalBackend implements RepoBackend {
  LocalBackend._(this.root, this.repo, this.files, this.jobs);

  /// Absolute working-tree root, with forward slashes.
  String root;

  Repo repo;
  LocalFiles files;
  LocalJobs jobs;

  /// Where merge worktrees go (`<mergeTemp>/nvimos-ops/merge.<repo>.<branch>`); null: `%TEMP%`.
  /// Tests set a folder of their own.
  String? mergeTemp;

  LocalMerge get _merges => LocalMerge(root, repo.git, tempRoot: mergeTemp);
  final _events = StreamController<NvimEvent>.broadcast();
  final _done = Completer<void>();
  int _jobSeq = 0;
  int _noticeSeq = 0;
  bool _closed = false;

  /// Open the repository at [path].
  ///
  /// A [jobs] instance supplied by the caller keeps its own `onEvent`; only a
  /// jobs instance created here feeds [events].
  static Future<LocalBackend> open(
    String path, {
    ProcessRunner? runner,
    LocalJobs? jobs,
  }) async {
    final repo = await Repo.open(path, runner: runner ?? const SystemProcessRunner());
    final root = canonicalPath(repo.path);
    LocalBackend? backend;
    final localJobs = jobs ?? LocalJobs(root, onEvent: (job) => backend?._onJob(job));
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
      _planningFromRepo(c.paths);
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

  // Planning watcher ----------------------------------------------------------------------------

  late final _planning = StreamController<PlanningChange>.broadcast(onListen: () => unawaited(_watchPlanning()));
  PlanningWatcher? _planningWatcher;
  StreamSubscription<PlanningChange>? _planningSub;

  /// The planning folder being watched; null while it is the repo itself (the repo watcher's paths
  /// serve) or before the first listener.
  String? _planningRoot;
  bool _planningInRepo = false;

  /// Makes the planning watcher; for tests.
  PlanningWatcher Function(String root) makePlanningWatcher = PlanningWatcher.new;

  /// The planning folders where `.nvimos` puts them (`../nvimos-meta`), watched on their own: the
  /// repo watcher sees only this repo. In the repo itself, the repo watcher's paths serve.
  @override
  Stream<PlanningChange> get planningChanges => _planning.stream;

  Future<void> _watchPlanning() async {
    final t = await files.tracking();
    if (_closed) return;
    await _stopPlanning();
    _planningInRepo = t.root.toLowerCase() == root.toLowerCase();
    if (_planningInRepo) return;
    _planningRoot = t.root;
    final w = _planningWatcher = makePlanningWatcher(t.root);
    _planningSub = w.changes.listen((c) {
      if (!_closed) _planning.add(c);
    });
  }

  Future<void> _stopPlanning() async {
    await _planningSub?.cancel();
    _planningSub = null;
    await _planningWatcher?.close();
    _planningWatcher = null;
    _planningRoot = null;
  }

  /// Repo watcher paths: planning paths when the planning is in the repo; `.nvimos` edited moves
  /// the planning folder, so the watch starts again and everything is read again.
  void _planningFromRepo(Set<String> paths) {
    if (!_planning.hasListener) return;
    if (paths.contains('.nvimos')) {
      unawaited(_watchPlanning().then((_) {
        if (!_closed) _planning.add(const PlanningChange.all());
      }));
      return;
    }
    if (!_planningInRepo) return;
    final mine = paths.where(PlanningWatcher.isPlanning).toSet();
    if (mine.isNotEmpty) _planning.add(PlanningChange(mine));
  }

  /// The planning folder the watcher is on (null: none, or the repo itself). For tests.
  String? get planningRoot => _planningRoot;

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _watchSub?.cancel();
    await _watcher?.close();
    _watcher = null;
    await _stopPlanning();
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
  Future<void> fastForward(String branch, {CheckoutHow? how}) async {
    final upstream = (await _git(['for-each-ref', '--format=%(upstream)', 'refs/heads/$branch'])).stdout.trim();
    if (upstream.isEmpty) throw GitException('nvimos: $branch has no upstream to fast-forward to');
    if (await repo.currentBranch() != branch) {
      // git refuses a refspec that is not a fast-forward
      await _git(['fetch', '.', '$upstream:refs/heads/$branch']);
      return;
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
      return;
    }
    if (!dirty) {
      await _git(['merge', '--ff-only', '-q', upstream]);
      return;
    }
    // Unlike a switch, the changes come back: the branch is the same one, only further on (as the
    // relay does). A pop that does not apply keeps them in the stash and says so.
    await _git(['stash', 'push', '-q', '-m', 'nvimos: before fast-forwarding $branch']);
    try {
      await _git(['merge', '--ff-only', '-q', upstream]);
    } on Object {
      await _git(['stash', 'pop', '-q'], ok: {0, 1});
      rethrow;
    }
    final popped = await _git(['stash', 'pop', '-q'], ok: {0, 1});
    if (popped.exitCode != 0) {
      throw GitException(
        'nvimos: fast-forwarded, but your changes did not apply back (kept in the stash): ${popped.stderr.trim()}',
      );
    }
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
      'files': [for (final file in files) _fileMap(file)],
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
      'files': [for (final file in files) _fileMap(file)],
    });
  }

  @override
  Future<Status> status() async {
    final rows = await repo.status();
    final branch = await repo.currentBranch();
    return Status({
      'branch': branch,
      'files': [for (final row in rows) _statusMap(row)],
    });
  }

  static const _diffArgs = ['--no-ext-diff', '--no-color', '-M', '--src-prefix=a/', '--dst-prefix=b/'];

  @override
  Future<DiffFile?> diffFile(String path, {required bool staged, bool? untracked}) async {
    if (staged) {
      final result = await _git(['diff', '--cached', ..._diffArgs, '--', path]);
      return _firstDiff(result.stdout);
    }
    if (untracked == true) return await _untrackedDiff(path) ?? _noIndexDiff(path);

    final result = await _git(['diff', ..._diffArgs, '--', path]);
    if (result.stdout.trim().isNotEmpty || untracked == false) return _firstDiff(result.stdout);

    // An untracked file is invisible to `git diff`; compare it with /dev/null.
    final status = await _git([
      'status',
      '--porcelain=v1',
      '-z',
      '--untracked-files=all',
      '--',
      path,
    ]);
    final isUntracked = status.stdout
        .split('\u0000')
        .any((record) => record.startsWith('?? '));
    if (!isUntracked) return null;
    return _noIndexDiff(path);
  }

  /// An untracked file against /dev/null, by git.
  Future<DiffFile?> _noIndexDiff(String path) async {
    final created = await _git(
      ['diff', '--no-index', '--no-color', '--', '/dev/null', path],
      ok: const {0, 1},
    );
    return _firstDiff(created.stdout);
  }

  /// The largest untracked file whose diff is built here; a bigger one goes to git.
  static const untrackedLimit = 1 << 20;

  /// An untracked file as all added, read here: what `git diff --no-index /dev/null <path>` gives,
  /// without a git process (most of a home folder is untracked, and each process is slow on
  /// Windows). Binary as git decides it (a NUL in the first 8,000 bytes). Null for what this does
  /// not cover (not a plain file, over [untrackedLimit]): the caller asks git.
  Future<DiffFile?> _untrackedDiff(String path) async {
    final file = File('$root/$path');
    final List<int> bytes;
    try {
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file || stat.size > untrackedLimit) return null;
      bytes = await file.readAsBytes();
    } on FileSystemException {
      return null;
    }
    final file0 = {'path': path, 'old_path': path, 'status': 'added', 'binary': false, 'additions': 0, 'deletions': 0};
    final head = bytes.length < 8000 ? bytes : bytes.sublist(0, 8000);
    if (head.contains(0)) return DiffFile({...file0, 'binary': true, 'hunks': const []});
    if (bytes.isEmpty) return DiffFile({...file0, 'hunks': const []});
    final text = utf8.decode(bytes, allowMalformed: true);
    final lines = text.split('\n');
    final eol = text.endsWith('\n');
    if (eol) lines.removeLast();
    final n = lines.length;
    return DiffFile({
      ...file0,
      'additions': n,
      'hunks': [
        {
          'header': n == 1 ? '@@ -0,0 +1 @@' : '@@ -0,0 +1,$n @@',
          'old_start': 0,
          'old_count': 0,
          'new_start': 1,
          'new_count': n,
          'section': '',
          'lines': [
            for (var i = 0; i < n; i++)
              {'kind': 'add', 'text': lines[i], 'new': i + 1, if (!eol && i == n - 1) 'no_eol': true},
          ],
        },
      ],
    });
  }

  @override
  Future<List<DiffFile>?> diffAll({required bool staged}) async {
    final result = await _git(['diff', if (staged) '--cached', ..._diffArgs]);
    return parseDiff(_plainSections(result.stdout));
  }

  /// [text] without the sections of unmerged files (`diff --cc`), which [parseDiff] does not read.
  static String _plainSections(String text) {
    if (!text.contains('\ndiff --cc ') && !text.startsWith('diff --cc ')) return text;
    final out = StringBuffer();
    var keep = true;
    for (final line in text.split('\n')) {
      if (line.startsWith('diff ')) keep = line.startsWith('diff --git ');
      if (keep) out.writeln(line);
    }
    return out.toString();
  }

  DiffFile? _firstDiff(String text) {
    final parsed = parseDiff(text);
    return parsed.isEmpty ? null : parsed.first;
  }

  Map<String, Object?> _statusMap(StatusRow row) {
    final staged = row.section == Section.staged;
    final changed = row.section == Section.changed;
    final untracked = row.section == Section.untracked;
    final conflicted = row.section == Section.conflicts;
    return {
      'path': row.path,
      if (row.origPath != null) 'orig': row.origPath,
      'index': staged || conflicted ? row.code[0] : (untracked ? '?' : ' '),
      'worktree': changed || conflicted ? row.code[1] : (untracked ? '?' : ' '),
      'staged': staged,
      'unstaged': changed,
      'untracked': untracked,
      'conflicted': conflicted,
    };
  }

  Map<String, Object?> _fileMap(DiffFile file) => {
    'path': file.path,
    'old_path': file.oldPath,
    'status': file.status,
    'binary': file.binary,
    'additions': file.additions,
    'deletions': file.deletions,
    'hunks': [for (final hunk in file.hunks) _hunkMap(hunk)],
  };

  Map<String, Object?> _hunkMap(Hunk hunk) => {
    'header': hunk.header,
    'old_start': hunk.oldStart,
    'old_count': hunk.oldCount,
    'new_start': hunk.newStart,
    'new_count': hunk.newCount,
    'section': hunk.section,
    'lines': [
      for (final line in hunk.lines)
        {
          'kind': switch (line.kind) {
            LineKind.add => 'add',
            LineKind.del => 'del',
            LineKind.context => 'context',
          },
          'text': line.text,
          if (line.oldLine != null) 'old': line.oldLine,
          if (line.newLine != null) 'new': line.newLine,
          'no_eol': line.noEol,
        },
    ],
  };

  @override
  Future<void> stage(String path) => repo.track([path]);

  @override
  Future<void> unstage(String path) async {
    try {
      await _git(['restore', '--staged', '--', path]);
    } on GitException {
      // A repository with no commit yet has no HEAD to restore from.
      await _git(['rm', '--cached', '-q', '--', path]);
    }
  }

  @override
  Future<void> discard(String path) async {
    final rows = await repo.status();
    StatusRow? row;
    for (final r in rows) {
      if (r.path == path) {
        row = r;
        break;
      }
    }
    if (row != null && row.section == Section.untracked) {
      final full = Directory(pathIn(root, path));
      if (await full.exists()) {
        await full.delete(recursive: true);
      } else {
        final file = File(pathIn(root, path));
        if (await file.exists()) await file.delete();
      }
      return;
    }
    await _git(['restore', '--', path]);
  }

  @override
  Future<void> stageHunk(String path, Hunk h) async {
    final file = await diffFile(path, staged: false);
    if (file == null) throw GitException('no unstaged diff for $path');
    if (file.status == 'added') return stage(path);
    await _applyPatch(_hunkPatch(file, h), cached: true);
  }

  @override
  Future<void> unstageHunk(String path, Hunk h) async {
    final file = await diffFile(path, staged: true);
    if (file == null) throw GitException('no staged diff for $path');
    await _applyPatch(_hunkPatch(file, h), cached: true, reverse: true);
  }

  @override
  Future<void> discardHunk(String path, Hunk h) async {
    final file = await diffFile(path, staged: false);
    if (file == null) throw GitException('no unstaged diff for $path');
    if (file.status == 'added') return discard(path);
    await _applyPatch(_hunkPatch(file, h), reverse: true);
  }

  /// One hunk as a patch `git apply` can take, with the file's own headers.
  /// A path with a space, or a byte git quotes, is quoted; a plain path is not.
  String _hunkPatch(DiffFile file, Hunk h) => hunkPatch(file, h);

  Future<void> _applyPatch(String patch, {bool cached = false, bool reverse = false}) async {
    await _git([
      'apply',
      if (cached) '--cached',
      if (reverse) '--reverse',
      '--whitespace=nowarn',
      '-',
    ], stdin: patch);
  }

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

  @override
  Future<MergeOutcome> merge(String base, String head, {MergeHow how = MergeHow.refuse}) =>
      _merges.merge(base, head, how);

  /// Beside the checkout; a head checked out here is rebased in place ([rebase]).
  @override
  Future<String> mergeRebase(String base, String head) async =>
      await repo.currentBranch() == head ? rebase(base, head) : _merges.rebase(base, head);

  @override
  Future<MergeCheck> mergeCheck(String base, String head, [String? path]) => _merges.check(base, head, path);

  /// No editor here, so no buffer is ever unsaved: nothing to show.
  @override
  Future<void> openBufferInTab(int buf) async {}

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

  @override
  Future<List<String>> mergePreflight(String base, String head) => _merges.preflight(base, head);

  @override
  Future<MergeStart> mergeStart(String base, String head) => _merges.start(base, head);

  @override
  Future<List<String>> mergeUnmerged(String path) => _merges.unmerged(path);

  @override
  Future<List<ConflictHunk>> mergeHunks(String path, String file) async => _merges.hunks(path, file);

  @override
  Future<void> mergePick(String path, String file, int index, String side) async =>
      _merges.pick(path, file, index, side);

  @override
  Future<void> mergeAdd(String path, String file) => _merges.add(path, file);

  @override
  Future<MergeOutcome> mergeFinish(String base, String head, String path, {MergeHow how = MergeHow.refuse}) =>
      _merges.finish(base, head, path, how);

  @override
  Future<void> mergeAbort(String path) => _merges.abort(path);

  // Files (Tasks mode) ------------------------------------------------------------------------

  @override
  Future<List<FileEntry>> listFiles(List<String> dirs) => files.listFiles(dirs);

  @override
  Future<List<FileText>> readFiles(List<String> paths) => files.readFiles(paths);

  @override
  Future<void> setLines(String path, List<LineEdit> edits) async {
    final full = await _trackingPath(path);
    await LocalFiles.lock.access(() => _setLines(File(full), path, edits));
  }

  Future<void> _setLines(File file, String path, List<LineEdit> edits) async {
    if (!await file.exists()) throw GitException('nvimos: no such file $path');
    final text = await file.readAsString();
    final hadFinalNewline = text.endsWith('\n');
    final lines = const LineSplitter().convert(text);
    final sorted = [...edits]..sort((a, b) => b.first.compareTo(a.first));
    for (final edit in sorted) {
      if (edit.expect != null) {
        final now = lines.sublist(edit.first.clamp(0, lines.length), edit.last.clamp(0, lines.length));
        if (!_sameLines(now, edit.expect!)) {
          throw GitException('nvimos: $path changed since it was read; refresh and try again');
        }
      }
      if (edit.first < 0 || edit.last > lines.length || edit.first > edit.last) {
        throw GitException('nvimos: bad edit range for $path');
      }
      lines.replaceRange(edit.first, edit.last, edit.lines);
    }
    final out = lines.join('\n') + (hadFinalNewline ? '\n' : '');
    await file.writeAsString(out);
  }

  @override
  Future<void> create(String path, List<String> lines) async {
    final file = File(await _trackingPath(path));
    await LocalFiles.lock.access(() async {
      if (await file.exists()) throw GitException('nvimos: $path already exists');
      await file.parent.create(recursive: true);
      await file.writeAsString('${lines.join('\n')}\n');
    });
  }

  @override
  Future<void> move(String from, String to) async {
    final src = await _trackingPath(from);
    final dst = await _trackingPath(to);
    // Alone: our own reads of the folder would make Windows refuse the rename.
    await LocalFiles.lock.move(() => _rename(src, dst, from, to));
  }

  Future<void> _rename(String src, String dst, String from, String to) async {
    if (!await FileSystemEntity.isFile(src) && !await Directory(src).exists()) {
      throw GitException('nvimos: no such file or folder $from');
    }
    if (await FileSystemEntity.isFile(dst) || await Directory(dst).exists()) {
      throw GitException('nvimos: $to already exists');
    }
    await Directory(dst).parent.create(recursive: true);
    if (await FileSystemEntity.isDirectory(src)) {
      await _renameWithRetry(() => Directory(src).rename(dst));
    } else {
      await _renameWithRetry(() => File(src).rename(dst));
    }
  }

  /// Windows briefly refuses a folder rename while a recursive watcher or indexer still holds it
  /// (`Access is denied`, ERROR_ACCESS_DENIED = 5). [MoveLock] covers our own opens; a few short
  /// retries clear the rest (TASK-272 / archive_fallback).
  static Future<T> _renameWithRetry<T>(Future<T> Function() rename) async {
    const attempts = 5;
    Object? last;
    for (var i = 0; i < attempts; i++) {
      try {
        return await rename();
      } on FileSystemException catch (e) {
        last = e;
        if (!Platform.isWindows || e.osError?.errorCode != 5 || i == attempts - 1) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 20 * (i + 1)));
      }
    }
    throw last!;
  }

  @override
  Future<bool> pathExists(String path) async {
    final full = await _trackingPath(path);
    return LocalFiles.lock.access(() async => await FileSystemEntity.type(full) != FileSystemEntityType.notFound);
  }

  @override
  Future<List<int>?> readBytes(String path) async {
    final full = await _trackingPath(path);
    return LocalFiles.lock.access(() async {
      final type = await FileSystemEntity.type(full);
      if (type == FileSystemEntityType.notFound) return null;
      if (type != FileSystemEntityType.file) throw GitException('nvimos: cannot read $path');
      return File(full).readAsBytes();
    });
  }

  @override
  Future<void> writeBytes(String path, List<int> bytes) async {
    final file = File(await _trackingPath(path));
    await LocalFiles.lock.access(() async {
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
    });
  }

  @override
  Future<void> deleteFile(String path) async {
    final full = await _trackingPath(path);
    await LocalFiles.lock.access(() async {
      final type = await FileSystemEntity.type(full);
      if (type == FileSystemEntityType.notFound) return;
      if (type == FileSystemEntityType.directory) throw GitException('nvimos: $path is a folder');
      await File(full).delete();
    });
  }

  Future<String> _trackingPath(String path) async =>
      pathIn((await files.tracking()).root, path);

  static bool _sameLines(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  // Ignore files ------------------------------------------------------------------------------

  /// The absolute file a repo-relative ref names; the exclude target is resolved by git, so a
  /// worktree or submodule lands on the right `.git/info/exclude`.
  Future<String> _ignorePath(IgnoreFileRef file) async =>
      file.exclude ? repo.localExcludePath() : pathIn(root, file.path);

  @override
  Future<IgnoreSnapshot> loadIgnorePanes({IgnoreFileRef? selected}) async {
    const project = IgnoreFileRef.gitignore('.gitignore');
    final tracked = await repo.trackedGitignoreFiles();
    final projectExists = await File(pathIn(root, project.path)).exists();

    final others = <IgnoreFileRef>[
      for (final path in tracked)
        if (path != project.path) IgnoreFileRef.gitignore(path),
    ];
    if (selected != null &&
        !selected.exclude &&
        selected.path != project.path &&
        !others.contains(selected)) {
      others.add(selected);
    }
    others.sort((a, b) => a.path.compareTo(b.path));
    final files = <IgnoreFileRef>[if (projectExists) project, ...others];
    if (selected != null && !files.contains(selected)) files.add(selected);

    final chosen = selected ?? files.firstOrNull;
    final text = chosen == null ? null : await readIgnoreFile(chosen);
    return IgnoreSnapshot(files: files, selected: chosen, text: text);
  }

  @override
  Future<List<IgnoreFileRef>> untrackedIgnoreFiles() async {
    const project = IgnoreFileRef.gitignore('.gitignore');
    final paths = await repo.untrackedGitignoreFiles();
    return [
      for (final path in paths)
        if (path != project.path) IgnoreFileRef.gitignore(path),
    ];
  }

  @override
  Future<String> readIgnoreFile(IgnoreFileRef file) async =>
      repo.readTextFile(await _ignorePath(file));

  @override
  Future<List<IgnoreAppend>> appendIgnoreLines(IgnoreFileRef file, List<String> patterns) async =>
      repo.appendIgnoreLines(await _ignorePath(file), patterns);

  @override
  Future<bool> replaceIgnoreLine(
    IgnoreFileRef file,
    int number,
    String expected,
    String? replacement,
  ) async => repo.replaceIgnoreLine(await _ignorePath(file), number, expected, replacement);

  @override
  Future<void> insertIgnoreLine(IgnoreFileRef file, int number, String text) async =>
      repo.insertIgnoreLine(await _ignorePath(file), number, text);

  @override
  Future<void> createIgnoreFile(IgnoreFileRef file) async =>
      repo.createIgnoreFile(await _ignorePath(file));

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
      unawaited(_watchPlanning().then((_) {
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
