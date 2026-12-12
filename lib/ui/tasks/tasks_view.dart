import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../backend/models.dart';
import '../../state/nvim_launcher.dart';
import '../../state/prefs.dart';
import '../../state/session.dart';
import '../../tasks/auto_status.dart';
import '../../tasks/browser.dart';
import '../../tasks/markdown.dart';
import '../../tasks/model.dart';
import '../../tasks/workspace.dart';
import '../../timing/ui_timing.dart';
import '../error_view.dart';
import '../key_sequence.dart';
import '../nav_history.dart';
import '../nav_keys.dart';
import '../page_step.dart';
import '../ui_dump.dart';
import '../wheel_mode.dart';
import '../widgets.dart';
import 'change_detail.dart';
import 'detail_parts.dart';
import 'dialogs.dart';
import 'due_actions.dart';
import 'legacy_detail.dart';
import 'milestone_detail.dart';
import 'rows.dart';
import 'spec_detail.dart';
import 'task_detail.dart';
import 'tasks_nav.dart';

export '../../tasks/browser.dart' show ChangeKey, LegacyKey, SpecKey, MilestoneKey, TView;

part 'tasks_debug.dart';

/// The Tasks mode: a Linear-style workspace over the repo's OpenSpec and Backlog.md files.
///
/// Page: owns dialogs, keys and event handlers; [TaskBrowser] holds what is shown and selected,
/// [Workspace] the files.
/// The panes of the Tasks mode the arrow keys move between: the Facets, the task list and the
/// detail of the current task (where the keys move from element to element, not by lines).
enum TasksPane { nav, list, detail }

class TasksView extends StatefulWidget {
  const TasksView({super.key, required this.ws, this.onReview, this.onRail});

  /// Gives the keyboard to the mode rail (Left, Tab round the cycle).
  final VoidCallback? onRail;

  final Workspace ws;
  final void Function(Task? task, String branch)? onReview;

  @override
  State<TasksView> createState() => TasksViewState();
}

class TasksViewState extends State<TasksView> with TaskDueActions implements TaskActions {
  final prefs = Prefs.load();
  @override
  late final browser = TaskBrowser(widget.ws, lastSeen: lastSeen);
  Session? _session;

  /// Where the up / down keys act: the Facets' entries or the task list.
  TasksPane pane = TasksPane.list;

  void _goPane(TasksPane p) {
    setState(() => pane = p);
    focus.requestFocus();
  }

  /// Left: from the detail to the list, from the list to the Facets, from the Facets to the rail.
  void _left() => switch (pane) {
    TasksPane.detail => _goPane(TasksPane.list),
    TasksPane.list => _goPane(TasksPane.nav),
    TasksPane.nav => _toRail(),
  };

  /// Right: from the Facets to the list, from the list to the detail of the current task.
  void _right() {
    if (pane == TasksPane.nav) {
      _goPane(TasksPane.list);
    } else if (pane == TasksPane.list) {
      _enterDetail();
    }
  }

  void _navigate(NavKey k) {
    switch (k.dir) {
      case NavDir.up || NavDir.down:
        _step(k.delta);
      case NavDir.left:
        _left();
      case NavDir.right:
        _right();
    }
  }

  // The detail pane ------------------------------------------------------------------------------

  /// The elements of the detail that take the keyboard (buttons, fields, rows), in tree order.
  final _detailScope = FocusScopeNode(debugLabel: 'task detail');

  /// The detail panel's text selection; not a Tab stop, a click in the text takes it.
  final _detailText = FocusNode(debugLabel: 'task detail text', skipTraversal: true);

  List<FocusNode> _detailElements() => _detailScope.traversalDescendants.where((n) => n.canRequestFocus).toList();

