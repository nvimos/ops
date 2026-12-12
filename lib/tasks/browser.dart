import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import 'day_clock.dart';
import 'deadlines.dart';
import 'inbox.dart';
import 'markdown.dart' show Check;
import 'milestones.dart';
import 'model.dart';
import 'sorter.dart';
import 'workspace.dart';
import '../timing/ui_timing.dart';

export 'milestones.dart' show openMilestone;

/// What the Tasks mode's main list shows.
enum TView { inbox, deadlines, tasks, changes, specs, legacy, milestones }

// Selection keys: what the detail panel shows. A task is selected by its id (String).

class ChangeKey {
  const ChangeKey(this.dir);
  final String dir;
  @override
  bool operator ==(Object other) => other is ChangeKey && other.dir == dir;
  @override
  int get hashCode => dir.hashCode;

  /// The change's folder name: what the debug bar and the copied UI state show.
  @override
  String toString() => dir.split('/').last;
}

class LegacyKey {
  const LegacyKey(this.file, this.line);
  final String file;
  final int line;
  @override
  bool operator ==(Object other) => other is LegacyKey && other.file == file && other.line == line;
  @override
  int get hashCode => Object.hash(file, line);
}

class SpecKey {
  const SpecKey(this.capability, this.requirement);
  final String capability, requirement;
  @override
  bool operator ==(Object other) => other is SpecKey && other.capability == capability && other.requirement == requirement;
  @override
  int get hashCode => Object.hash(capability, requirement);
}

/// A milestone ('Next' is the open one).
class MilestoneKey {
  const MilestoneKey(this.name);
  final String name;
  @override
  bool operator ==(Object other) => other is MilestoneKey && other.name == name;
  @override
  int get hashCode => name.hashCode;
}


/// Changes of a milestone (see `planMilestones`): open ones first, then archived, newest first.
List<Change> milestoneChanges(Workspace ws, String name) =>
    ws.changesOf(name)..sort((a, b) => (b.archiveDate ?? DateTime(9999)).compareTo(a.archiveDate ?? DateTime(9999)));

/// One line of a milestone's detail: a proposal, a task under it, or a group label.
sealed class MilestoneItem {
  const MilestoneItem();
}

/// A proposal: one of the milestone's changes, or the proposal of a task planned here that is
/// itself planned elsewhere ([here] false).
class MilestoneProposal extends MilestoneItem {
  const MilestoneProposal(this.change, {this.here = true});
  final Change change;
  final bool here;
}

/// A task planned for the milestone; [nested] under the proposal line above it.
class MilestoneTask extends MilestoneItem {
  const MilestoneTask(this.task, {this.nested = true});
  final Task task;
  final bool nested;
}

class MilestoneGroup extends MilestoneItem {
  const MilestoneGroup(this.label);
  final String label;
}

/// Label of the group of planned tasks that name no proposal.
const tasksWithoutProposal = 'Tasks without a proposal';

/// A milestone's lines: each of its changes with the planned tasks that belong to it, then the
/// proposals of planned tasks whose change is planned elsewhere, then the tasks with no proposal.
List<MilestoneItem> milestoneItems(Workspace ws, String name) {
  final byProposal = <String, List<Task>>{};
  final loose = <Task>[];
  final proposals = <String, Change>{};
  for (final t in ws.tasksOf(name)) {
    final c = ws.proposalOf(t);
    if (c == null) {
      loose.add(t);
    } else {
      byProposal.putIfAbsent(c.dir, () => []).add(t);
      proposals[c.dir] = c;
    }
  }
  final changes = milestoneChanges(ws, name);
  final here = {for (final c in changes) c.dir};
  return [
    for (final c in changes) ...[
      MilestoneProposal(c),
      for (final t in byProposal[c.dir] ?? const <Task>[]) MilestoneTask(t),
    ],
    for (final MapEntry(key: dir, value: ts) in byProposal.entries)
      if (!here.contains(dir)) ...[
        MilestoneProposal(proposals[dir]!, here: false),
        for (final t in ts) MilestoneTask(t),
      ],
    if (loose.isNotEmpty) ...[
      const MilestoneGroup(tasksWithoutProposal),
      for (final t in loose) MilestoneTask(t, nested: false),
    ],
  ];
}

