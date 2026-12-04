import 'dart:async';

import 'package:flutter/foundation.dart';

import '../backend/repo_backend.dart';
import '../backend/models.dart';
import '../state/session.dart';
import '../state/shown_gate.dart';
import 'archive.dart';
import 'auto_status.dart';
import 'commit_marks.dart';
import 'edits.dart';
import 'markdown.dart';
import 'milestones.dart';
import 'model.dart';
import 'parse.dart';
import '../timing/ui_timing.dart';

/// Every planning file of the repo, parsed and linked. Files are read through the backend (Neovim's
/// files.*, so unsaved edits there show up too, or the disk), kept in memory, and read again file by
/// file as the backend's planning watcher reports them (see Reloading).
class Workspace extends ChangeNotifier {
  Workspace(this.session) {
    _gate = ShownGate(session.shownMode, const {'tasks', 'pullRequest'}, _gitMoved);
    session.gitChanged.addListener(_onGit);
    _watchPlanning();
    load();
    _statTimer = Timer.periodic(statEvery, (_) {
      if (!_gate.defer()) statCheck();
    });
  }

  /// Tasks (and Pull request, which reads the branches and the review links) show what git hints
  /// move; hidden, a moved index or ref and the stat timer only mark it stale, and one
  /// [_gitMoved] runs when shown (TASK-192). The planning watcher and the first and new-backend
  /// loads stay live.
  late final ShownGate _gate;

  final Session session;

  /// The tasks and changes of this project (see [projectOnly]); [allTasks] and [allChanges] hold
  /// every one in the planning folder.
  List<Task> tasks = [];
  List<Change> changes = [];
  List<Task> allTasks = [];
  List<Change> allChanges = [];

  /// Where the planning lives (the repo, or the folder its `.nvimos` names) and this repo's project.
  Tracking? tracking;

  /// The project labels the planning folder knows (`projects:` in backlog/config.yml).
  Set<String> projects = {};

  /// Show only this project's tasks (and their changes); off shows every project's.
  bool projectOnly = true;
  List<Spec> specs = [];
  List<LegacyItem> legacy = [];
  List<Milestone> milestones = [];

  /// There are Backlog.md milestone files; without any, the archive months stand in.
  bool milestonesFromFile = false;

  /// The Backlog.md milestone files, active and archived (completed), by due date.
  List<Milestone> milestoneFiles = [];

  /// The milestone files by lowercased id and title.
  Map<String, Milestone> _milestoneByKey = {};

  static int _byDate(Milestone a, Milestone b) {
    final x = a.date, y = b.date;
    if (x == null || y == null) return x != null ? -1 : (y != null ? 1 : a.name.compareTo(b.name));
    return x.compareTo(y);
  }

  /// Each change's milestone name, by change folder (see `planMilestones`).
  Map<String, String> _milestoneOf = {};

  /// The tasks planned for each milestone (by name), and each planned task's proposal (by task id);
  /// worked out with the milestones, so the Milestones view reads them, not the task list.
  Map<String, List<Task>> _tasksOf = {};
  Map<String, Change> _proposalOf = {};
  List<String> statuses = defaultStatuses;
  String projectName = '';
  Branches? branches;
  bool loading = false;
  bool loaded = false;
  String? error;

  /// Commits ahead of the default branch, per branch name (filled for linked branches).
  final ahead = <String, int>{};

  Timer? _debounce;
  bool _disposed = false;
  int _gen = 0;

  /// The load queued behind the running one, as the completer its callers wait on, and the one of
  /// the queued load that runs now (for [dispose]).
  Completer<void>? _queued, _running;
  Map<String, List<String>> _files = {};
  Map<String, DateTime> _mtimes = {};

  /// Parsed models per file (changes per folder), so an edit re-parses only its own file.
  final _taskOf = <String, Task>{};
  final _specOf = <String, Spec>{};
  final _legacyOf = <String, List<LegacyItem>>{};
  final _changeOf = <String, Change?>{};

  /// Edits made so far, and the edit count when each path was last edited: a load that started
  /// before an edit keeps the edited text instead of the older one it read.
  int _edits = 0;
  final _editedAt = <String, int>{};

  /// Our own writes, by path, and when: the git hint they cause doesn't need a reload.
  final _ownWrites = <String, DateTime>{};

  /// Raw lines of a loaded planning file (or null).
  List<String>? file(String path) => _files[path];

  static const dirs = ['backlog', 'openspec', 'legacy'];

