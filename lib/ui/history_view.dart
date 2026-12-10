import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../backend/models.dart';
import '../state/diff_prefs.dart';
import '../state/history.dart';
import 'diff_view.dart';
import 'error_view.dart' show logNote;
import 'history/columns_menu.dart';
import 'history/commit_detail.dart';
import 'history/graph_headings.dart';
import 'history/graph_list.dart';
import 'history/history_header.dart';
import 'history/history_split.dart';
import 'history/ref_filter.dart';
import 'history/lanes_view.dart';
import 'history/worktrees_view.dart';
import 'history/unmerged_map.dart';
import 'key_sequence.dart';
import 'nav_keys.dart';
import 'page_step.dart';
import 'reveal.dart';
import 'theme.dart';
import 'view_bar.dart';
import 'widgets.dart';

/// What a commit's right-click menu offers.
enum _CommitMenu { base, head }

/// The History mode: the graph of the local branches on the left (or grouped by stack), the
/// selected commit's detail and the diff of one of its files on the right, one side at a time when
/// the mode is too narrow ([HistorySplit]). Keys: j / k move, Right / Left go list → files → diff
/// and back (Right shows a hidden detail), `t` widens the range, `c` groups by stack, `f`
/// shows only this stack, `/` and `p` filter, `m` switches a merge's diff, `y` copies the hash, `u`
/// opens the unmerged map.
class HistoryView extends StatefulWidget {
  const HistoryView({super.key, required this.state, this.onRail, this.onPutInBase, this.onPutInHead});

  final HistoryState state;
  final VoidCallback? onRail;

  /// Put a commit of the graph in the Pull request view's base; null: no menu.
  final ValueChanged<String>? onPutInBase;

  /// Put a commit of the graph in the Pull request view's head; null: no menu.
  final ValueChanged<String>? onPutInHead;

  @override
  State<HistoryView> createState() => HistoryViewState();
}

class HistoryViewState extends State<HistoryView> {
  final focus = FocusNode(debugLabel: 'history');
  final queryFocus = FocusNode(debugLabel: 'history search');
  final pathFocus = FocusNode(debugLabel: 'history path');
  final _query = TextEditingController();
  final _path = TextEditingController();
  final _listScroll = ScrollController();
  final _diffScroll = ScrollController();
  static const _far = 1 << 20;
  late final _keys = KeySequence({
    'gg': () => _move(-_far),
    'G': () => _move(_far),
    'y': _copyHash,
    'r': st.refresh,
    't': st.stepRange,
    'c': st.toggleGrouped,
    'f': st.toggleStack,
    'b': _openRefs,
    'm': st.toggleCombined,
    '/': () => _focusField(queryFocus),
    'p': () => _focusField(pathFocus),
  });

  HistoryState get st => widget.state;
  DiffPrefs get _prefs => st.session.diffPrefs;

  @override
  void initState() {
    super.initState();
    st.selection.addListener(_reveal);
    st.file.addListener(_resetDiff);
    focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    st.selection.removeListener(_reveal);
    st.file.removeListener(_resetDiff);
    focus.dispose();
    queryFocus.dispose();
    pathFocus.dispose();
    _query.dispose();
    _path.dispose();
    _listScroll.dispose();
    _diffScroll.dispose();
    super.dispose();
  }

  /// The first time the mode gets the keys it loads the graph.
  void _onFocus() {
    if (focus.hasFocus) st.ensureLoaded();
  }

  /// Keep the selected commit in view, in the graph or in the grouped list.
  void _reveal() {
    final s = st.selection.value;
    if (s == null) return;
    final at = st.grouped ? st.groups.indexWhere((i) => i is CommitItem && i.row == s) : s;
    if (at >= 0) revealRange(_listScroll, at * graphRowHeight, graphRowHeight);
  }

  void _resetDiff() {
    if (_diffScroll.hasClients) _diffScroll.jumpTo(0);
  }