/// A task counts as done for a milestone's progress when it is Done or archived.
bool taskDone(Task t) => t.archived || t.status == 'Done';

String fmtDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

extension LegacyLookup on Workspace {
  LegacyItem? legacyAt(LegacyKey k) => legacy.where((l) => l.file == k.file && l.line == k.line).firstOrNull;

  /// A task created from this legacy item (its original notes start with the item's line).
  String? promotedAs(LegacyItem l) =>
      tasks.where((t) => t.originalNotes.isNotEmpty && t.originalNotes.first.contains(l.text)).firstOrNull?.id;

  /// What archiving [c] will do, one line each, for the confirmation.
  List<String> archiveLines(Change c) {
    final caps = {for (final d in c.deltas) d.capability};
    final t = taskFor(c);
    return [
      if (caps.isNotEmpty) 'Its ${c.deltas.length} requirement changes go into the living spec (${caps.join(', ')}).',
      if (t != null) '${t.id} is marked Done.',
      'The folder moves to openspec/changes/archive/.',
    ];
  }
}

/// A new task's fields drafted from a legacy note: the text without commit hashes and
/// "untested", labelled legacy and its group, the note kept as original notes.
({String title, List<String> labels, List<String> notes}) promoteDraft(LegacyItem l) => (
  title: l.text.replaceAll(RegExp(r'\s*\(([0-9a-f]{7,10}(, )?)+\)'), '').replaceAll(RegExp(r';?\s*untested\s*$'), ''),
  labels: ['legacy', l.group],
  notes: ['- [${l.done ? 'x' : ' '}] ${l.text}', ...l.notes],
);

/// A row of the main list: a group header, or an item with its selection key and what it shows
/// (a Task, Change, Deadline, InboxItem, LegacyItem, Requirement or milestone name).
class ListRow {
  ListRow.header(String this.title, int this.count) : key = null, data = null;
  ListRow.item(this.key, Object this.data) : title = null, count = null;

  final String? title;
  final int? count;
  final Object? key;
  final Object? data;
  bool get isHeader => title != null;
}

/// A sidebar entry: a view, a status filter or a label filter, with its count.
class NavTarget {
  const NavTarget(this.label, this.view, {this.status, this.byLabel, this.count = 0});

  final String label;
  final TView view;

  /// For [TView.tasks]: 'open', a status, or null for all.
  final String? status;

  /// For [TView.tasks]: a label filter.
  final String? byLabel;
  final int count;
}

/// What the Tasks mode shows: view, filters, grouping, the rows, the selection and J/K movement.
class TaskBrowser extends ChangeNotifier {
  TaskBrowser(this.ws, {required this.lastSeen, this.now});

  /// The time (tests); the machine's when null.
  final DateTime Function()? now;

  /// Today, for the deadlines: the day changing is a notice like any other. The view starts it.
  late final clock = DayClock(now: now)..addListener(notifyListeners);

  DateTime get today => clock.value;

  final _sorters = <Sorter<dynamic>>[];

  /// A sorter whose clicks redraw the rows; made here, not in the constructor, so a hot reload
  /// of a running browser wires it up too.
  Sorter<T> _sorter<T>(List<SortMode<T>> modes, {int start = 0}) {
    final s = Sorter<T>(modes, start: start, descending: true)..addListener(notifyListeners);
    _sorters.add(s);
    return s;
  }

  @override
  void dispose() {
    for (final s in _sorters) {
      s.dispose();
    }
    if (_wsHooked) ws.removeListener(_wsChanged);
    clock.dispose();
    selection.dispose();
    selectedRow.dispose();
    super.dispose();
  }

  // The rows, cached --------------------------------------------------------------------------------
  //
  // rows() filters, sorts and groups every task; J/K called it in move() and again in the build. The
  // rows are kept until something they depend on changes: any notice of the browser (a cursor move
  // or selection is not one, it goes to [selection]), any notice of the workspace (every edit,
  // reload or optimistic change notifies it), the task list itself, or the inbox's lastSeen.