  // Reloading ---------------------------------------------------------------------------------
  //
  // The planning is kept in memory; a change costs what it changed (OpenSpec change
  // ops-tasks-incremental-reload). The backend's planning watcher names the files that changed and
  // only those are read again ([loadPaths]). A git hint (index, refs) reads no planning file: it
  // refreshes the branches and ahead counts and runs the stat check, which reads only files whose
  // mtime moved (a watcher event that got lost). So does a timer every 5 minutes. A full [load]
  // is for opening, a new backend, a watcher that can't say what changed, and the refresh by hand.

  /// The backend the planning watcher listens to, by [Session.epoch].
  late int _epoch = session.epoch;
  StreamSubscription<PlanningChange>? _planningSub;
  Timer? _statTimer, _gitDebounce, _pathsDebounce;
  final _pending = <String>{};

  /// How often the stat check runs on its own.
  static const statEvery = Duration(minutes: 5);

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
    return isPlanning(rel) ? rel : null;
  }

  /// A path (relative to the planning folder) the Tasks mode reads, or a folder under one.
  static bool isPlanning(String rel) => rel == 'index.tsv' || dirs.any((d) => rel == d || rel.startsWith('$d/'));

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
      await _countAhead();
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
  Future<void> statCheck() async {
    final b = session.backend;
    if (b == null || !loaded || loading || _disposed) return;
    final List<FileEntry> entries;
    try {
      entries = await UiTiming.instance.time('tasks.statCheck', () => b.listFiles(dirs));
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
    _reload().whenComplete(() => _release(next));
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
        final entries = await b.listFiles(dirs);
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
        await _countAhead();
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

  void _forget(String path) {
    _taskOf.remove(path);
    _specOf.remove(path);
    _legacyOf.remove(path);
    final dir = _changeDir(path);
    if (dir != null) _changeOf.remove(dir);
  }

  static final _taskRe = RegExp(r'^backlog/(archive/)?tasks/task-');
  static final _specRe = RegExp(r'^openspec/specs/([^/]+)/spec\.md$');
  static final _changeRe = RegExp(r'^(openspec/changes/(?:archive/)?[^/]+)/');

  /// The change folder a path belongs to (`openspec/changes/<id>` or `.../archive/<dated-id>`).
  static String? _changeDir(String path) {
    final d = _changeRe.firstMatch(path)?.group(1);
    return d == 'openspec/changes/archive' ? null : d;
  }

  /// Forget the models of files that are gone.
  void _prune(Map<String, List<String>> files) {
    _taskOf.removeWhere((p, _) => !files.containsKey(p));
    _specOf.removeWhere((p, _) => !files.containsKey(p));
    _legacyOf.removeWhere((p, _) => !files.containsKey(p));
    final dirs = {for (final p in files.keys) ?_changeDir(p)};
    _changeOf.removeWhere((d, _) => !dirs.contains(d));
  }

  /// Build the models from the file contents in memory. Only files without a parsed model (new or
  /// changed) are parsed again, so an edit costs one file, not the whole repo.
  void _rebuild() => UiTiming.instance.sync('tasks.rebuild', _parseAll);

  void _parseAll() {
    final files = _files;
    final cfg = files['backlog/config.yml'];
    if (cfg != null) {
      final (st, name) = parseBacklogConfig(cfg);
      statuses = st;
      projectName = name;
      projects = parseBacklogProjects(cfg).toSet();
    }
    final changeFiles = <String, Map<String, List<String>>>{};
    for (final MapEntry(key: p, value: lines) in files.entries) {
      if (_taskRe.hasMatch(p)) {
        _taskOf[p] ??= parseTask(p, lines, mtime: _mtimes[p]);
      } else if (_specRe.hasMatch(p)) {
        _specOf[p] ??= parseSpec(p.split('/')[2], Doc(p, lines));
      } else if (p.startsWith('legacy/') && p.endsWith('.md')) {
        _legacyOf[p] ??= parseLegacy(p.substring(7), lines);
      } else if (_changeDir(p) case final dir? when !_changeOf.containsKey(dir)) {
        changeFiles.putIfAbsent(dir, () => {})[p] = lines;
      }
    }
    for (final MapEntry(key: dir, value: fs) in changeFiles.entries) {
      _changeOf[dir] = parseChanges(fs, _mtimes).firstOrNull;
    }
    _prune(files);
    allTasks = _sortedBy(_taskOf.values, (t) => t.number);
    allChanges = _sortedBy([for (final c in _changeOf.values) ?c], (c) => _num(c.id));
    _filter();
    specs = _specOf.values.toList()..sort((a, b) => a.capability.compareTo(b.capability));
    legacy = [for (final p in files.keys) ...?_legacyOf[p]];
    milestoneFiles = [
      for (final MapEntry(key: p, value: lines) in files.entries) ?parseMilestoneFile(p, lines),
    ]..sort(_byDate);
    _milestoneByKey = {
      // a title can't shadow an id: the ids go in last
      for (final m in milestoneFiles) m.name.toLowerCase(): m,
      for (final m in milestoneFiles) m.id.toLowerCase(): m,
    };
    milestonesFromFile = milestoneFiles.isNotEmpty;
    _planMilestones();
  }

  // Projects ----------------------------------------------------------------------------------

  /// This repo's project in a shared planning folder, if `.nvimos` names one.
  String? get project => tracking?.project;

  /// Whether the project filter applies: a project is named and [projectOnly] is on.
  bool get filtering => project != null && projectOnly;

  /// A task belongs to the project when it has its label, or no known project's label (shared).
  /// Without `projects:` in config.yml, only tasks with the label belong.
  bool belongs(Task t) {
    final p = project;
    if (p == null || t.labels.contains(p)) return true;
    return projects.isNotEmpty && !t.labels.any(projects.contains);
  }

  /// A change belongs with its task; one without a task is shared.
  bool changeBelongs(Change c) {
    final t = c.taskId == null ? null : task(c.taskId!);
    return t == null || belongs(t);
  }

  void _filter() {
    tasks = filtering ? allTasks.where(belongs).toList() : allTasks;
    changes = filtering ? allChanges.where(changeBelongs).toList() : allChanges;
  }

  void setProjectOnly(bool on) {
    projectOnly = on;
    _filter();
    _planMilestones();
    _notify();
  }

  /// [path] (relative to the planning folder) as an absolute path, for a program started outside
  /// Neovim (a new nvim-qt).
  String fullPath(String path) {
    final t = tracking;
    return t == null || path.contains(':/') || path.startsWith('/') ? path : '${t.root}/$path';
  }

  /// [path] (relative to the planning folder) as Neovim should open it: absolute when the planning
  /// folder is outside the repo.
  String absolute(String path) {
    final t = tracking;
    return t == null || !t.elsewhere ? path : '${t.root}/$path';
  }

  // Edits -------------------------------------------------------------------------------------

  /// Apply edits to a file: in memory first (the UI updates at once), then through Neovim. If the
  /// write is refused (the file changed, unsaved buffer), reload and return the error.
  Future<String?> edit(String path, List<LineEdit> edits) async {
    final lines = _files[path];
    if (lines == null) return '$path is not loaded';
    edits = [...edits, ..._milestoneNameFix(path, edits)];
    final span = UiTiming.instance.span('tasks.edit');
    _files[path] = applyEdits(lines, edits);
    _editedAt[path] = ++_edits;
    _ownWrites[path] = DateTime.now();
    _forget(path);
    _rebuild();
    _notify();
    span.mark('optimistic');
    span.markPainted();
    final err = await session.run((b) => b.setLines(path, edits));
    _ownWrites[path] = DateTime.now(); // its git hint comes after the write
    span.mark('saved');
    if (err != null) await load();
    span.end();
    return err ?? await _fixProposalOf(path);
  }

  /// Status of a task, kept in sync in its change's proposal and in index.tsv.
  Future<String?> setTaskStatus(Task t, String status) async {
    if (t.status == status) return null;
    final err = await edit(t.path, [taskStatusEdit(t, status)]);
    if (err != null) return err;
    final c = changeFor(t);
    final ce = c == null ? null : changeStatusEdit(c, status);
    if (ce != null) {
      final e = await edit(c!.proposal!.path, [ce]);
      if (e != null) return e;
    }
    final index = _files['index.tsv'];
    final ie = index == null ? null : indexStatusEdit(index, t.id, status);
    if (ie != null) return edit('index.tsv', [ie]);
    return null;
  }

  Future<String?> setTaskPriority(Task t, String priority) =>
      t.priority == priority ? Future.value(null) : edit(t.path, [taskPriorityEdit(t, priority)]);

  /// The name and the file id to write for a milestone picked by [name]: the file's title and id,
  /// or the name alone when it has no file.
  (String, String) _milestoneRef(String name) {
    final m = milestoneFile('', name.trim());
    return m == null ? (name.trim(), '') : (m.name, m.id);
  }

  /// Plan a task for the milestone [name] ('' takes the plan off): its `milestone:` field, and
  /// `milestone_id:` when the milestone has a file.
  Future<String?> setTaskMilestone(Task t, String name) => UiTiming.instance.time('tasks.setMilestone', () async {
    final (n, id) = _milestoneRef(name);
    if (t.milestone == n && t.milestoneId == id) return null;
    return edit(t.path, taskMilestoneEdits(t, n, id: id));
  });

  /// Plan a change: through its task when it has one (the task owns the milestone), else the
  /// proposal's `Milestone:` and `Milestone-Id:` lines.
  Future<String?> setChangeMilestone(Change c, String name) {
    final t = taskFor(c);
    if (t != null) return setTaskMilestone(t, name);
    return UiTiming.instance.time('tasks.setMilestone', () async {
      final (n, id) = _milestoneRef(name);
      if (c.milestone == n && c.milestoneId == id) return null;
      if (c.proposal == null) return '${c.dir} has no proposal.md';
      final edits = changeMilestoneEdits(c, n, id: id);
      return edits.isEmpty ? null : edit(c.proposal!.path, edits);
    });
  }

  /// The last status the app set by itself after a tick (see [toggleCheck]); the view offers Undo.
  final autoStatus = ValueNotifier<AutoStatus?>(null);

  /// The [AutoStatus] whose Undo just succeeded (the Log notes it).
  final autoStatusUndone = ValueNotifier<AutoStatus?>(null);

  /// Toggle a checkbox. Ticking the last open box of a task (or of its change's tasks.md) moves the
  /// task on: to Needs Test when only hand checks are left, to Done when nothing is.
  ///
  /// [cycle]: go one step round the marks (open, x, ., ~, n) instead of ticking.
  Future<String?> toggleCheck(String path, Check c, {bool cycle = false}) async {
    final lines = _files[path];
    if (lines == null || c.line >= lines.length) return '$path changed; refresh';
    final err = await edit(path, [toggleCheckEdit(lines, c, cycle: cycle)]);
    if (err != null || nextMark(c.mark, cycle: cycle) != 'x') return err;
    return _autoStatus(path);
  }

  /// After a tick in [path]: the task's checks, or its change's Build / Verify groups.
  Future<String?> _autoStatus(String path) async {
    final task = _taskOf[path];
    final change = task == null ? allChanges.where((c) => c.tasks?.path == path).firstOrNull : null;
    final t = task ?? (change == null ? null : taskFor(change));
    if (t == null) return null;
    final groups = change?.checkGroups ?? [];
    bool isVerify(String title) => title.toLowerCase().contains('verify');
    final next = autoStatusAfterTick(
      status: t.status,
      build: task != null
          ? [...task.acceptance, ...task.definitionOfDone]
          : [for (final (title, cs) in groups) if (!isVerify(title)) ...cs],
      verify: task != null ? task.verify : [for (final (title, cs) in groups) if (isVerify(title)) ...cs],
      statuses: statuses,
    );
    if (next == null) return null;
    final from = t.status;
    final err = await setTaskStatus(t, next);
    if (err == null) autoStatus.value = AutoStatus(t.id, from, next);
    return err;
  }

  /// Undo an [AutoStatus]: put the task's status back.
  Future<String?> undoAutoStatus(AutoStatus a) async {
    final t = task(a.taskId);
    if (t == null) return null;
    final err = await setTaskStatus(t, a.from);
    if (err == null) autoStatusUndone.value = a;
    return err;
  }

  /// Archive a change: `openspec archive` when the CLI is installed; otherwise merge its deltas
  /// into `openspec/specs/<capability>/spec.md`, move the folder to
  /// `openspec/changes/archive/<date>-<id>`, and only then mark it (and its task) Done.
  Future<String?> archive(Change c, {DateTime? now}) async {
    final b = session.backend;
    if (b == null) return 'not connected';
    final version = await b.cli('openspec', ['--version']);
    if (version.code == 0) {
      final r = await b.cli('openspec', ['archive', c.id, '--yes']);
      await load();
      return r.code == 0 ? null : (r.stderr.isEmpty ? r.stdout : r.stderr).trim();
    }
    return _archiveWithoutCli(c, now ?? DateTime.now());
  }

  /// The fallback when `openspec` is missing. Done is never the first write: the specs are merged
  /// and the folder moved before the task or the proposal status changes. A failed spec write or a
  /// failed move puts the original spec bytes back through the same backend (a spec that did not
  /// exist is removed) and leaves the task and the change folder as they were. The proposal lives
  /// in the change folder, so its Status line is written after the move, at the archived path.
  Future<String?> _archiveWithoutCli(Change c, DateTime date) async {
    final b = session.backend;
    if (b == null) return 'not connected';

    final byCap = <String, List<Delta>>{};
    for (final d in c.deltas) {
      byCap.putIfAbsent(d.capability, () => []).add(d);
    }
    final merges = <({String path, List<String>? old, List<String> merged})>[];
    for (final e in byCap.entries) {
      final path = 'openspec/specs/${e.key}/spec.md';
      final old = _files[path];
      merges.add((path: path, old: old, merged: mergeDeltas(old, e.key, c.id, e.value)));
    }

    final dest = archiveDir(c, date);
    // An existing destination is an error, not an overwrite, and nothing is written yet.
    if (await b.pathExists(dest)) {
      return 'nvimos: move failed: $dest already exists';
    }

    // Original bytes, not the lines setLines would write back: a restore must not re-serialize.
    final snaps = <({String path, List<int>? bytes})>[];
    for (final m in merges) {
      snaps.add((path: m.path, bytes: await b.readBytes(m.path)));
    }

    Future<void> restore(int count) async {
      for (final s in snaps.take(count)) {
        if (s.bytes == null) {
          await b.deleteFile(s.path);
        } else {
          await b.writeBytes(s.path, s.bytes!);
        }
      }
    }

    for (var i = 0; i < merges.length; i++) {
      final m = merges[i];
      final old = m.old;
      final err = await session.run(
        (b) => old == null
            ? b.create(m.path, m.merged)
            : b.setLines(m.path, [LineEdit(0, old.length, m.merged, expect: old)]),
      );
      if (err != null) {
        await restore(i + 1);
        await load();
        return err;
      }
    }

    final moveErr = await session.run((b) => b.move(c.dir, dest));
    if (moveErr != null) {
      await restore(snaps.length);
      await load();
      return moveErr;
    }

    // The move has succeeded, so a failure here cannot leave a Done change in the active folder.
    final doneErr = await _markArchivedDone(c, dest);
    await load();
    return doneErr;
  }

  /// Task status, the archived proposal's Status line, and index.tsv. The proposal path is [dest],
  /// not the active folder the change was loaded from.
  Future<String?> _markArchivedDone(Change c, String dest) async {
    final t = taskFor(c);
    if (t != null && t.status != 'Done') {
      final err = await edit(t.path, [taskStatusEdit(t, 'Done')]);
      if (err != null) return err;
      final pe = await _writeProposalDone(c, dest);
      if (pe != null) return pe;
      final index = _files['index.tsv'];
      final ie = index == null ? null : indexStatusEdit(index, t.id, 'Done');
      return ie == null ? null : edit('index.tsv', [ie]);
    }
    if (c.status != 'Done') return _writeProposalDone(c, dest);
    return null;
  }

  Future<String?> _writeProposalDone(Change c, String dest) async {
    if (c.proposal == null) return null;
    final e = changeStatusEdit(c, 'Done');
    if (e == null) return null;
    final name = c.proposal!.path.split('/').last;
    return session.run((b) => b.setLines('$dest/$name', [e]));
  }

  /// What the agent is asked to do for "New change".
  String newChangePrompt(String sentence) {
    final n = nextTaskNumber;
    final t = tracking;
    return [
      'Draft an OpenSpec change for this, in this repo, and stop there (no code):',
      '',
      sentence.trim(),
      '',
      if (t != null && t.elsewhere) ...[
        'The planning files are in ${t.root} (named by ${t.file}); the paths below are relative to it.',
        '',
      ],
      if (project != null) ...['Give the task the label "$project" (this repo\'s project there).', ''],
      'Follow openspec/config.yaml and the layout of the other folders in openspec/changes/:',
      '- openspec/changes/<id>/proposal.md with "# <title>", "Status: To Do (backlog TASK-$n)", ## Why,',
      '  ## What Changes, ## Impact;',
      '- openspec/changes/<id>/tasks.md with "## 1. Build" and "## 2. Verify" checklists, kept apart;',
      '- spec deltas in openspec/changes/<id>/specs/<capability>/spec.md (## ADDED / MODIFIED / REMOVED',
      '  Requirements, ### Requirement: and #### Scenario: blocks) only if behavior changes;',
      '- the matching Backlog.md task backlog/tasks/task-$n - <slug>.md (front matter id: TASK-$n,',
      '  title, status: To Do, created_date, labels, dependencies) with ## Description and ## Verify,',
      '  like the other task files;',
      '- the row for TASK-$n in index.tsv if the file exists.',
      'Use <id> = "$n-<short-slug>". Touch nothing else.',
    ].join('\n');
  }

  /// Start an agent (claude -p) that drafts a change and its task. Returns (error, job id).
  Future<(String?, int?)> newChange(String sentence) async {
    int? id;
    final err = await session.run((b) async {
      id = await b.startJob(
        'claude',
        ['-p', '--permission-mode', 'acceptEdits', '--allowedTools', 'Read,Write,Edit,Glob,Grep'],
        stdin: newChangePrompt(sentence),
        label: 'new change: ${sentence.trim()}',
      );
    });
    return (err, id);
  }

  /// Over every project's tasks: they share the numbers.
  int get nextTaskNumber => allTasks.fold<int>(0, (n, t) => t.number > n ? t.number : n) + 1;

  /// Create a task file (Backlog.md format). Returns (error, new task id).
  Future<(String?, String)> createTask({
    required String title,
    String status = 'To Do',
    List<String> labels = const [],
    List<String> description = const [],
    List<String> originalNotes = const [],
  }) async {
    final n = nextTaskNumber;
    final p = project;
    final (path, lines) = newTaskFile(
      number: n,
      title: title,
      status: status,
      labels: p == null || labels.contains(p) ? labels : [p, ...labels],
      description: description,
      originalNotes: originalNotes,
    );
    final err = await session.run((b) => b.create(path, lines));
    if (err == null) {
      _files[path] = lines;
      _forget(path);
      _rebuild();
      _notify();
    }
    return (err, 'TASK-$n');
  }

  /// Sort by a key computed once per item (task numbers come from parsing the front matter).
  static List<T> _sortedBy<T>(Iterable<T> items, int Function(T) key) {
    final keyed = [for (final x in items) (key(x), x)]..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final k in keyed) k.$2];
  }

  static int _num(String id) => int.tryParse(RegExp(r'^\d+').firstMatch(id)?.group(0) ?? '') ?? 1 << 30;

  String get defaultBranch {
    final names = branches?.list.map((b) => b.name).toSet() ?? {};
    return names.contains('main') ? 'main' : (names.contains('master') ? 'master' : (branches?.current ?? 'main'));
  }

  /// Link a task to a branch by hand (null unlinks); counts its commits.
  Future<void> linkBranch(Task t, String? branch) async {
    if (branch == null) {
      links.remove(t.id);
    } else {
      links[t.id] = branch;
    }
    await _countAhead();
    _notify();
  }

  /// Which branches' commits name which task or proposal.
  BranchMarks marks = BranchMarks.empty;

  /// The backend, the default branch and every branch tip [marks] were read for.
  String? _marksKey;

  /// Read the commit marks again when a branch tip moved: one git call for all branches, none for
  /// an index or a planning change. An older relay has no such call: no marks, the name rule.
  Future<void> readMarks() async {
    final b = session.backend, list = branches?.list ?? const <Branch>[];
    if (b == null || _disposed || list.isEmpty) return;
    final base = defaultBranch;
    final key = [session.epoch, base, for (final x in list) '${x.name} ${x.sha}'].join('\n');
    if (key == _marksKey) return;
    _marksKey = key;
    var next = BranchMarks.empty;
    try {
      final commits = await UiTiming.instance.time('tasks.marks', () => b.branchMessages(base));
      if (_disposed || key != _marksKey) return; // a tip moved meanwhile: a newer read has it
      next = BranchMarks.of(commits, previous: marks);
    } catch (_) {
      if (_disposed || key != _marksKey) return;
      _marksKey = null; // the next git hint tries again
    }
    final same = marks.isEmpty && next.isEmpty;
    marks = next;
    if (same) return;
    await _countAhead(missing: true);
    _notify();
  }

  MarkTargets? _targets;
  Object? _targetsOf;

  /// The loaded tasks and proposals the marks are looked up in, made once per parse (over every
  /// project's: they share the ids).
  MarkTargets get markTargets {
    final of = (allTasks, allChanges); // equal while both lists are the same instances
    if (_targets == null || _targetsOf != of) {
      _targetsOf = of;
      _targets = MarkTargets(allTasks, allChanges);
    }
    return _targets!;
  }

  /// [missing]: only the linked branches without a count yet (their marks were just read).
  Future<void> _countAhead({bool missing = false}) async {
    final b = session.backend;
    if (b == null) return;
    final linked = <String>{for (final t in tasks) ?branchFor(t)};
    ahead.removeWhere((name, _) => !linked.contains(name));
    for (final name in linked) {
      if (missing && ahead.containsKey(name)) continue;
      try {
        ahead[name] = (await b.log(defaultBranch, name)).length;
      } catch (_) {}
    }
  }

  Task? task(String id) => allTasks.where((t) => t.id.toUpperCase() == id.toUpperCase()).firstOrNull;

  Change? changeFor(Task t) => changes
      .where((c) => c.taskId == t.id.toUpperCase())
      .fold<Change?>(null, (best, c) => best == null || (best.archived && !c.archived) ? c : best);

  Task? taskFor(Change c) => c.taskId == null ? null : task(c.taskId!);

  /// Branches linked by hand (task id -> branch); they win over the commit marks and the names.
  final links = <String, String>{};

  bool _hasBranch(String name) => branches?.list.any((b) => b.name == name) ?? false;

  /// The branch linked by hand, while it exists.
  String? _linked(Task t) {
    final manual = links[t.id];
    return manual != null && _hasBranch(manual) ? manual : null;
  }

  /// The one branch of a task: linked by hand, else the one whose commits name the task, else the
  /// one the name rule finds. When several branches name the task, the name rule picks among them,
  /// or there is none: no branch is picked in silence.
  String? branchFor(Task t) {
    final manual = _linked(t);
    if (manual != null) return manual;
    final marked = marks.task(t.id).where(_hasBranch).toList();
    if (marked.length == 1) return marked.single;
    final named = _namedAfter(t);
    return marked.isEmpty || marked.contains(named) ? named : null;
  }

  /// The branches the Pull request button of a task offers: the one linked by hand, else every
  /// one whose commits name the task, else the one the name rule finds.
  List<String> reviewBranches(Task t) {
    final manual = _linked(t);
    if (manual != null) return [manual];
    final marked = marks.task(t.id).where(_hasBranch).toList();
    return marked.isEmpty ? [?_namedAfter(t)] : marked;
  }

  /// The same for a proposal: its task's hand link, else the branches whose commits name the
  /// proposal, then its task's. Without a task: those, else the branch with its id in the name.
  List<String> changeReviewBranches(Change c) {
    final t = taskFor(c);
    final manual = t == null ? null : _linked(t);
    if (manual != null) return [manual];
    final marked = marks.proposal(c.id).where(_hasBranch);
    if (t != null) return {...marked, ...reviewBranches(t)}.toList();
    if (marked.isNotEmpty) return marked.toList();
    final id = c.id.toLowerCase(), base = defaultBranch;
    return [?branches?.list.where((b) => b.name != base && b.name.toLowerCase().contains(id)).firstOrNull?.name];
  }

  /// The name rule: the task's id (task-17, task_17) or its change's id in the branch name.
  String? _namedAfter(Task t) {
    final list = branches?.list ?? [];
    final n = t.number;
    final re = RegExp('task[-_]?$n(?!\\d)', caseSensitive: false);
    final change = changeFor(t);
    for (final b in list) {
      if (b.name == defaultBranch) continue;
      if (re.hasMatch(b.name)) return b.name;
      if (change != null && b.name.toLowerCase().contains(change.id.toLowerCase())) return b.name;
    }
    return null;
  }

  List<String> get labels {
    final s = <String>{for (final t in tasks) ...t.labels};
    return s.toList()..sort();
  }

  /// Changes that ever touched a requirement (by name), newest first.
  List<(Change, Delta)> changesTouching(String requirement) {
    final out = <(Change, Delta)>[];
    for (final c in changes) {
      for (final d in c.deltas) {
        if (d.requirement.name.toLowerCase() == requirement.toLowerCase()) out.add((c, d));
      }
    }
    out.sort((a, b) => (b.$1.archiveDate ?? DateTime(9999)).compareTo(a.$1.archiveDate ?? DateTime(9999)));
    return out;
  }

  /// The milestone file an id and a name mean: by the id first when it names a file (so a renamed
  /// milestone still resolves, and the id wins when the two disagree), else the name matched
  /// against the ids (`m-3`), then the titles, ignoring case. Null for a name without a file.
  Milestone? milestoneFile(String id, String name) {
    final byId = id.isEmpty ? null : _milestoneByKey[id.toLowerCase()];
    if (byId != null && byId.id.toLowerCase() == id.toLowerCase()) return byId;
    return name.isEmpty ? null : _milestoneByKey[name.toLowerCase()];
  }

  /// The milestone name an id and a name come to: the file's current title, else the name.
  String _milestoneName(String id, String name) => milestoneFile(id, name)?.name ?? name;

  /// The milestone a task is planned for (its `milestone_id`, else its `milestone:`); '' for none.
  String taskMilestone(Task t) => _milestoneName(t.milestoneId, t.milestone);

  /// The milestone a change is planned for by hand: its task's when it has a task, else the
  /// proposal's own `Milestone:` / `Milestone-Id:` lines; '' when neither.
  String plannedMilestone(Change c) {
    final t = taskFor(c);
    return t != null ? taskMilestone(t) : _milestoneName(c.milestoneId, c.milestone);
  }

  /// A task whose `milestone_id` (or a task-less proposal whose `Milestone-Id:`) names a file with
  /// another title (renamed since): the edit that writes the current title into its name line,
  /// unless [edits] touch that line already. Only on an edit of the file, never just from reading.
  List<LineEdit> _milestoneNameFix(String path, List<LineEdit> edits) {
    final (lines, i, id, name, line) = switch (_taskOf[path]) {
      final t? => (t.lines, t.front.keyLines['milestone'] ?? -1, t.milestoneId, t.milestone, (String n) => 'milestone: ${yamlScalar(n)}'),
      null => switch (_ownProposal(path)) {
        final c? => (c.proposal!.lines, c.milestoneLine, c.milestoneId, c.milestone, (String n) => 'Milestone: $n'),
        null => (const <String>[], -1, '', '', (String n) => n),
      },
    };
    final m = id.isEmpty ? null : milestoneFile(id, '');
    if (i < 0 || m == null || m.name == name) return [];
    if (edits.any((e) => e.first <= i && i < e.last || e.first == i)) return [];
    return [LineEdit(i, i + 1, [line(m.name)], expect: [lines[i]])];
  }

  /// The change whose own `proposal.md` is [path], when it has no task (with a task, the task
  /// holds the milestone).
  Change? _ownProposal(String path) {
    final dir = _changeDir(path);
    final c = dir == null ? null : _changeOf[dir];
    if (c == null || c.proposal?.path != path || taskFor(c) != null) return null;
    return c;
  }

  /// After an edit of another file of a change (a box in its tasks.md): the proposal's stale
  /// milestone name, if any, gets the current title too, as an edit of the proposal itself would.
  Future<String?> _fixProposalOf(String path) async {
    final dir = _changeDir(path);
    final p = dir == null ? null : _changeOf[dir]?.proposal?.path;
    if (p == null || p == path || _milestoneNameFix(p, const []).isEmpty) return null;
    return edit(p, const []);
  }

  /// A new Backlog.md milestone file (`backlog/milestones/m-<N> - <title>.md`) for [title], unless
  /// one with that title exists. In memory first, so a task can be planned for it at once.
  Future<String?> createMilestone(String title, {DateTime? due, String description = ''}) async {
    title = title.trim();
    if (title.isEmpty || milestoneFile('', title) != null) return null;
    final span = UiTiming.instance.span('tasks.createMilestone');
    final (path, lines) = newMilestoneFile(nextMilestoneId(milestoneFiles), title, due: due, description: description);
    _files[path] = lines;
    _ownWrites[path] = DateTime.now();
    _rebuild();
    _notify();
    span.markPainted();
    final err = await session.run((b) => b.create(path, lines));
    _ownWrites[path] = DateTime.now();
    if (err != null) await load();
    span.end();
    return err;
  }

  /// The milestones from the milestone files or the archive months, plus the planned ones.
  void _planMilestones() {
    final planned = plannedMilestone;
    final dated = milestonesFromFile ? milestoneFiles : monthlyMilestones(changes.where((c) => planned(c).isEmpty).toList());
    final tasksPlanned = [
      for (final t in tasks)
        if (taskMilestone(t) case final n when n.isNotEmpty) (task: t, name: n),
    ];
    final plan = planMilestones(dated, [
      for (final c in changes) (key: c.dir, archived: c.archived, archiveDate: c.archiveDate, planned: planned(c)),
      // a task planned for a milestone no change is in still makes it a milestone
      for (final p in tasksPlanned) (key: 'task:${p.task.path}', archived: p.task.archived, archiveDate: null, planned: p.name),
    ]);
    milestones = plan.milestones;
    _milestoneOf = plan.of;
    _planTasks(tasksPlanned);
  }

  /// Each planned task under its milestone, and its proposal: the change it names
  /// ([Task.changeRef]; an active folder wins over an archived one), else the change whose
  /// Status line names it ([changeFor]).
  void _planTasks(List<({Task task, String name})> planned) {
    final byId = <String, Change>{
      for (final archived in [true, false])
        for (final c in allChanges)
          if (c.archived == archived) c.id.toLowerCase(): c,
    };
    final tasksOf = <String, List<Task>>{};
    final proposalOf = <String, Change>{};
    for (final (:task, :name) in planned) {
      tasksOf.putIfAbsent(name, () => []).add(task);
      final c = task.changeRef.isEmpty ? changeFor(task) : byId[task.changeRef.toLowerCase()] ?? changeFor(task);
      if (c != null) proposalOf[task.id] = c;
    }
    _tasksOf = tasksOf;
    _proposalOf = proposalOf;
  }

  /// The changes of the milestone named [name] ([openMilestone] included).
  List<Change> changesOf(String name) => changes.where((c) => _milestoneOf[c.dir] == name).toList();

  /// The tasks planned for the milestone named [name] (by their `milestone:` field), in task order.
  List<Task> tasksOf(String name) => _tasksOf[name] ?? const [];

  /// The proposal a planned task belongs to, if any (see [_planTasks]).
  Change? proposalOf(Task t) => _proposalOf[t.id];

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _gen++;
    _release(_running); // callers waiting for a queued load are let go
    _release(_queued);
    _queued = null;
    _debounce?.cancel();
    _gitDebounce?.cancel();
    _pathsDebounce?.cancel();
    _statTimer?.cancel();
    _planningSub?.cancel();
    session.gitChanged.removeListener(_onGit);
    _gate.dispose();
    autoStatus.dispose();
    autoStatusUndone.dispose();
    super.dispose();
  }
}
