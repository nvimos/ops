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
import 'projects.dart';
import '../timing/ui_timing.dart';

part 'workspace_reload.dart';
part 'workspace_edits.dart';
part 'workspace_archive.dart';
part 'workspace_git.dart';
part 'workspace_milestones.dart';

/// Every planning file of the repo, parsed and linked. Files are read through the backend (Neovim's
/// files.*, so unsaved edits there show up too, or the disk), kept in memory, and read again file by
/// file as the backend's planning watcher reports them (see Reloading).
///
/// Construct with [Workspace.new]; the concrete type is private so load/git/edit/archive/milestone
/// helpers can live in part-file mixins without a circular `on` constraint.
abstract class Workspace extends ChangeNotifier {
  Workspace._(this.session);

  factory Workspace(Session session) = _Workspace;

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

  /// How the planning folder's tasks name their projects (config.yml and the `project:` tags).
  Projects projects = const Projects();

  /// Show only this project's tasks (and their changes); off shows every project's.
  bool projectOnly = true;
  List<Spec> specs = [];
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
  final _changeOf = <String, Change?>{};

  /// Each finished write gets the next generation number; a write in flight is counted in
  /// [_writing]. A read that began before a write finished (or while one runs) drops that path, so
  /// the old text it read cannot replace the optimistic edit.
  int _writeGen = 0;
  final _writing = <String, int>{};
  final _writtenAt = <String, int>{};

  void _beginWrite(String path) => _writing[path] = (_writing[path] ?? 0) + 1;

  void _endWrite(String path) {
    final left = (_writing[path] ?? 1) - 1;
    left <= 0 ? _writing.remove(path) : _writing[path] = left;
    _writtenAt[path] = ++_writeGen;
  }

  /// Whether a read started at [gen] is too old for [path]: a write to it was running or finished
  /// after the read began.
  bool _writeAfter(String path, int gen) => (_writing[path] ?? 0) > 0 || (_writtenAt[path] ?? 0) > gen;

  /// Our own writes, by path, and when: the git hint they cause doesn't need a reload.
  final _ownWrites = <String, DateTime>{};

  /// Raw lines of a loaded planning file (or null).
  List<String>? file(String path) => _files[path];

  static const dirs = ['backlog', 'openspec'];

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