  List<ListRow>? _rows;
  Object? _rowsKey;
  bool _rowsStale = true;

  /// Hooked on first use, not in the constructor, so a hot reload of a running browser gets it too.
  bool _wsHooked = false;

  void _wsChanged() => _rowsStale = _navStale = true;

  void _hook() {
    if (_wsHooked) return;
    _wsHooked = true;
    ws.addListener(_wsChanged);
  }

  @override
  void notifyListeners() {
    _rowsStale = _navStale = true;
    super.notifyListeners();
  }

  // The sidebar's entries and counts, cached like the rows: the inbox count alone walks every task,
  // change and branch, and the sidebar is built again on every cursor move.

  final _nav = <String, Object>{};
  Object? _navKey;
  bool _navStale = true;

  T _navCached<T extends Object>(String name, T Function() compute) {
    _hook();
    final key = (ws.tasks, ws.changes, ws.branches, lastSeen(), today);
    if (_navStale || _navKey != key) {
      _nav.clear();
      _navKey = key;
      _navStale = false;
    }
    return _nav.putIfAbsent(name, compute) as T;
  }

  /// The selected item, with a notifier of its own: a cursor move or a click notifies only this, not
  /// the browser, so the sidebar, the list header and the row contents are not built again; only the
  /// rows' highlight and the detail panel listen to it.
  final selection = ValueNotifier<Object?>(null);

  final Workspace ws;

  /// When the inbox was last marked seen.
  final DateTime Function() lastSeen;

  TView view = TView.inbox;
  String? statusFilter = 'open'; // 'open', a status, or null for all
  String? labelFilter;
  String groupBy = 'status';
  String query = '';

  /// [query] lowercased, once per keystroke rather than once per item.
  String _q = '';
  /// Task id (String), ChangeKey, LegacyKey, SpecKey or MilestoneKey; setting it notifies [selection].
  Object? get selected => selection.value;
  set selected(Object? key) => selection.value = key;

  /// The row (index into [rows]) the current item was picked on: an item shows up twice when it is
  /// grouped by label, and only that row is lit and stepped from. Stale after a reload: see [currentRow].
  final selectedRow = ValueNotifier<int?>(null);

  /// The one row that is the current item: the picked row while it still holds [selected], else the
  /// first row that does; null when nothing is selected.
  int? currentRow() {
    final sel = selected;
    if (sel == null) return null;
    final all = rows();
    final r = selectedRow.value;
    if (r != null && r < all.length && !all[r].isHeader && all[r].key == sel) return r;
    final i = all.indexWhere((x) => !x.isHeader && x.key == sel);
    return i < 0 ? null : i;
  }

  static const groupings = ['status', 'priority', 'label'];

  Task? get selectedTask => selected is String ? ws.task(selected as String) : null;

  // Navigation -----------------------------------------------------------------------------------

  List<NavTarget> navTasks() => _navCached('tasks', _navTasks);

  List<NavTarget> _navTasks() {
    int count(bool Function(Task) f) => ws.tasks.where(f).length;
    return [
      NavTarget('Open tasks', TView.tasks, status: 'open', count: count(isOpen)),
      for (final s in ws.statuses) NavTarget(s, TView.tasks, status: s, count: count((t) => t.status == s)),
      NavTarget('All tasks', TView.tasks, count: ws.tasks.length),
    ];
  }

  List<NavTarget> navSources() => _navCached('sources', _navSources);

  List<NavTarget> _navSources() => [
    NavTarget('Changes', TView.changes, count: ws.changes.where((c) => !c.archived).length),
    NavTarget('Specs', TView.specs, count: ws.specs.fold<int>(0, (n, s) => n + s.requirements.length)),
    NavTarget('Milestones', TView.milestones, count: ws.milestones.length + 1),
    NavTarget('Legacy notes', TView.legacy, count: ws.legacy.length),
  ];

  /// The sidebar's labels by name, or by how many tasks have them (most first).
  bool labelsByCount = false;