  /// Right from the list: the keyboard goes to the first (with [last]: last) element of the current
  /// task's detail. With no element to take it, the pane is still active.
  void _enterDetail({bool last = false}) {
    if (browser.selected == null) move(1); // nothing is current yet: the first task
    if (browser.selected == null) return;
    setState(() => pane = TasksPane.detail);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final els = _detailElements();
      els.isEmpty ? focus.requestFocus() : (last ? els.last : els.first).requestFocus();
    });
  }

  /// Keys while the detail has the keyboard: the direction keys move to the neighbouring element
  /// (Left past the first one goes back to the list); Tab goes through the elements in order, and
  /// on from the last one to the rail; Esc closes the detail. Enter and Space belong to the element.
  KeyEventResult _detailKey(KeyEvent e) {
    final primary = FocusManager.instance.primaryFocus;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      close();
      _goPane(TasksPane.list);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.tab) {
      final els = _detailElements();
      final i = primary == null ? -1 : els.indexOf(primary);
      if (HardwareKeyboard.instance.isShiftPressed) {
        i > 0 ? els[i - 1].requestFocus() : _goPane(TasksPane.list);
      } else {
        i + 1 < els.length ? els[i + 1].requestFocus() : (i < 0 && els.isNotEmpty ? els.first.requestFocus() : _toRail());
      }
      return KeyEventResult.handled;
    }
    final typing = primary?.context?.widget is EditableText || primary?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
    if (k == LogicalKeyboardKey.period && !typing) {
      toggleWide();
      return KeyEventResult.handled;
    }
    final nav = typing ? null : navKey(e);
    if (nav == null) return KeyEventResult.ignored;
    final moved = primary?.focusInDirection(switch (nav.dir) {
      NavDir.up => TraversalDirection.up,
      NavDir.down => TraversalDirection.down,
      NavDir.left => TraversalDirection.left,
      NavDir.right => TraversalDirection.right,
    });
    if (moved != true && nav.dir == NavDir.left) _goPane(TasksPane.list);
    return KeyEventResult.handled;
  }

  /// Up / Down and friends: the next Facets entry or task, whichever pane has the keys.
  void _step(int delta) => pane == TasksPane.nav ? browser.moveNav(delta) : move(delta);

  /// Ctrl+arrow, sent by the shell: only Left and Right go anywhere here.
  void ctrlArrow({required bool vertical, required int dir}) {
    if (vertical) return;
    dir < 0 ? _left() : _right();
  }

  final focus = FocusNode(debugLabel: 'tasks');
  final filterFocus = FocusNode(debugLabel: 'tasks filter');
  final filter = TextEditingController();
  final scroll = ScrollController();

  /// The task detail's scroll; a new selection starts at its top.
  final _detailScroll = ScrollController();

  void _onSelection() {
    if (_detailScroll.hasClients) _detailScroll.jumpTo(0);
  }
  late final _keys = KeySequence({
    '{': () => _step(-3),
    '}': () => _step(3),
    'gg': () => _step(-1 << 20),
    'G': () => _step(1 << 20),
    'o': _openSelectedInNeovim,
  });

  /// Jobs this view started, waiting for their `finished` event.
  final _waiting = <int>{};
  Set<String> _changesBefore = {};

  Workspace get ws => widget.ws;

  /// The detail panel is twice as wide, over the list.
  bool wide = false;

  @override
  PanelWiden get widen => PanelWiden(wide: wide, onToggle: toggleWide);

  void toggleWide() => setState(() => wide = !wide);
  Session get session => _session!;
  Object? get selected => browser.selected;
  String get _repoKey => session.repo?.root ?? 'repo';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_session != null) return;
    _session = SessionScope.read(context);
    session.jobs.addListener(_onJobs);
    ws.autoStatus.addListener(_onAutoStatus);
    browser.selection.addListener(_onSelection);
    ws.links.addAll(prefs.branchLinks(_repoKey));
  }

  /// A tick moved a task on by itself: say so, with Undo.
  void _onAutoStatus() {
    final a = ws.autoStatus.value;
    if (a == null || !mounted) return;
    showAutoStatus(context, '${a.taskId} is ${a.to} now (all boxes ticked)', onUndo: () => _undoAutoStatus(a));
  }

  Future<void> _undoAutoStatus(AutoStatus a) async => _snack(await ws.undoAutoStatus(a));

  bool _detached = false;

  /// The listeners [detach] removes are still on. A mode switch leaves them; only close drops them.
  bool get listening => !_detached;

  /// Drop the listeners from [didChangeDependencies]. Close calls this while the view is still
  /// mounted, then disposes the workspace; [dispose] calls it again. The second call does nothing,
  /// so a listener is never taken off a notifier that is already gone.
  void detach() {
    if (_detached) return;
    _detached = true;
    _session?.jobs.removeListener(_onJobs);
    ws.autoStatus.removeListener(_onAutoStatus);
    browser.selection.removeListener(_onSelection);
  }

  @override
  void dispose() {
    detach();
    _keys.dispose();
    browser.dispose();
    _detailScope.dispose();
    _detailText.dispose();
    focus.dispose();
    filterFocus.dispose();
    filter.dispose();
    scroll.dispose();
    _detailScroll.dispose();
    super.dispose();
  }

  void _snack(String? err) {
    if (mounted) showActionError(context, err);
  }

  // Inbox and jobs -------------------------------------------------------------------------------

  /// When the inbox was last marked seen; the first visit of a repo counts as seen now.
  DateTime lastSeen() {
    final t = prefs.lastSeen(_repoKey);
    if (t != null) return t;
    final now = DateTime.now();
    prefs.setLastSeen(_repoKey, now);
    return now;
  }

  void markSeen() {
    prefs.setLastSeen(_repoKey, DateTime.now());
    browser.refresh();
  }

  void _onJobs() {
    for (final id in [..._waiting]) {
      final j = session.jobs.value[id];
      if (j == null || j.running) continue;
      _waiting.remove(id);
      j.code == 0 ? _agentDone() : _snack('The agent failed (${j.code}): ${_lastLine(j)}');
    }
  }

  static String _lastLine(Job j) => (j.stderr.isNotEmpty ? j.stderr : j.stdout).trim().split('\n').last;

  Future<void> _agentDone() async {
    await ws.load();
    final fresh = ws.changes.where((c) => !_changesBefore.contains(c.dir)).toList();
    if (fresh.isEmpty) return _snack('The agent finished but wrote no change.');
    browser.showView(TView.changes);
    browser.select(ChangeKey(fresh.first.dir));
    _snack('Drafted: ${fresh.first.title}');
  }

  void _cancelJob(Job j) => session.run((b) => b.cancelJob(j.id)).then(_snack);

  // Dialogs --------------------------------------------------------------------------------------

  Future<T?> _dialog<T>(Widget dialog) async {
    final r = await showDialog<T>(context: context, builder: (_) => dialog);
    focus.requestFocus();
    return r;
  }

  Future<void> archive(Change c) async {
    if (await _dialog<bool>(ArchiveDialog(lines: ws.archiveLines(c))) != true) return;
    final err = await ws.archive(c);
    _snack(err);
    if (err == null) browser.close();
  }

  Future<void> newChange() async {
    final sentence = await _dialog<String>(const NewChangeDialog());
    if (sentence == null || sentence.isEmpty) return;
    _changesBefore = {for (final c in ws.changes) c.dir};
    final (err, id) = await ws.newChange(sentence);
    if (err != null) return _snack(err);
    if (id != null) _waiting.add(id);
    _snack('An agent is drafting the change; it shows up here when done.');
  }

  Future<void> promote(LegacyItem l) {
    final d = promoteDraft(l);
    return createTask(title: d.title, labels: d.labels, notes: d.notes);
  }

  Future<void> createTask({String title = '', List<String> labels = const [], List<String> notes = const []}) async {
    final r = await _dialog<NewTask>(NewTaskDialog(statuses: ws.statuses, title: title, labels: labels));
    if (r == null || r.title.trim().isEmpty) return;
    final (err, id) = await ws.createTask(
      title: r.title.trim(),
      status: r.status,
      labels: r.labels,
      description: r.description.isEmpty ? [] : r.description.split('\n'),
      originalNotes: notes,
    );
    _snack(err);
    if (err != null) return;
    browser.showStatus(null);
    browser.select(id);
  }

  Future<void> openPalette() async => (await _dialog<PaletteEntry>(Palette(_paletteEntries())))?.run();

  List<PaletteEntry> _paletteEntries() {
    final t = browser.selectedTask;
    return [
      PaletteEntry('New task', 'c', Icons.add, createTask),
      PaletteEntry('New change (an agent drafts it)', 'agent', Icons.auto_awesome, newChange),
      PaletteEntry('Read every planning file again', 'r', Icons.refresh, refresh),
      for (final n in browser.navTasks()) PaletteEntry(n.label, 'view', Icons.task_alt, () => browser.go(n)),
      for (final n in [browser.navDeadlines(), ...browser.navSources()])
        PaletteEntry(n.label, 'view', Icons.description_outlined, () => browser.go(n)),
      if (t != null) ...[
        for (final s in ws.statuses) PaletteEntry('Set status: $s', t.id, Icons.flag_outlined, () => setStatus(t, s)),
        if (hasEditor)
          PaletteEntry('Open ${t.id} in ${inEditor(editorWord)}', 'file', Icons.open_in_new, () => openInNeovim(t.path, 1)),
      ],
      for (final x in ws.tasks) PaletteEntry('${x.id}  ${x.title}', x.status, Icons.task_alt, () => openTask(x.id)),
      for (final c in ws.changes.where((c) => !c.archived))
        PaletteEntry(c.title, 'change', Icons.description_outlined, () => openChange(c)),
    ];
  }

  // TaskActions ----------------------------------------------------------------------------------

  @override
  void openTask(String id, {bool record = true}) {
    if (ws.task(id) == null) return _snack('$id not found');
    // A link from one task to another: back reopens the one the link came from. A restore passes
    // record: false, so going back does not stack the task it is leaving.
    final from = record ? browser.selectedTask : null;
    if (from != null && from.id != id) {
      NavScope.maybeOf(context)?.push(
        NavPlace('Back to ${from.id}', () {
          if (ws.task(from.id) != null) browser.select(from.id);
        }),
      );
    }
    browser.select(id);
  }

  @override
  void openChange(Change c) => browser.select(ChangeKey(c.dir));

  /// A task line of a milestone's detail.
  void _openPlannedTask(Task t) => openTask(t.id);

  /// The proposal in folder [dir] (a jump from another mode, which records the way back).
  void openChangeDir(String dir) => browser.select(ChangeKey(dir));

  @override
  void close() => browser.close();

  /// a: this project's tasks / every project's in the shared planning folder.
  void toggleProjectOnly() => ws.setProjectOnly(!ws.projectOnly);

  /// Read every planning file again, for a list that looks stale (`r`, the button by the project).
  void refresh() => ws.load();

  /// Open a file in the connected Neovim (in a local folder: the editor Settings names); with Ctrl
  /// held (Ctrl+click), in a new nvim-qt instead.
  @override
  bool get hasEditor => session.hasEditor;

  @override
  String get editorWord => session.editorWord;

  @override
  void openInNeovim(String path, int line) {
    if (!hasEditor) return;
    if (HardwareKeyboard.instance.isControlPressed) {
      openInQt(ws.fullPath(path), line).then(_snack);
    } else {
      session.runEditor((e) => e.open(ws.absolute(path), line)).then(_snack);
    }
  }

  @override
  Future<void> setStatus(Task t, String status) async => _snack(await ws.setTaskStatus(t, status));

  @override
  Future<void> setPriority(Task t, String priority) async => _snack(await ws.setTaskPriority(t, priority));

  @override
  Future<void> setMilestone(Task t, String name) async => _snack(await ws.setTaskMilestone(t, name));

  @override
  Future<void> setChangeMilestone(Change c, String name) async => _snack(await ws.setChangeMilestone(c, name));

  @override
  void createMilestone(String name, DateTime? due) => _createMilestone(name, due);

  Future<void> _createMilestone(String name, DateTime? due) async => _snack(await ws.createMilestone(name, due: due));

  @override
  Future<void> toggleCheck(String path, Check c, {bool cycle = false}) async =>
      _snack(await ws.toggleCheck(path, c, cycle: cycle));

  @override
  Future<void> review(Task? t, String branch) async => widget.onReview?.call(t, branch);

  @override
  Future<void> linkBranch(Task t, String? branch) async {
    await ws.linkBranch(t, branch);
    prefs.setBranchLinks(_repoKey, Map.of(ws.links));
  }

  // Keys -----------------------------------------------------------------------------------------

  void move(int delta) {
    final span = UiTiming.instance.span('tasks.move');
    _scrollTo(browser.move(delta));
    span.markPainted(); // the key press -> the frame with the new highlight and detail
  }

  void _toRail() => widget.onRail?.call();

  /// Tab from the rail: the Facets; Shift+Tab from the rail: the list.
  void enterFromRail({required bool forward}) {
    if (forward) return _goPane(TasksPane.nav);
    browser.selected == null ? _goPane(TasksPane.list) : _enterDetail(last: true);
  }

  void _page(int dir) {
    final view = scroll.hasClients ? scroll.position.viewportDimension : 400.0;
    move(dir * (view / 2 / TaskRows.rowHeight).floor());
  }

  /// Page Up / Page Down (TASK-254): the list a page less one row, the selection as many rows, so
  /// the row that was last on screen is first.
  void _pageRows(int dir) => move(dir * pageList(scroll, dir, TaskRows.rowHeight));

  void _scrollTo(int? index) {
    if (index == null || !scroll.hasClients) return;
    final top = index * TaskRows.rowHeight, bottom = top + TaskRows.rowHeight;
    final view = scroll.position.viewportDimension, off = scroll.offset;
    if (top < off) scroll.jumpTo(top);
    if (bottom > off + view) scroll.jumpTo(bottom - view);
  }

  void cycleStatus() {
    final t = browser.selectedTask, s = browser.nextStatus();
    if (t != null && s != null) setStatus(t, s);
  }

  void cyclePriority() {
    final t = browser.selectedTask, p = browser.nextPriority();
    if (t != null && p != null) setPriority(t, p);
  }

  /// `o`: the selected record's file in Neovim.
  void _openSelectedInNeovim() {
    final loc = _location(browser.selected);
    if (loc != null) openInNeovim(loc.$1, loc.$2);
  }

  (String, int)? _location(Object? sel) => switch (sel) {
    final String id => ws.task(id) == null ? null : (ws.task(id)!.path, 1),
    ChangeKey(:final dir) => ('$dir/proposal.md', 1),
    final LegacyKey k => ('legacy/${k.file}', k.line + 1),
    _ => null,
  };

  KeyEventResult onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (filterFocus.hasFocus) return _filterKey(e.logicalKey);
    if (pane == TasksPane.detail && browser.selected == null) pane = TasksPane.list;
    if (pane == TasksPane.detail && !hw.isControlPressed && !hw.isAltPressed && !hw.isMetaPressed) {
      return _detailKey(e);
    }
    final action = switch (e.logicalKey) {
      LogicalKeyboardKey.keyK when hw.isControlPressed => openPalette,
      LogicalKeyboardKey.keyD when hw.isControlPressed => () => _page(1),
      LogicalKeyboardKey.keyU when hw.isControlPressed => () => _page(-1),
      _ when hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed => null,
      _ when pane == TasksPane.list && pageKey(e) != null => () => _pageRows(pageKey(e)!),
      LogicalKeyboardKey.enter when pane == TasksPane.nav => _right,
      LogicalKeyboardKey.enter when browser.selected == null => () => move(1),
      LogicalKeyboardKey.escape when browser.selected != null => close,
      _ when e.character == '/' => filterFocus.requestFocus, // the character: `?` shares the key
      LogicalKeyboardKey.period when browser.selected != null => toggleWide,
      // Tab goes round: rail, Facets, filter, list, rail.
      LogicalKeyboardKey.tab => (pane == TasksPane.nav) != hw.isShiftPressed
          ? filterFocus.requestFocus
          : (pane == TasksPane.list && !hw.isShiftPressed && browser.selected != null ? _enterDetail : _toRail),
      LogicalKeyboardKey.keyC when !hw.isShiftPressed => createTask,
      LogicalKeyboardKey.keyT => cycleStatus,
      LogicalKeyboardKey.keyP => cyclePriority,
      LogicalKeyboardKey.keyR when !hw.isShiftPressed => refresh,
      LogicalKeyboardKey.keyA when ws.project != null && hw.isShiftPressed => toggleProjectOnly,
      _ => null,
    };
    if (action != null) {
      action();
      return KeyEventResult.handled;
    }
    // The arrows, hjkl and wasd are one set of keys (see nav_keys.dart); a pending `g` owns the next key.
    final nav = _keys.pending ? null : navKey(e);
    if (nav != null) {
      _navigate(nav);
      return KeyEventResult.handled;
    }
    return _keys.press(commandChar(e)) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  /// In the filter: Esc, Enter or Tab go back to the list, arrow down also moves into it.
  KeyEventResult _filterKey(LogicalKeyboardKey k) {
    if (k == LogicalKeyboardKey.tab && HardwareKeyboard.instance.isShiftPressed) {
      _goPane(TasksPane.nav);
      return KeyEventResult.handled;
    }
    // Left moves the text cursor, except at the leftmost edge (or in an empty field): the rail.
    if (k == LogicalKeyboardKey.arrowLeft && !HardwareKeyboard.instance.isShiftPressed && cursorAtStart(filter)) {
      _goPane(TasksPane.nav);
      return KeyEventResult.handled;
    }
    const back = [LogicalKeyboardKey.escape, LogicalKeyboardKey.enter, LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.tab];
    if (!back.contains(k)) return KeyEventResult.ignored;
    _goPane(TasksPane.list);
    if (k == LogicalKeyboardKey.arrowDown) move(1);
    return KeyEventResult.handled;
  }

  void _tapRow(Object? key, int row) {
    final span = UiTiming.instance.span('tasks.select');
    focus.requestFocus();
    browser.toggle(key, row: row);
    span.markPainted(); // the click -> the frame with the detail
  }

  /// A click in a pane makes it the one the keys act on, as a key that goes there does (so the
  /// debug bar and the Up / Down keys agree with what was clicked). Only the Facets and the list:
  /// the detail has its own focus, and a click on one of its buttons does not hand it the keys.
  void _clicked(TasksPane p) {
    if (pane == p) return;
    setState(() => pane = p);
    focus.requestFocus();
  }

  // Layout ---------------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focus,
    onKeyEvent: onKey,
    child: ListenableBuilder(
      listenable: Listenable.merge([ws, browser, session.jobs]),
      builder: (context, _) {
        if (ws.loaded) return LayoutBuilder(builder: (context, box) => _layout(box.maxWidth));
        if (ws.error != null) return ErrorPane(ws.error!, onRetry: ws.load);
        return const Empty('Loading planning files…');
      },
    ),
  );

  Widget _layout(double width) {
    final rows = browser.rows();
    return Row(
      children: [
        SizedBox(width: 220, child: UiRegion('facets', child: _nav())),
        const VerticalDivider(width: 1),
        Expanded(
          // A selection rebuilds only the detail and the list's place beside it; the list itself
          // is the same instance (child), its rows' highlight listens on its own.
          child: ListenableBuilder(
            listenable: browser.selection,
            builder: (context, list) => _listAndDetail(list!, width - 221),
            child: UiRegion('task list', child: _list(rows)),
          ),
        ),
      ],
    );
  }

  /// The list, and the detail panel at its right; wide, the panel is twice as wide and covers the
  /// list instead of squeezing it.
  Widget _listAndDetail(Widget list, double area) {
    final detail = _detail();
    final normal = (area * .45).clamp(360.0, 600.0);
    final panel = wide ? (normal * 2).clamp(normal, area) : normal;
    return Stack(
      children: [
        Positioned.fill(right: detail == null ? 0 : normal, child: list),
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          child: DetailPanel(
            width: panel,
            active: pane == TasksPane.detail,
            child: detail == null
                ? null
                : FocusScope(
                    node: _detailScope,
                    child: SelectionArea(focusNode: _detailText, child: UiRegion('task detail', child: detail)),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _nav() => Listener(
    onPointerDown: (_) => _clicked(TasksPane.nav),
    child: WheelMode(
      onStep: browser.moveNav,
      step: session.wheelStep,
      builder: (context, steps) => _navPane(scrolls: !steps),
    ),
  );

  Widget _navPane({required bool scrolls}) => TasksNav(
    scrolls: scrolls,
    active: pane == TasksPane.nav,
    browser: browser,
    projectName: ws.projectName,
    scope: ScopeInfo(
      source: ws.tracking?.elsewhere == true ? ws.tracking!.name : null,
      project: ws.project,
      warning: ws.projectWarning,
      projectOnly: ws.projectOnly,
      onToggle: toggleProjectOnly,
    ),
    loading: ws.loading,
    jobs: session.jobs.value.values.where((j) => j.running).toList(),
    onCancelJob: _cancelJob,
    onRefresh: refresh,
  );

  Widget _list(List<ListRow> rows) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TaskListHeader(
        title: browser.title,
        count: rows.where((r) => !r.isHeader).length,
        filter: filter,
        filterFocus: filterFocus,
        onQuery: browser.setQuery,
        action: _viewAction(),
      ),
      listColumns(browser),
      Expanded(
        child: Listener(
          onPointerDown: (_) => _clicked(TasksPane.list),
          child: WheelMode(
            onStep: move,
            step: session.wheelStep,
            builder: (context, steps) => TaskRows(
              rows: rows,
              ws: ws,
              selected: browser.selection,
              current: browser.selectedRow,
              isCurrent: (row) => browser.currentRow() == row,
              scroll: scroll,
              scrolls: !steps,
              headerIcons:
                  browser.view == TView.changes || (browser.view == TView.tasks && browser.groupBy == 'status'),
              onTap: _tapRow,
              today: browser.today,
              empty: browser.emptyText,
            ),
          ),
        ),
      ),
    ],
  );

  /// The button at the end of the list header: depends on the view.
  Widget? _viewAction() => switch (browser.view) {
    TView.changes => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SmallButton('New change', icon: Icons.auto_awesome, onPressed: newChange),
        const SizedBox(width: 6),
        SortButtons(sorter: browser.changeSort),
      ],
    ),
    TView.inbox => SmallButton('Mark all seen', icon: Icons.done_all, onPressed: markSeen),
    TView.tasks => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GroupByMenu(value: browser.groupBy, options: TaskBrowser.groupings, onPick: browser.setGroupBy),
        const SizedBox(width: 6),
        SortButtons(sorter: browser.taskSort),
      ],
    ),
    _ => null,
  };

  /// The detail panel for the selection; null closes the panel.
  Widget? _detail() => switch (browser.selected) {
    null => null,
    final String id when ws.task(id) != null =>
      // Not keyed by the task: the next task's panel updates this one's elements in place instead
      // of mounting a new tree (most of a cursor move's time); its scroll goes back to the top.
      TaskDetail(task: ws.task(id)!, ws: ws, actions: this, scroll: _detailScroll),
    final ChangeKey k when _change(k) != null => ChangeDetail(change: _change(k)!, ws: ws, actions: this, onArchive: archive),
    final SpecKey k => _specDetail(k),
    final MilestoneKey k => MilestoneDetail(
      name: k.name,
      ws: ws,
      onClose: close,
      onChange: openChange,
      onTask: _openPlannedTask,
      widen: widen,
      onMove: setChangeMilestone,
      onMoveTask: setMilestone,
    ),
    final LegacyKey k when ws.legacyAt(k) != null => _legacyDetail(ws.legacyAt(k)!),
    _ => const Empty('Gone: the file moved or was deleted.'),
  };

  /// Over every project's, as a task is looked up: a commit's mark may name one the filter hides.
  Change? _change(ChangeKey k) => ws.allChanges.where((c) => c.dir == k.dir).firstOrNull;

  Widget _specDetail(SpecKey k) {
    final sp = ws.specs.where((x) => x.capability == k.capability).firstOrNull;
    final r = sp?.requirements.where((x) => x.name == k.requirement).firstOrNull;
    if (sp == null || r == null) return const Empty('Gone: the file moved or was deleted.');
    return SpecDetail(
      spec: sp,
      requirement: r,
      ws: ws,
      onClose: close,
      widen: widen,
      onChange: openChange,
      onOpen: hasEditor ? () => openInNeovim(sp.doc.path, r.start + 1) : null,
      editorWord: editorWord,
    );
  }

  Widget _legacyDetail(LegacyItem l) => LegacyDetail(
    item: l,
    onClose: close,
    widen: widen,
    onPromote: () => promote(l),
    onOpen: hasEditor ? () => openInNeovim('legacy/${l.file}', l.line + 1) : null,
    editorWord: editorWord,
    promotedAs: ws.promotedAs(l),
    onTask: openTask,
  );
}