  /// The filter fields are on the graph's side: when the detail has the only room, the graph comes
  /// back first, and its fields can take the keys from the next frame on.
  void _focusField(FocusNode field) {
    if (!st.panes.single || !st.detailShown) return field.requestFocus();
    st.toggleDetail();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) field.requestFocus();
    });
  }

  void _openRefs() => showRefFilter(context, st).then((_) => mounted ? focus.requestFocus() : null);

  void _move(int delta) => st.move(delta);

  void _copyHash() {
    final sha = st.selectedRow?.commit.sha;
    if (sha != null) Clipboard.setData(ClipboardData(text: sha));
  }

  /// A diff line, for scrolling the diff by lines and by pages.
  static const _diffLine = 18.0;

  void _scrollDiff(int lines) {
    if (!_diffScroll.hasClients) return;
    final p = _diffScroll.position;
    _diffScroll.jumpTo((p.pixels + lines * _diffLine).clamp(p.minScrollExtent, p.maxScrollExtent));
  }

  /// Page Up / Page Down (TASK-254): the graph a page less one row with the selection, the diff a
  /// view less one line. The files of a commit have none (false: Flutter's own scroll takes it).
  bool _page(int dir) {
    switch (st.pane.value) {
      case HistoryPane.list:
        _move(dir * pageList(_listScroll, dir, graphRowHeight));
      case HistoryPane.diff:
        pagePane(_diffScroll, dir, _diffLine);
      case HistoryPane.files:
        return false;
    }
    return true;
  }

  void _tap(int row) {
    st.select(row);
    st.pane.value = HistoryPane.list;
    focus.requestFocus();
  }

  /// A commit's right-click menu: put it in the Pull request view's base or head. The row is
  /// selected first, as a click would; Esc or a click elsewhere just closes the menu.
  Future<void> _commitMenu(int row, Offset at) async {
    final (base, head) = (widget.onPutInBase, widget.onPutInHead);
    if (base == null || head == null) return;
    st.select(row);
    final commit = st.shown!.rows[row].commit;
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final choice = await showMenu<_CommitMenu>(
      context: context,
      position: RelativeRect.fromRect(at & Size.zero, Offset.zero & overlay.size),
      items: const [
        PopupMenuItem(value: _CommitMenu.base, height: 32, child: Text('Put in base')),
        PopupMenuItem(value: _CommitMenu.head, height: 32, child: Text('Put in head')),
      ],
    );
    if (!mounted) return;
    switch (choice) {
      case _CommitMenu.base:
        base(commit.sha);
        final note = 'Base set to ${commit.short}. Right-click a commit for head.';
        logNote(context, note);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(note),
              duration: const Duration(seconds: 3),
            ),
          );
      case _CommitMenu.head:
        head(commit.sha); // the mode switch gives the keyboard to Pull request
        return;
      case null:
        break;
    }
    focus.requestFocus();
  }

  void _tapFile(int i) {
    st.openFile(i);
    focus.requestFocus();
  }

  void _tapParent(String sha) {
    st.selectSha(sha);
    focus.requestFocus();
  }

  /// A file's right-click menu: the path filter, shown in its field.
  void _filterPath(String p) {
    _path.text = p;
    st.setPath(p);
  }

  void _clearStack() {
    if (st.stackRoot != null) st.toggleStack();
  }

  void _clearFilters() {
    _query.clear();
    _path.clear();
    st.clearFilters();
  }

  void _onLayout(DiffLayout l) => _prefs.setLayout(l == DiffLayout.conflict ? DiffLayout.unified : l);

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    // In a filter field: Esc and arrow down give the keys back to the list; letters type.
    if (!focus.hasPrimaryFocus) {
      const back = [LogicalKeyboardKey.escape, LogicalKeyboardKey.arrowDown];
      if (!back.contains(e.logicalKey)) return KeyEventResult.ignored;
      focus.requestFocus();
      return KeyEventResult.handled;
    }
    // The sub views have no list to move: Esc goes back to the graph, and each view's own key opens it
    // (or closes it when it is the one shown); the list's other keys are ignored.
    if (st.subView) {
      if (e.logicalKey == LogicalKeyboardKey.escape) {
        st.showGraph();
        return KeyEventResult.handled;
      }
      return _subViewKey(commandChar(e)) ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape && st.hasFilter) {
      _clearFilters();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.enter && st.pane.value == HistoryPane.files) {
      st.movePane(1);
      return KeyEventResult.handled;
    }
    final page = _keys.pending ? null : pageKey(e);
    if (page != null) return _page(page) ? KeyEventResult.handled : KeyEventResult.ignored;
    // before the motion keys: a capital L is Right, big, to them
    if (!_keys.pending && _subViewKey(commandChar(e))) return KeyEventResult.handled;
    final nav = _keys.pending ? null : navKey(e);
    if (nav == null) return _keys.press(commandChar(e)) ? KeyEventResult.handled : KeyEventResult.ignored;
    if (nav.vertical) {
      st.pane.value == HistoryPane.diff ? _scrollDiff(nav.delta * (nav.big ? 10 : 3)) : _move(nav.delta * (nav.big ? 10 : 1));
    } else if (nav.dir == NavDir.left && st.pane.value == HistoryPane.list) {
      widget.onRail?.call();
    } else {
      st.movePane(nav.delta);
    }
    return KeyEventResult.handled;
  }

  /// `v` steps Graph, Unmerged, Lanes, Worktrees and round; `u` the map, `L` the lanes, `T` the worktrees: opens it, closes it when it is shown, goes to it
  /// from another sub view. Whether [char] was one of them.
  bool _subViewKey(String? char) {
    switch (char) {
      case 'u':
        st.toggleOverview();
      case 'L':
        st.toggleLanes();
      case 'v':
        st.nextSub();
      case 'T':
        st.toggleWorktrees();
      default:
        return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focus,
    onKeyEvent: _onKey,
    child: Column(
      children: [
        ListenableBuilder(listenable: _barInputs, builder: (context, _) => _viewBar()),
        Expanded(
          child: ValueListenableBuilder<HistorySub>(
            valueListenable: st.overviewChanged,
            builder: (context, sub, _) =>
                sub != HistorySub.graph ? _overviewPane() : HistorySplit(state: st, graph: _graphPane(), detail: _detailPane()),
          ),
        ),
      ],
    ),
  );

  late final Listenable _barInputs = Listenable.merge([_prefs, st.overviewChanged]);

  /// The sub views first (the graph, the unmerged map; `u` switches), then the diff's layouts,
  /// dimmed on the map, which has no diff.
  Widget _viewBar() => ViewBar(
    layout: _prefs.layout,
    mergeOpen: false,
    onLayout: _onLayout,
    diffShown: !st.subView,
    views: [
      ViewButton(
        icon: Icons.commit,
        label: 'Graph',
        tip: 'The commits as a graph, with the detail and diff (Esc from the map or the lanes)',
        selected: !st.subView,
        onTap: _showGraph,
      ),
      ViewButton(
        icon: Icons.hub_outlined,
        label: 'Unmerged',
        tip: 'Unmerged branches off the current branch (u)',
        selected: st.overview,
        onTap: _showUnmerged,
      ),
      ViewButton(
        icon: Icons.view_column_outlined,
        label: 'Lanes',
        tip: 'One column per unmerged branch, stacks downwards, no crossing lines (L)',
        selected: st.lanes,
        onTap: _showLanes,
      ),
      ViewButton(
        icon: Icons.folder_copy_outlined,
        label: 'Worktrees',
        tip: 'The worktrees of this repository: branch and folder (T)',
        selected: st.worktreeTable,
        onTap: _showWorktrees,
      ),
    ],
  );

  /// A click on a view keeps the keys in the mode, so `u`, `L` and Esc work right after it.
  void _showGraph() {
    st.showGraph();
    focus.requestFocus();
  }

  void _showWorktrees() {
    if (!st.worktreeTable) st.toggleWorktrees();
    focus.requestFocus();
  }

  void _showUnmerged() {
    if (!st.overview) st.toggleOverview();
    focus.requestFocus();
  }

  void _showLanes() {
    if (!st.lanes) st.toggleLanes();
    focus.requestFocus();
  }

  Widget _graphPane() => ListenableBuilder(
    listenable: st,
    builder: (context, _) => Column(
      children: [
        ListenableBuilder(
          listenable: st.autoFetch, // the note comes and goes: only the header is built again
          builder: (context, _) => PaneHeader(title: HistoryHeaderBar(title: _title(), actions: _headerActions())),
        ),
        HistoryFilterBar(
          query: _query,
          path: _path,
          queryFocus: queryFocus,
          pathFocus: pathFocus,
          stackRoot: st.stackRoot,
          onQuery: st.setQuery,
          onPath: st.setPath,
          onClearStack: _clearStack,
          onDone: focus.requestFocus,
        ),
        Expanded(child: _graphBody()),
      ],
    ),
  );

  /// The map fills the pane, with its own header; the graph and the detail are not built.
  Widget _overviewPane() => ListenableBuilder(
    listenable: st,
    builder: (context, _) => Column(
      children: [
        PaneHeader(title: HistoryHeaderBar(title: _title(), actions: _headerActions())),
        Expanded(
          child: switch (st.sub) {
            HistorySub.lanes => LanesView(state: st),
            HistorySub.worktrees => WorktreesView(state: st),
            _ => UnmergedMapView(state: st),
          },
        ),
      ],
    ),
  );

  String _title() {
    if (st.lanes) {
      final base = st.lanesMap?.base;
      return base == null ? 'Lanes' : 'Lanes off $base';
    }
    if (st.worktreeTable) {
      final n = st.worktreeList.length;
      return n == 0 ? 'Worktrees' : 'Worktrees · $n';
    }
    if (st.overview) {
      final root = st.unmerged?.root;
      return root == null ? 'Unmerged branches' : 'Unmerged off $root';
    }
    final g = st.shown;
    if (g == null) return 'History';
    final n = g.rows.length;
    return 'History · $n${st.more && !st.hasFilter ? '+' : ''} commit${n == 1 ? '' : 's'}';
  }

  List<Widget> _headerActions() {
    if (st.subView) {
      return [
        if (st.unmergedLoading) const Padding(padding: EdgeInsets.all(4), child: Spinner()),
        IconAction(
          icon: Icons.refresh,
          tooltip: switch (st.sub) {
            HistorySub.lanes => 'Reload the lanes',
            HistorySub.worktrees => 'Reload the worktrees',
            _ => 'Reload the unmerged map',
          },
          onPressed: () => st.loadUnmerged(force: true),
        ),
      ];
    }
    return [
      if (st.autoFetch.note != null) FetchNote(fetch: st.autoFetch),
      Flexible(child: RangeSplitButton(range: st.range, onStep: st.stepRange, onPick: st.setRange)),
      const SizedBox(width: 6),
      ColumnsButton(columns: st.columns, onClose: focus.requestFocus),
      const SizedBox(width: 2),
      RefFilterButton(state: st, onOpen: _openRefs),
      const SizedBox(width: 2),
      ToggleAction(
        icon: Icons.account_tree_outlined,
        on: st.grouped,
        tooltip: st.grouped ? 'Show the timeline (c)' : 'Group by stack (c)',
        onPressed: st.toggleGrouped,
      ),
      const SizedBox(width: 2),
      DetailToggle(state: st),
      const SizedBox(width: 2),
      Semantics(
        container: true,
        child: st.loading || st.paging
            ? const Padding(padding: EdgeInsets.all(4), child: Spinner())
            : IconAction(icon: Icons.refresh, tooltip: 'Reload the history (r)', onPressed: st.refresh),
      ),
    ];
  }

  Widget _graphBody() {
    final g = st.shown;
    if (st.error != null) return Empty(st.error!);
    if (g == null) return st.loading ? const Center(child: Spinner()) : const Empty('Open the mode to load the history');
    if (g.rows.isEmpty) return Empty(st.hasFilter ? 'Nothing matches the filters (Esc clears them)' : 'No commits yet');
    return Column(
      children: [
        GraphHeadings(graph: g, columns: st.columns, grouped: st.grouped, onMenuClose: focus.requestFocus),
        Expanded(child: _list(g)),
      ],
    );
  }

  Widget _list(HistoryGraph g) {
    final menu = widget.onPutInBase != null && widget.onPutInHead != null ? _commitMenu : null;
    if (st.grouped) {
      return GroupedList(
        graph: g,
        items: st.groups,
        selected: st.selection,
        columns: st.columns,
        onTap: _tap,
        onFold: st.toggleFold,
        scroll: _listScroll,
        onContextMenu: menu,
      );
    }
    return GraphList(
      graph: g,
      selected: st.selection,
      columns: st.columns,
      onTap: _tap,
      scroll: _listScroll,
      onEnd: st.loadMore,
      onContextMenu: menu,
    );
  }

  Widget _detailPane() => ListenableBuilder(
    listenable: Listenable.merge([st.selection, st.detail, st.detailError, st.file, st.pane, st.combined, _prefs]),
    builder: (context, _) => _detail(),
  );

  Widget _detail() {
    final g = st.shown, row = st.selectedRow;
    if (g == null || row == null) return const Empty('Pick a commit');
    final info = st.detail.value;
    final err = st.detailError.value;
    return Column(
      children: [
        SizedBox(
          height: 300,
          child: err != null
              ? Empty(err)
              : CommitDetail(
                  graph: g,
                  row: row,
                  info: info,
                  file: st.file.value,
                  filesActive: st.pane.value == HistoryPane.files,
                  onParent: _tapParent,
                  onFile: _tapFile,
                  combined: st.combined.value,
                  onCombined: st.toggleCombined,
                  onPathFilter: _filterPath,
                ),
        ),
        const Divider(height: 1, color: C.border),
        Expanded(child: _diff(info)),
      ],
    );
  }

  Widget _diff(CommitInfo? info) {
    if (info == null || info.files.isEmpty) {
      return Empty(info != null && info.combined ? 'A clean merge: it changed nothing of its own' : 'No files changed');
    }
    final f = info.files[(st.file.value ?? 0).clamp(0, info.files.length - 1)];
    return DiffView(
      file: f,
      sideBySide: _prefs.layout == DiffLayout.sideBySide,
      wrap: _prefs.wrap,
      hunkHeaders: _prefs.hunkHeaders,
      scroll: _diffScroll,
    );
  }
}