  void toggleLabelSort() {
    labelsByCount = !labelsByCount;
    notifyListeners();
  }

  /// Whether the sidebar lists the labels; collapsed at first.
  bool labelsOpen = false;

  void toggleLabelsOpen() {
    labelsOpen = !labelsOpen;
    notifyListeners();
  }

  List<NavTarget> navLabels() => _navCached('labels', _navLabels);

  List<NavTarget> _navLabels() {
    final out = [
      for (final l in ws.labels) NavTarget(l, TView.tasks, byLabel: l, count: ws.tasks.where((t) => t.labels.contains(l)).length),
    ];
    if (labelsByCount) out.sort((a, b) => b.count != a.count ? b.count.compareTo(a.count) : a.label.compareTo(b.label));
    return out;
  }

  int get inboxCount => _navCached('inbox', () => inbox(ws, lastSeen()).length);

  /// Everything with a date, soonest first; worked out once per change of the planning or the day.
  List<Deadline> get deadlines => _navCached('deadlines', () => deadlinesOf(ws));

  /// The Deadlines entry, counting what is overdue or due within a week.
  NavTarget navDeadlines() {
    final all = deadlines; // outside the closure below: one cached value must not compute another
    return _navCached(
      'deadlineEntry',
      () => NavTarget('Deadlines', TView.deadlines, count: all.where((d) => dueSoon(daysUntil(d.day, today))).length),
    );
  }

  /// Every sidebar entry in the order shown: Inbox, Deadlines, the task views by status, the
  /// sources, and the labels when they are open.
  List<NavTarget> navAll() => [
    NavTarget('Inbox', TView.inbox, count: inboxCount),
    navDeadlines(),
    ...navTasks(),
    ...navSources(),
    if (labelsOpen) ...navLabels(),
  ];

  /// Up / Down in the sidebar: the entry [delta] away from the current one becomes the current one.
  void moveNav(int delta) {
    final all = navAll();
    final i = all.indexWhere(isCurrent);
    go(all[(i < 0 ? 0 : i + delta).clamp(0, all.length - 1)]);
  }

  bool isCurrent(NavTarget n) {
    if (n.view != view) return false;
    if (view != TView.tasks) return true;
    return n.byLabel != null ? labelFilter == n.byLabel : labelFilter == null && statusFilter == n.status;
  }

  /// A facet switch (a sidebar entry): `tasks.go` to the painted frame.
  void go(NavTarget n) {
    final span = UiTiming.instance.span('tasks.go');
    view = n.view;
    if (n.view == TView.tasks) {
      statusFilter = n.byLabel != null ? null : n.status;
      labelFilter = n.byLabel;
    }
    notifyListeners();
    span.markPainted();
    span.end();
  }

  void showView(TView v) {
    view = v;
    notifyListeners();
  }

  void showStatus(String? status) => go(NavTarget('', TView.tasks, status: status));

  /// Something outside changed what the rows show (e.g. the inbox was marked seen).
  void refresh() => notifyListeners();

  /// A keystroke in the filter: `tasks.query` to the painted frame.
  void setQuery(String q) {
    final span = UiTiming.instance.span('tasks.query');
    query = q;
    _q = q.toLowerCase();
    notifyListeners();
    span.markPainted();
    span.end();
  }

  void setGroupBy(String g) {
    groupBy = g;
    notifyListeners();
  }

  /// How the tasks, and the changes, are ordered inside each group (the buttons in the header).
  late final taskSort = _sorter<Task>([
    taskCols.title,
    SortMode('By modification time', 'modified', Icons.update, (a, b) => a.mtime.compareTo(b.mtime)),
    SortMode('By creation time', 'created', Icons.event, (a, b) => _byHint ? a.createdHint.compareTo(b.createdHint) : a.created.compareTo(b.created),
        warning: () => creationSuspicious
            ? 'Suspicious: most tasks have the same creation time, so it is probably not when they were '
                  'created. Ordering by the creation date found inside each task instead.'
            : null),
    SortMode('By length of the title', 'length', Icons.straighten, (a, b) => a.title.length.compareTo(b.title.length)),
    taskCols.priority,
    taskCols.id,
    taskCols.status,
    taskCols.checks,
  ], start: 1);

