part of 'workspace.dart';

/// Planning watch, full and path loads, git-hint refresh, and in-memory parse.
mixin WorkspaceReload on Workspace {
  void _watchPlanning() {
    _planningSub?.cancel();
    _planningSub = session.backend?.planningChanges.listen(_onPlanning);
  }

  void _onPlanning(PlanningChange c) {
    if (c.all) return _soon(load);
    final rel = {for (final p in c.paths) ?_relative(p)};
    if (rel.isEmpty) return;
    _pending.addAll(rel);
    _pathsDebounce?.cancel();
    _pathsDebounce = Timer(const Duration(milliseconds: 200), _flushPending);
  }

  void _flushPending() {
    if (_pending.isEmpty || _disposed) return;
    final paths = {..._pending};
    _pending.clear();
    loadPaths(paths);
  }

  /// [p] relative to the planning folder, if it is a planning path (the relay's write hints are
  /// absolute).
  String? _relative(String p) {
    var rel = p.replaceAll(r'\', '/');
    final root = tracking?.root.replaceAll(r'\', '/');
    if (root != null && rel.toLowerCase().startsWith('${root.toLowerCase()}/')) rel = rel.substring(root.length + 1);
    return Workspace.isPlanning(rel) ? rel : null;
  }

  static bool _wanted(String p) => p.endsWith('.md') || p.endsWith('.yml');

  void _soon(void Function() f) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), f);
  }

  void _onGit() {
    if (session.epoch != _epoch) {
      // Connected, reconnected or another folder opened: a new backend, a new watcher.
      _epoch = session.epoch;
      _watchPlanning();
      return _soon(load);
    }
    if (!loaded) return _soon(load);
    final hint = session.gitHint;
    final why = asList(hint['why']).map(str).toSet();
    final moved = hint['refs'] == true || hint['index'] == true || why.contains('fs');
    if (!moved || _gate.defer()) return;
    _gitDebounce?.cancel();
    _gitDebounce = Timer(const Duration(milliseconds: 200), _gitMoved);
  }

  /// The index or a ref moved: the branches and the ahead counts may have, the planning files not
  /// (the watcher names those); the stat check catches what a watcher missed.
  Future<void> _gitMoved() async {
    final b = session.backend;
    if (b == null || loading || _disposed) return;
    final span = UiTiming.instance.span('tasks.git');
    try {
      branches = await b.branches();
      await _countAhead(missing: false);
    } catch (_) {
      // A git error leaves the last branches; the next hint tries again.
    }
    _notify();
    unawaited(readMarks());
    await statCheck();
    span.end();
  }

  /// Compare every planning file's mtime with the one read, and read only those that moved, are
  /// new or are gone. One listing, no file contents unless something moved.
  @override
  Future<void> statCheck() async {
    final b = session.backend;
    if (b == null || !loaded || loading || _disposed) return;
    final List<FileEntry> entries;
    try {
      entries = await UiTiming.instance.time('tasks.statCheck', () => b.listFiles(Workspace.dirs));
    } catch (_) {
      return;
    }
    if (loading || _disposed) return;
    final moved = <String, DateTime>{};
    final seen = <String>{};
    for (final e in entries) {
      if (!_wanted(e.path)) continue;
      seen.add(e.path);
      if (!_files.containsKey(e.path) || _mtimes[e.path] != e.mtime) moved[e.path] = e.mtime;
    }
    final gone = [
      for (final p in _files.keys)
        if (p != 'index.tsv' && !seen.contains(p)) p,
    ];
    if (moved.isEmpty && gone.isEmpty) return;
    await loadPaths({...moved.keys, ...gone}, mtimes: moved);
  }

  /// Read [paths] (relative to the planning folder) again and re-parse only them; a path that is
  /// gone drops its task, change or spec, a folder (moved or deleted whole) is listed again.
  /// [mtimes] from a listing win over the read's own. While a full load runs, they wait for it.
  @override
  Future<void> loadPaths(Set<String> paths, {Map<String, DateTime> mtimes = const {}}) async {
    final b = session.backend;
    if (b == null || _disposed) return;
    if (loading || !loaded) {
      _pending.addAll(paths);
      if (!loading) _soon(load);
      return;
    }
    final mine = paths.where((p) => !_isOwnWrite(p)).toSet();
    if (mine.isEmpty) return;
    final span = UiTiming.instance.span('tasks.loadPaths');
    final gen = _gen;
    final edits = _edits;
    final when = {...mtimes};
    try {
      final read = <String>{for (final p in mine) if (_wanted(p) || p == 'index.tsv') p};
      final folders = [for (final p in mine) if (!_wanted(p) && p != 'index.tsv') p];
      if (folders.isNotEmpty) {
        for (final f in folders) {
          read.addAll(_files.keys.where((k) => k.startsWith('$f/')));
        }
        for (final e in await b.listFiles(folders)) {
          if (!_wanted(e.path)) continue;
          read.add(e.path);
          when[e.path] = e.mtime;
        }
      }
      if (read.isEmpty) return;
      final texts = await b.readFiles([...read]);
      if (gen != _gen || _disposed) return; // a full load started meanwhile: it has them
      var changed = false;
      for (final t in texts) {
        final p = t.path;
        if ((_editedAt[p] ?? 0) > edits) continue; // edited in Ops meanwhile: the edit is newer
        if (!t.exists) {
          if (_files.remove(p) != null) {
            _mtimes.remove(p);
            _forget(p);
            changed = true;
          }
          continue;
        }
        _mtimes[p] = when[p] ?? t.mtime ?? _wholeSeconds(DateTime.now());
        final old = _files[p];
        if (old != null && listEquals(old, t.lines)) continue;
        _files[p] = t.lines;
        _forget(p);
        changed = true;
      }
      if (changed) {
        _rebuild();
        _notify();
      }
    } catch (_) {
      // The files can't be read now; the stat check or the next change tries again.
    } finally {
      span.end();
    }
  }

  static DateTime _wholeSeconds(DateTime t) => DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch ~/ 1000 * 1000);

  /// A path the app itself wrote in the last few seconds (the hint may name it absolute).
  bool _isOwnWrite(String p) {
    final cutoff = DateTime.now().subtract(const Duration(seconds: 3));
    _ownWrites.removeWhere((_, t) => t.isBefore(cutoff));
    final rel = p.replaceAll(r'\', '/');
    return _ownWrites.keys.any((w) => rel == w || rel.endsWith('/$w'));
  }

  /// Reload everything. A call while a load runs queues one more load after it, so a stream of
  /// hints can't keep restarting it. The future completes after the first load that started after
  /// the call, so a caller that awaits it (like `archive`) sees the files it just wrote, and no
  /// load queued later holds it back. Without a backend, or after [dispose], it completes at once.
  @override
  Future<void> load() {
    if (session.backend == null || _disposed) return Future.value();
    if (loading || _queued != null) return (_queued ??= Completer<void>()).future;
    return _reload();
  }

  void _startQueued() {
    final next = _queued;
    if (next == null) return;
    _queued = null;
    _running = next;
    _reload().whenComplete(() => WorkspaceReload._release(next));
  }

  static void _release(Completer<void>? c) {
    if (c != null && !c.isCompleted) c.complete();
  }

  Future<void> _reload() async {
    final b = session.backend;
    if (b == null) return;
    final span = UiTiming.instance.span('tasks.load');
    final gen = ++_gen;
    final edits = _edits;
    loading = true;
    _notify();
    try {
      final (entries, texts) = await UiTiming.instance.time('tasks.load/read', () async {
        tracking = await _tracking(b);
        final entries = await b.listFiles(Workspace.dirs);
        final wanted = entries.where((e) => e.path.endsWith('.md') || e.path.endsWith('.yml')).toList();
        return (entries, await b.readFiles([...wanted.map((e) => e.path), 'index.tsv']));
      });
      if (gen != _gen) return;
      final fresh = {
        for (final t in texts)
          if (t.exists) t.path: t.lines,
      };
      // Edited while this load ran: the edit is newer than what was read.
      for (final MapEntry(key: p, value: at) in _editedAt.entries) {
        if (at > edits && _files[p] != null) fresh[p] = _files[p]!;
      }
      _mtimes = {for (final e in entries) e.path: e.mtime};
      _invalidate(fresh);
      _files = fresh;
      _rebuild();
      await UiTiming.instance.time('tasks.load/git', () async {
        branches = await b.branches();
        await _countAhead(missing: false);
      });
      if (gen != _gen) return;
      error = null;
      loaded = true;
    } catch (e) {
      // A backend that was left (disconnect, another folder) fails its reads: not an error here.
      if (gen == _gen && identical(b, session.backend)) error = '$e';
    } finally {
      if (gen == _gen) {
        span.end();
        loading = false;
        _notify();
        unawaited(readMarks()); // after the load, which doesn't wait for it
        if (_queued != null) {
          _startQueued();
        } else if (_pending.isNotEmpty) {
          // Changed while the load read: it may have read the older text.
          _flushPending();
        }
      }
    }
  }

  /// Null with a backend that has no tracking.lua yet (planning in the repo root, no filter).
  Future<Tracking?> _tracking(RepoBackend b) async {
    try {
      return await b.tracking();
    } catch (_) {
      return null;
    }
  }

  /// Drop the parsed models of files whose text differs in [next], or that are gone.
  void _invalidate(Map<String, List<String>> next) {
    for (final p in {..._files.keys, ...next.keys}) {
      final a = _files[p], b = next[p];
      if (a == null || b == null || (!identical(a, b) && !listEquals(a, b))) _forget(p);
    }
  }

  @override
  void _forget(String path) {
    _taskOf.remove(path);
    _specOf.remove(path);
    _legacyOf.remove(path);
    final dir = Workspace._changeDir(path);
    if (dir != null) _changeOf.remove(dir);
  }

  static final _taskRe = RegExp(r'^backlog/(archive/)?tasks/task-');
  static final _specRe = RegExp(r'^openspec/specs/([^/]+)/spec\.md$');

  /// Forget the models of files that are gone.
  void _prune(Map<String, List<String>> files) {
    _taskOf.removeWhere((p, _) => !files.containsKey(p));
    _specOf.removeWhere((p, _) => !files.containsKey(p));
    _legacyOf.removeWhere((p, _) => !files.containsKey(p));
    final dirs = {for (final p in files.keys) ?Workspace._changeDir(p)};
    _changeOf.removeWhere((d, _) => !dirs.contains(d));
  }

  /// Build the models from the file contents in memory. Only files without a parsed model (new or
  /// changed) are parsed again, so an edit costs one file, not the whole repo.
  @override
  void _rebuild() => UiTiming.instance.sync('tasks.rebuild', _parseAll);

  /// The project names, from config.yml and the tasks' own `project:` tags; a repo project that is
  /// none of them goes to the Log, once.
  void _readProjects(List<String> cfg) {
    final before = projectWarning;
    projects = Projects(
      listed: parseBacklogProjects(cfg).toSet(),
      aliases: parseProjectAliases(cfg),
      tagged: {
        for (final t in allTasks)
          for (final l in t.labels)
            if (l.startsWith(Projects.prefix)) l.substring(Projects.prefix.length),
      },
    );
    final now = projectWarning;
    if (now != null && now != before) session.notices.record(now, failure: true);
  }

  void _parseAll() {
    final files = _files;
    final cfg = files['backlog/config.yml'];
    if (cfg != null) {
      final (st, name) = parseBacklogConfig(cfg);
      statuses = st;
      projectName = name;
    }
    final changeFiles = <String, Map<String, List<String>>>{};
    for (final MapEntry(key: p, value: lines) in files.entries) {
      if (_taskRe.hasMatch(p)) {
        _taskOf[p] ??= parseTask(p, lines, mtime: _mtimes[p]);
      } else if (_specRe.hasMatch(p)) {
        _specOf[p] ??= parseSpec(p.split('/')[2], Doc(p, lines));
      } else if (p.startsWith('legacy/') && p.endsWith('.md')) {
        _legacyOf[p] ??= parseLegacy(p.substring(7), lines);
      } else if (Workspace._changeDir(p) case final dir? when !_changeOf.containsKey(dir)) {
        changeFiles.putIfAbsent(dir, () => {})[p] = lines;
      }
    }
    for (final MapEntry(key: dir, value: fs) in changeFiles.entries) {
      _changeOf[dir] = parseChanges(fs, _mtimes).firstOrNull;
    }
    _prune(files);
    allTasks = Workspace._sortedBy(_taskOf.values, (t) => t.number);
    allChanges = Workspace._sortedBy([for (final c in _changeOf.values) ?c], (c) => Workspace._num(c.id));
    _readProjects(cfg ?? const []);
    _filter();
    specs = _specOf.values.toList()..sort((a, b) => a.capability.compareTo(b.capability));
    legacy = [for (final p in files.keys) ...?_legacyOf[p]];
    milestoneFiles = [
      for (final MapEntry(key: p, value: lines) in files.entries) ?parseMilestoneFile(p, lines),
    ]..sort(Workspace._byDate);
    _milestoneByKey = {
      // a title can't shadow an id: the ids go in last
      for (final m in milestoneFiles) m.name.toLowerCase(): m,
      for (final m in milestoneFiles) m.id.toLowerCase(): m,
    };
    milestonesFromFile = milestoneFiles.isNotEmpty;
    _planMilestones();
  }
}