  /// A path (relative to the planning folder) the Tasks mode reads, or a folder under one.
  static bool isPlanning(String rel) =>
      rel == 'index.tsv' || dirs.any((d) => rel == d || rel.startsWith('$d/'));

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Sort by a key computed once per item (task numbers come from parsing the front matter).
  static List<T> _sortedBy<T>(Iterable<T> items, int Function(T) key) {
    final keyed = [for (final x in items) (key(x), x)]..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final k in keyed) k.$2];
  }

  static int _num(String id) => int.tryParse(RegExp(r'^\d+').firstMatch(id)?.group(0) ?? '') ?? 1 << 30;

  // Projects ----------------------------------------------------------------------------------

  /// This repo's project in a shared planning folder, if `.nvimos` names one.
  String? get project => tracking?.project;

  /// Whether the project filter applies: a project is named and [projectOnly] is on.
  bool get filtering => project != null && projectOnly;

  /// A task belongs to the project when it names it, or names no project (see [Projects]).
  bool belongs(Task t) {
    final p = project;
    return p == null || projects.shows(t.labels, p);
  }

  /// The warning when this repo's project is a name the planning folder does not know.
  String? get projectWarning => projects.unknown(project);

  /// A change belongs with its task; one without a task goes by the project tags of its `Tags:`
  /// line, and is shared when that names no project.
  bool changeBelongs(Change c) {
    final t = c.taskId == null ? null : task(c.taskId!);
    if (t != null) return belongs(t);
    final p = project;
    return p == null || projects.of(c.tags).isEmpty || projects.shows(c.tags, p);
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

  Task? task(String id) => allTasks.where((t) => t.id.toUpperCase() == id.toUpperCase()).firstOrNull;

  Change? changeFor(Task t) => changes
      .where((c) => c.taskId == t.id.toUpperCase())
      .fold<Change?>(null, (best, c) => best == null || (best.archived && !c.archived) ? c : best);

  Task? taskFor(Change c) => c.taskId == null ? null : task(c.taskId!);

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

  /// Which branches' commits name which task or proposal.
  BranchMarks marks = BranchMarks.empty;

  /// The backend, the default branch and every branch tip [marks] were read for.
  String? _marksKey;

  MarkTargets? _targets;
  Object? _targetsOf;

  /// Branches linked by hand (task id -> branch); they win over the commit marks and the names.
  final links = <String, String>{};

  /// The last status the app set by itself after a tick (see [toggleCheck]); the view offers Undo.
  final autoStatus = ValueNotifier<AutoStatus?>(null);

  /// The [AutoStatus] whose Undo just succeeded (the Log notes it).
  final autoStatusUndone = ValueNotifier<AutoStatus?>(null);

  static final _changeRe = RegExp(r'^(openspec/changes/(?:archive/)?[^/]+)/');

  /// The change folder a path belongs to (`openspec/changes/<id>` or `.../archive/<dated-id>`).
  static String? _changeDir(String path) {
    final d = _changeRe.firstMatch(path)?.group(1);
    return d == 'openspec/changes/archive' ? null : d;
  }

  // Implemented by part-file mixins. Declared here so mixins can call across concerns.
  Future<void> load();
  Future<void> loadPaths(Set<String> paths, {Map<String, DateTime> mtimes = const {}});
  Future<void> statCheck();
  void _forget(String path);
  void _rebuild();
  Future<void> _countAhead({bool missing = false});
  void _planMilestones();
  List<LineEdit> _milestoneNameFix(String path, List<LineEdit> edits);
  Future<String?> _fixProposalOf(String path);

  Future<String?> edit(String path, List<LineEdit> edits);
  Future<String?> setTaskStatus(Task t, String status);
  Future<String?> setTaskPriority(Task t, String priority);
  Future<String?> setTaskMilestone(Task t, String name);
  Future<String?> setChangeMilestone(Change c, String name);
  Future<String?> setTaskDue(Task t, String day);
  Future<String?> setChangeDue(Change c, String day);
  Future<String?> toggleCheck(String path, Check c, {bool cycle = false});
  Future<String?> undoAutoStatus(AutoStatus a);
  Future<String?> archive(Change c, {DateTime? now});
  String newChangePrompt(String sentence);
  Future<(String?, int?)> newChange(String sentence);
  int get nextTaskNumber;
  Future<(String?, String)> createTask({
    required String title,
    String status = 'To Do',
    List<String> labels = const [],
    List<String> description = const [],
    List<String> originalNotes = const [],
  });
  String get defaultBranch;
  Future<void> linkBranch(Task t, String? branch);
  Future<void> readMarks();
  MarkTargets get markTargets;
  String? branchFor(Task t);
  List<String> reviewBranches(Task t);
  List<String> changeReviewBranches(Change c);
  Milestone? milestoneFile(String id, String name);
  String taskMilestone(Task t);
  String plannedMilestone(Change c);
  Future<String?> createMilestone(String title, {DateTime? due});
  List<Change> changesOf(String name);
  List<Task> tasksOf(String name);
  Change? proposalOf(Task t);
}

class _Workspace extends Workspace
    with WorkspaceReload, WorkspaceEdits, WorkspaceArchive, WorkspaceGit, WorkspaceMilestones {
  _Workspace(super.session) : super._() {
    _gate = ShownGate(session.shownMode, const {'tasks', 'pullRequest'}, _gitMoved);
    session.gitChanged.addListener(_onGit);
    _watchPlanning();
    load();
    _statTimer = Timer.periodic(Workspace.statEvery, (_) {
      if (!_gate.defer()) statCheck();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _gen++;
    WorkspaceReload._release(_running);
    WorkspaceReload._release(_queued);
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