  late final changeSort = _sorter<Change>([
    SortMode('By id', 'id', Icons.tag, (a, b) => a.id.compareTo(b.id)),
    changeCols.title,
    SortMode('By modification time', 'modified', Icons.update, (a, b) => a.mtime.compareTo(b.mtime)),
    SortMode('By length of the title', 'length', Icons.straighten, (a, b) => a.title.length.compareTo(b.title.length)),
    changeCols.stage,
    changeCols.task,
    changeCols.archived,
    changeCols.checks,
  ], start: 2);

  // The columns of each view (the labels above the list): each label sorts by its mode, inside
  // the groups. Views that had no sorting start as listed.

  static int _byText(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());

  /// Done checks as a share of all, so an empty list (0) sorts before a started one.
  static double _share(List<Check> c) => c.isEmpty ? -1 : c.where((x) => x.done).length / c.length;

  static const _priorities = ['urgent', 'high', 'medium', 'low', ''];

  late final taskCols = (
    priority: SortMode<Task>('By priority', 'priority', Icons.flag_outlined,
        (a, b) => _rank(_priorities, a.priority.toLowerCase()).compareTo(_rank(_priorities, b.priority.toLowerCase())),
        cycles: false),
    id: SortMode<Task>('By number', 'number', Icons.tag, (a, b) => a.number.compareTo(b.number), cycles: false),
    status: SortMode<Task>('By status', 'status', Icons.radio_button_checked,
        (a, b) => _rank(ws.statuses, a.status).compareTo(_rank(ws.statuses, b.status)), cycles: false),
    title: SortMode<Task>('By name', 'name', Icons.sort_by_alpha, (a, b) => _byText(a.title, b.title)),
    checks: SortMode<Task>('By checks done', 'checks', Icons.checklist,
        (a, b) => _share([...a.acceptance, ...a.verify]).compareTo(_share([...b.acceptance, ...b.verify])), cycles: false),
  );

  /// Where [v] stands in [order]; unknown values last.
  static int _rank(List<String> order, String v) {
    final i = order.indexOf(v);
    return i < 0 ? order.length : i;
  }

  static const _stages = ['Active', 'Draft', 'Completed'];

  late final changeCols = (
    stage: SortMode<Change>('By stage', 'stage', Icons.radio_button_checked,
        (a, b) => _rank(_stages, a.stage).compareTo(_rank(_stages, b.stage)), cycles: false),
    title: SortMode<Change>('By name', 'name', Icons.sort_by_alpha, (a, b) => _byText(a.title, b.title)),
    task: SortMode<Change>('By task', 'task', Icons.task_alt,
        (a, b) => (ws.taskFor(a)?.number ?? 1 << 30).compareTo(ws.taskFor(b)?.number ?? 1 << 30), cycles: false),
    archived: SortMode<Change>('By archive date', 'archived', Icons.event,
        (a, b) => (a.archiveDate ?? DateTime(9999)).compareTo(b.archiveDate ?? DateTime(9999)), cycles: false),
    checks: SortMode<Change>('By checks done', 'checks', Icons.checklist,
        (a, b) => _share(a.allChecks).compareTo(_share(b.allChecks)), cycles: false),
  );

  late final inboxCols = (
    id: SortMode<InboxItem>('By id', 'id', Icons.tag, (a, b) => (a.task?.number ?? 1 << 30).compareTo(b.task?.number ?? 1 << 30)),
    title: SortMode<InboxItem>('By name', 'name', Icons.sort_by_alpha, (a, b) => _byText(_inboxTitle(a), _inboxTitle(b))),
    why: SortMode<InboxItem>('By reason', 'reason', Icons.info_outline, (a, b) => _byText(a.why, b.why)),
  );

  static String _inboxTitle(InboxItem i) => i.task?.title ?? i.change?.title ?? i.legacy?.text ?? i.branch?.subject ?? '';

  late final inboxSort = _sorter<InboxItem>([Sorter.asListed(), inboxCols.id, inboxCols.title, inboxCols.why]);

  late final specCols = (
    name: SortMode<Requirement>('By name', 'name', Icons.sort_by_alpha, (a, b) => _byText(a.name, b.name)),
    scenarios: SortMode<Requirement>('By scenarios', 'scenarios', Icons.rule,
        (a, b) => a.scenarios.length.compareTo(b.scenarios.length)),
    changes: SortMode<Requirement>('By changes', 'changes', Icons.description_outlined,
        (a, b) => ws.changesTouching(a.name).length.compareTo(ws.changesTouching(b.name).length)),
  );

  late final specSort = _sorter<Requirement>([Sorter.asListed(), specCols.name, specCols.scenarios, specCols.changes]);

  late final legacyCols = (
    done: SortMode<LegacyItem>('By done', 'done', Icons.check_box_outlined, (a, b) => (a.done ? 1 : 0).compareTo(b.done ? 1 : 0)),
    text: SortMode<LegacyItem>('By text', 'text', Icons.sort_by_alpha, (a, b) => _byText(a.text, b.text)),
    section: SortMode<LegacyItem>('By section', 'section', Icons.segment, (a, b) => _byText(a.section, b.section)),
  );

  late final legacySort = _sorter<LegacyItem>([Sorter.asListed(), legacyCols.done, legacyCols.text, legacyCols.section]);

  late final milestoneCols = (
    name: SortMode<String>('By name', 'name', Icons.sort_by_alpha, _byText),
    due: SortMode<String>('By date', 'date', Icons.event,
        (a, b) => (_milestoneDate(a) ?? DateTime(9999)).compareTo(_milestoneDate(b) ?? DateTime(9999))),
    changes: SortMode<String>('By number of changes', 'changes', Icons.description_outlined,
        (a, b) => ws.changesOf(a).length.compareTo(ws.changesOf(b).length)),
    done: SortMode<String>('By share completed', 'done', Icons.checklist,
        (a, b) => _completed(a).compareTo(_completed(b))),
  );

  DateTime? _milestoneDate(String name) => ws.milestones.where((m) => m.name == name).firstOrNull?.date;

  /// The share the row's progress bar shows: completed changes and done tasks of all.
  double _completed(String name) {
    final list = ws.changesOf(name);
    final tasks = ws.tasksOf(name);
    final all = list.length + tasks.length;
    return all == 0 ? -1 : (list.where((c) => c.stage == 'Completed').length + tasks.where(taskDone).length) / all;
  }

  late final milestoneSort =
      _sorter<String>([Sorter.asListed(), milestoneCols.name, milestoneCols.due, milestoneCols.changes, milestoneCols.done]);

  late final deadlineCols = (
    id: SortMode<Deadline>('By id', 'id', Icons.tag, (a, b) => _byText(a.id, b.id)),
    title: SortMode<Deadline>('By name', 'name', Icons.sort_by_alpha, (a, b) => _byText(a.title, b.title)),
    due: SortMode<Deadline>('By date', 'date', Icons.event, (a, b) => a.day.compareTo(b.day)),
  );

  /// "As listed" is soonest first.
  late final deadlineSort = _sorter<Deadline>([Sorter.asListed(), deadlineCols.id, deadlineCols.title, deadlineCols.due]);

  bool _byHint = false;

  /// Most tasks share one creation time (over 80%, from 5 tasks up): the date is no use, it was
  /// probably set by a bulk import or copy, so the order by creation time goes by the hint inside
  /// the task instead.
  bool get creationSuspicious {
    final all = ws.tasks;
    if (all.length < 5) return false;
    final counts = <String, int>{};
    for (final t in all) {
      counts.update(t.created, (n) => n + 1, ifAbsent: () => 1);
    }
    return counts.values.reduce((a, b) => a > b ? a : b) > all.length * 0.8;
  }

  // Selection --------------------------------------------------------------------------------------

  /// Make [key] the current item; [row] is the row it was picked on (a click), which matters when the
  /// item shows in two groups.
  void select(Object? key, {int? row}) {
    selectedRow.value = key == null ? null : row;
    selected = key;
  }

  /// A click on a row: open it, or close it when that very row is already open.
  void toggle(Object? key, {int? row}) =>
      select(selected == key && (row == null || currentRow() == row) ? null : key, row: row);

  void close() => select(null);

  /// Move the selection by [delta] items (J/K), opening the item in the panel. Returns the row
  /// index now selected, or null when there are no items.
  int? move(int delta) {
    final all = rows();
    final positions = [for (var i = 0; i < all.length; i++) if (!all[i].isHeader) i];
    if (positions.isEmpty) return null;
    final at = currentRow();
    final i = at == null ? -1 : positions.indexOf(at);
    final next = i < 0 ? (delta > 0 ? 0 : positions.length - 1) : (i + delta).clamp(0, positions.length - 1);
    select(all[positions[next]].key, row: positions[next]);
    return positions[next];
  }

  /// The next status / priority of the selected task, for S and P.
  String? nextStatus() {
    final t = selectedTask;
    if (t == null) return null;
    return ws.statuses[(ws.statuses.indexOf(t.status) + 1) % ws.statuses.length];
  }

  String? nextPriority() {
    final t = selectedTask;
    if (t == null) return null;
    const order = ['', 'low', 'medium', 'high'];
    return order[(order.indexOf(t.priority.toLowerCase()) + 1) % order.length];
  }

  // Rows -------------------------------------------------------------------------------------------

  static bool isOpen(Task t) => !t.archived && t.status != 'Done' && t.status != 'Dropped';

  bool _matches(String text) => _q.isEmpty || text.toLowerCase().contains(_q);

  /// [_matches] for text that is lowercased already (`Task.searchText`, `Change.searchText`).
  bool _matchesLower(String lower) => _q.isEmpty || lower.contains(_q);

  List<Task> get visibleTasks {
    _byHint = creationSuspicious;
    return taskSort.sorted(_filtered());
  }

  Iterable<Task> _filtered() => ws.tasks.where((t) {
    if (labelFilter != null && !t.labels.contains(labelFilter)) return false;
    if (statusFilter == 'open' && !isOpen(t)) return false;
    if (statusFilter != null && statusFilter != 'open' && t.status != statusFilter) return false;
    return _matchesLower(t.searchText);
  });

  /// The list's rows for the current view, filters and sort; cached (see above).
  List<ListRow> rows() {
    _hook();
    final key = (ws.tasks, lastSeen(), today);
    if (_rows == null || _rowsStale || _rowsKey != key) {
      _rows = _buildRows();
      _rowsKey = key;
      _rowsStale = false;
    }
    return _rows!;
  }

  List<ListRow> _buildRows() => switch (view) {
    TView.inbox => _inboxRows(),
    TView.deadlines => _deadlineRows(),
    TView.tasks => _taskRows(),
    TView.legacy => _legacyRows(),
    TView.milestones => _milestoneRows(),
    TView.specs => _specRows(),
    TView.changes => _changeRows(),
  };

  /// Groups of [items] in [order], each a header and its items; empty groups are left out.
  static List<ListRow> grouped<T>(List<String> order, Map<String, List<T>> groups, Object Function(T) key,
      {String Function(String g)? title}) => [
    for (final g in order)
      if (groups[g]?.isNotEmpty ?? false) ...[
        ListRow.header(title?.call(g) ?? g, groups[g]!.length),
        for (final x in groups[g]!) ListRow.item(key(x), x as Object),
      ],
  ];

  static Map<String, List<T>> groupBy_<T>(Iterable<T> items, Iterable<String> Function(T) keys) {
    final m = <String, List<T>>{};
    for (final x in items) {
      for (final k in keys(x)) {
        m.putIfAbsent(k, () => []).add(x);
      }
    }
    return m;
  }

  static Object _inboxKey(InboxItem i) =>
      i.task?.id ??
      (i.change != null
          ? ChangeKey(i.change!.dir)
          : (i.legacy != null ? LegacyKey(i.legacy!.file, i.legacy!.line) : i.branch?.name ?? ''));

  List<ListRow> _inboxRows() {
    final items = inboxSort.sorted(inbox(ws, lastSeen())
        .where((i) => _matches('${i.task?.title ?? ''} ${i.change?.title ?? ''} ${i.legacy?.text ?? ''} ${i.why}')));
    return grouped([sinceSection, ...attentionSections], groupBy_(items, (i) => [i.section]), _inboxKey);
  }

  List<ListRow> _deadlineRows() {
    final items = deadlineSort.sorted(deadlines.where((d) => _matchesLower(d.searchText)));
    return grouped(dueGroups, groupBy_(items, (d) => [dueGroup(daysUntil(d.day, today))]), (d) => d.key);
  }

  /// What an empty list says.
  String get emptyText => view == TView.deadlines && deadlines.isEmpty
      ? 'Nothing open has a date.\n\nSet one with the Due menu in the detail of a task or a proposal. It is written as '
            "due_date: 'YYYY-MM-DD' in a task, or a Due: YYYY-MM-DD line in a proposal.\nA milestone's due date shows here too."
      : 'Nothing here.';

  List<ListRow> _taskRows() {
    final tasks = visibleTasks;
    switch (groupBy) {
      case 'priority':
        final g = groupBy_(tasks, (t) => [t.priority.toLowerCase()]);
        return grouped(['high', 'medium', 'low', ''], g, (t) => t.id, title: (p) => p.isEmpty ? 'No priority' : p);
      case 'label':
        final g = groupBy_(tasks, (t) => t.labels.isEmpty ? [''] : t.labels);
        return grouped(g.keys.toList()..sort(), g, (t) => t.id, title: (l) => l.isEmpty ? 'No label' : l);
      default:
        return grouped(ws.statuses, groupBy_(tasks, (t) => [t.status]), (t) => t.id);
    }
  }

  List<ListRow> _legacyRows() {
    final items = legacySort.sorted(ws.legacy.where((l) => _matches('${l.file} ${l.section} ${l.text} ${l.notes.join(' ')}')));
    final groups = groupBy_(items, (l) => [l.group]);
    // Years first, newest on top; then the other notes files by name.
    bool year(String g) => RegExp(r'^\d{4}$').hasMatch(g);
    final order = groups.keys.toList()
      ..sort((a, b) => year(a) != year(b) ? (year(a) ? -1 : 1) : (year(a) ? b.compareTo(a) : a.compareTo(b)));
    return grouped(order, groups, (l) => LegacyKey(l.file, l.line));
  }

  List<ListRow> _milestoneRows() {
    final planned = [openMilestone, ...ws.milestones.reversed.where((m) => m.planned).map((m) => m.name)];
    final dated = ws.milestones.reversed.where((m) => !m.planned).map((m) => m.name);
    final title = ws.milestonesFromFile ? 'Milestones' : 'By month of archiving';
    return grouped(
      ['Planned', title],
      {'Planned': milestoneSort.sorted(planned.where(_matches)), title: milestoneSort.sorted(dated.where(_matches))},
      (n) => MilestoneKey(n),
    );
  }

  List<ListRow> _specRows() => [
    for (final sp in ws.specs)
      ...grouped(
        [sp.capability],
        {sp.capability: specSort.sorted(sp.requirements.where((r) => _matches('${sp.capability} ${r.name} ${r.text}')))},
        (r) => SpecKey(sp.capability, r.name),
      ),
  ];

  List<ListRow> _changeRows() {
    final list = changeSort.sorted(ws.changes.where((c) => _matchesLower(c.searchText)));
    return grouped(['Active', 'Draft', 'Completed'], groupBy_(list, (c) => [c.stage]), (c) => ChangeKey(c.dir));
  }

  String get title => switch (view) {
    TView.inbox => 'Inbox',
    TView.deadlines => 'Deadlines',
    TView.changes => 'Changes',
    TView.specs => 'Specs',
    TView.legacy => 'Legacy notes',
    TView.milestones => 'Milestones',
    TView.tasks when labelFilter != null => labelFilter!,
    TView.tasks => switch (statusFilter) {
      'open' => 'Open tasks',
      null => 'All tasks',
      final s => s,
    },
  };
}
