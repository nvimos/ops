import 'dart:async';
import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../timing/ui_timing.dart';
import 'search_field_scope.dart';
import 'theme.dart';
import 'widgets.dart';

/// The keys the app has, by where they work (PLAN.md "Keys" is the full draft).
const keyTable = [
  (
    'Everywhere',
    [
      ('Alt+[]', 'previous or next mode (also the mouse wheel on the rail); the keys go back where they were in it'),
      ('Alt+1…9', 'mode by its place on the rail'),
      ('<  >', 'on the rail: collapse or expand it'),
      ('Ctrl+B', 'expand or collapse the sidebar'),
      ('Ctrl+Shift+C', 'the commit message as a dialog: Accept commits what is staged, Hide keeps the text, Cancel clears it'),
      ('Shift+P', 'the Pull request mode, head picker focused with its list of branches open'),
      ('?', 'this list (the Help mode), also from an empty search field; again: back to where you were'),
      ('b', 'show or hide the debug bar'),
      ('Tab', 'next element'),
      ('Shift+Tab', 'previous element'),
      ('Ctrl+{up}{down}{left}{right}', 'jump to the pane in that direction'),
    ],
  ),
  (
    'Any list',
    [
      ('jk, sw, {up}{down}', 'navigate'),
      ('Shift+{up}{down}, JK', 'scroll fast'),
      ('gg  G', 'first or last item'),
      ('{ }', 'three items up or down in a list'),
      ('Ctrl+DU', 'half a page down or up'),
      ('Page{up}{down}', 'a page less one item up or down: the last row seen stays on screen (lists, diffs, the preview, Help, Settings)'),
      ('Enter', 'open or pick the item'),
      ('o', 'open it in Neovim; in a local folder, in the editor Settings names'),
      ('hl, ad, {left}{right}', 'navigate'),
      ('WASD', 'as the arrows (Tasks and Directories: only w and s, no panes)'),
    ],
  ),
  (
    'Pull request',
    [
      ('i  gi', 'go to the base input'),
      ('2gi', 'go to the head input'),
      ('{left}{right}', "in an input's list, on a remote's header: close or open the remote"),
      ('F5', "in an input's list: fetch the remote under the cursor (all on a local branch)"),
      ('gs', 'swap base and head'),
      ('[f  ]f', 'previous or next file'),
      ('[c  ]c', 'previous or next hunk'),
      ('zc  zo', "fold or unfold the file's folder"),
      ('zR  zM', 'expand or collapse all folders (PR, Changes)'),
      ('v', 'unified or side-by-side (PR, Changes)'),
      ('Z', 'next view: unified, side-by-side, merge (PR, Changes; the view bar has a button for each)'),
      ('zw', 'toggle text wrapping'),
      ('zh', 'toggle hunk headers'),
      ('Enter', 'on a commit: show only that commit'),
      ('Esc', 'back from one commit to all commits'),
    ],
  ),
  (
    'Changes',
    [
      ('C', 'go to the branch switcher and open its list (any mode)'),
      ('gi', 'go to the branch input, without opening its list'),
      ('{left}{right}', "in the branch list, on a remote's header: close or open the remote"),
      ('F5', 'in the branch list: fetch the remote under the cursor (all on a local branch)'),
      ('Enter', "on a remote branch in the branch list: detach, track it or ask, as Settings says (Git tab); while detached Tasks' branch marks and stack features stay quiet"),
      ('[c  ]c', 'previous or next hunk'),
      ('Space', 'stage in CHANGES, unstage in STAGED: the hunk, or the file'),
      ('t  u', 'stage (track) or unstage the hunk, or the file'),
      ('X', 'discard (asks first)'),
      ('cc', 'write the commit message'),
      ('Ctrl+Enter', 'commit (in the message)'),
      ('Esc', 'back from the message to the files'),
    ],
  ),
  (
    'Tasks',
    [
      ('/', 'filter'),
      ('Esc', 'close the detail panel'),
      ('.', 'widen or narrow the detail panel'),
      ('c  t  p', 'new task, cycle status, cycle priority'),
      ('r', 'read every planning file again (also the button by the project name)'),
      ('Ctrl+K', 'command palette'),
      ('Shift+A', 'filter only this or all projects'),
    ],
  ),
  (
    'Repos',
    [
      ('Enter', 'make it the Active Directory'),
      ('/', 'filter'),
      ('n', 'New Neovim per directory (Neovim only)'),
      ('Esc', 'clear the filter; then the start screen, and back (the Start or Repos chip too)'),
    ],
  ),
  (
    'Start screen',
    [
      ('jk, sw, {up}{down}', 'next or previous recent entry; past the last: the folder field'),
      ('Enter', 'open the recent entry'),
      ('Delete', 'forget the recent entry'),
      ('Tab  Shift+Tab', 'every field and button, then the mode rail'),
      ('/', 'in Repos: the filter, which narrows the recent entries'),
      ('Esc', 'in Repos: back to the list'),
    ],
  ),
  (
    'History',
    [
      ('jk, sw, {up}{down}', 'next or previous commit (file, in the files; scroll, in the diff)'),
      ('hl, ad, {left}{right}', 'graph, files, diff (right shows a hidden detail)'),
      ('Enter', 'in the files: show the diff'),
      ('gg  G', 'first, last commit'),
      ('t', 'the next wider time range'),
      ('c', 'timeline or grouped by stack'),
      ('f', 'only this stack; again: everything'),
      ('b', 'choose the branches to draw (local and remote)'),
      ('/  p', 'search messages, authors, hashes; filter by path'),
      ('Esc', 'clear the filters'),
      ('m', 'a merge: what it did itself, or all it brought in'),
      ('y  r', 'copy the hash; reload'),
    ],
  ),
  (
    'Add and Ignore',
    [
      ('Space', 'add the highlighted; staged ones are untracked'),
      ('t  u', 'add or untrack the highlighted'),
      ('i  I, Shift+Space', 'ignore: dialog, or at once (a tracked row is untracked too)'),
      ('x  p  v  r', 'delete; the side pane: ignore panes or preview; reload'),
      ('T', 'all files: every tracked file too, to browse and preview'),
      ('e  Ctrl+A', 'mark (highlight) the row, every row'),
    ],
  ),
  (
    'Ignore panes',
    [
      ('Tab', 'the pane switch, then the .gitignore list and the lines'),
      ('jk, sw, {up}{down}', 'pick a file, or move the line cursor'),
      ('hl, ad, {left}{right}', 'between the file list and the lines'),
      ('Ctrl+{left}{right}', 'jump between the panes'),
      ('Enter', 'open the file, or the line, in the editor'),
      ('Delete', 'delete the line (the notice has Undo)'),
      ('Shift+wheel', 'scroll the lines'),
      ('Right click', 'a line: Delete, Dirname, Flip, Open'),
    ],
  ),
  (
    'Ignore dialog',
    [
      ('1 2 3  f x d', 'scope: this file, this extension, this folder'),
      ('j  k', 'where the rule goes'),
      ('Enter  Esc', 'write the rule, close without writing'),
    ],
  ),
  (
    'Settings',
    [
      ('hl, ad, {left}{right}', 'on the tab row: the previous or next tab'),
      ('jk, ws, {up}{down}', 'scroll the page 3 lines, with Shift 10; the page keys a view less one line'),
      ('/', 'search every setting; only the matches show, from all tabs'),
      ('Esc', 'in the search field: clear it, the tab comes back; Down goes into the results'),
    ],
  ),
  (
    'Mouse',
    [
      ('Shift+wheel', 'Facets, task list, file lists, Repos: the wheel step in items'),
      ('Middle click', 'Facets, task list, file lists, Repos: wheel steps items or scrolls'),
      ('Click', 'pick or select; checkbox ticks; Active Directory again: Tasks'),
      ('Right click,Ctrl+click', 'checkbox: next mark'),
      ('Ctrl+click', 'task: open its file in nvim-qt'),
      ('Back', 'the previous place: a task link, a mode switch, a markdown link'),
      ('Forward', 'redo the jump Back undid (a markdown link)'),
      ('Click a markdown or HTML link', 'preview: a file shows there; web and mail links open; others show as text'),
      ('Drag a rail icon', 'reorder the modes; the order is remembered'),
      ('Right click a rail icon', 'hide that mode; Settings shows it again'),
    ],
  ),
  (
    'Security',
    [
      ('Remote', 'SSH port forwarding to a loopback Neovim; see SECURITY.md'),
      ('Badge', 'a non-loopback address shows remote, unencrypted and is not saved in Recent'),
      ('Token', 'a token on nvimos.attach does not protect nvim_exec_lua; only bind and transport do'),
      ('Serve', ':NvimosServe refuses a non-loopback bind unless called with !'),
    ],
  ),
];

/// Splits the key groups, in order, into at most [columns] columns so the tallest is lowest.
List<List<int>> splitColumns(List<int> heights, int columns) {
  final all = [for (var i = 0; i < heights.length; i++) i];
  if (columns <= 1 || heights.length <= 1) return heights.isEmpty ? [] : [all];
  var best = <List<int>>[];
  var bestHeight = double.infinity;
  for (var first = 1; first <= heights.length; first++) {
    final head = [for (var i = 0; i < first; i++) i];
    final rest = splitColumns(heights.sublist(first), columns - 1);
    final columnsHere = [
      head,
      for (final c in rest) [for (final i in c) i + first],
    ];
    final tallest = columnsHere.map((c) => c.fold(0, (a, i) => a + heights[i])).reduce(max);
    if (tallest < bestHeight) (best, bestHeight) = (columnsHere, tallest.toDouble());
  }
  return best;
}

/// The Help mode: every key the app has, by where it works, in one or two columns.
/// `/` starts a search: the field takes the keyboard, and the text that matches what is typed is
/// highlighted; `/` again clears the field and the highlights.
class HelpView extends StatefulWidget {
  const HelpView({super.key, this.onLeave});

  /// Gives the keyboard back to the app (Esc or Enter in the search field).
  final VoidCallback? onLeave;

  @override
  State<HelpView> createState() => HelpViewState();
}

class HelpViewState extends State<HelpView> {
  static const _columnWidth = 360.0;

  /// The least a column may be, at rest and while the window edge moves; below this the table is
  /// kept and its right edge is clipped.
  static const _minColumnWidth = 250.0;

  /// The padding of the table around its columns (20 left, 20 right).
  static const _padding = 40.0;

  static const _maxColumns = 2;

  /// The distance added between two columns, on top of the gap each column has at its right.
  static const _columnGap = 40.0;

  /// The widest a column gets; a wider pane centres the table.
  static const _maxColumnWidth = 600.0;
  static const _maxTableWidth = _maxColumns * _maxColumnWidth + _columnGap;

  /// From this pane width on the table has its full width and a wider pane only moves it.
  static const _fullWidth = _maxTableWidth + _padding;

  final _search = TextEditingController();
  final _focus = FocusNode(debugLabel: 'help search');

  /// The selection area's node, out of traversal: it covers the whole table, so the arrows would
  /// stop on it between two keys.
  final _selectionFocus = FocusNode(debugLabel: 'help selection', skipTraversal: true);

  /// The heights of the key groups: the split depends on them, not on the width.
  late final _heights = [for (final g in keyTable) g.$2.length + 2];

  /// The table cached for a column count and query. A width change inside the same structure only
  /// needs a new layout; one across columns rebuilds it.
  int? _columnCount;
  String _columnQuery = '';
  Widget? _columnArea;

  /// The width the cached table was laid out for, and the window width it last settled at.
  double _layoutWidth = 0, _settledWidth = 0, _latestWidth = 0;

  /// A window drag: the table is frozen, scaled to the new width, and reflowed once the width has
  /// been still for [quiet]. There is no reliable end event for a window resize.
  bool _resizing = false;
  Timer? _resizeTimer;
  static const quiet = Duration(milliseconds: 150);

  /// The frame time of a width change that reflowed at once. A one-off jump (the rail toggled, a
  /// side pane opened) reflows directly; only a second change within [quiet] starts the freeze.
  /// The frame timestamp, not a Stopwatch: widget tests advance the frame clock with `pump`.
  Duration? _recentChangeAt;

  /// A width change is being timed, from the new layout to the frame on screen (`help.resize`).
  Span? _resize;

  /// One focus node per key cell, by group and key: a cell keeps its node when a resize lays the
  /// columns out again.
  final _keyNodes = <String, FocusNode>{};

  FocusNode _keyNode(String group, String key) => _keyNodes.putIfAbsent('$group/$key', () => FocusNode(debugLabel: 'help key $key'));

  @override
  void initState() {
    super.initState();
    _focus.onKeyEvent = _onSearchKey;
  }

  @override
  void dispose() {
    _resizeTimer?.cancel();
    _focus.onKeyEvent = null;
    _search.dispose();
    _focus.dispose();
    _selectionFocus.dispose();
    for (final node in _keyNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  /// Down in the search field goes into the grid, on its first key, whatever the field holds.
  KeyEventResult _onSearchKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (e.logicalKey != LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
    _keyNode(keyTable.first.$1, keyTable.first.$2.first.$1).requestFocus();
    return KeyEventResult.handled;
  }

  /// The arrows move the focus from one key to the neighbour in that direction, by where the cells
  /// lie on screen now, so a resize changes the neighbours. Letters keep typing in the search.
  KeyEventResult _onGridKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final dir = _arrow(e);
    final from = FocusManager.instance.primaryFocus;
    if (dir == null || from == null) return KeyEventResult.ignored;
    moveInGrid(dir);
    return KeyEventResult.handled;
  }

  static TraversalDirection? _arrow(KeyEvent e) => switch (e.logicalKey) {
    LogicalKeyboardKey.arrowUp => TraversalDirection.up,
    LogicalKeyboardKey.arrowDown => TraversalDirection.down,
    LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
    LogicalKeyboardKey.arrowRight => TraversalDirection.right,
    _ => null,
  };

  /// The key cells on screen now (a search hides some).
  Iterable<FocusNode> get _cells => _keyNodes.values.where((n) => n.context?.mounted == true && n.canRequestFocus);

  /// An arrow in Help (TASK-247): the neighbouring key in that direction, scrolled into view. Up and
  /// Down stay in the column; Left and Right go to the next column, on the key nearest in height. At
  /// an edge nothing moves. Without a key focused (the mode just shown) any arrow takes the first key
  /// in view. Flutter's directional focus jumped to a key far out of view (F5 at the bottom from the
  /// mode, or out of the grid altogether from the left column's last keys).
  void moveInGrid(TraversalDirection dir) {
    final from = FocusManager.instance.primaryFocus;
    final next = from != null && _keyNodes.containsValue(from) ? _neighbour(from, dir) : _firstInView();
    if (next == null) return;
    final up = from != null && next.rect.center.dy < from.rect.center.dy;
    next.requestFocus();
    Scrollable.ensureVisible(
      next.context!,
      alignmentPolicy: up ? ScrollPositionAlignmentPolicy.keepVisibleAtStart : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
  }

  FocusNode? _firstInView() {
    final cells = _cells.toList();
    if (cells.isEmpty) return null;
    final view = _scrollRect();
    final shown = [for (final n in cells) if (view == null || n.rect.top >= view.top - .5) n];
    final pool = shown.isEmpty ? cells : shown;
    return pool.reduce((a, b) {
      final (ra, rb) = (a.rect, b.rect);
      return (ra.top - rb.top).abs() < .5 ? (ra.left <= rb.left ? a : b) : (ra.top < rb.top ? a : b);
    });
  }

  Rect? _scrollRect() {
    final ctx = _cells.firstOrNull?.context;
    final box = ctx == null ? null : Scrollable.maybeOf(ctx)?.context.findRenderObject();
    return box is RenderBox && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
  }

  FocusNode? _neighbour(FocusNode from, TraversalDirection dir) {
    final at = from.rect;
    final others = [for (final n in _cells) if (n != from) n];
    FocusNode? nearest(Iterable<FocusNode> pool, double Function(Rect r) distance) {
      FocusNode? best;
      var bestD = double.infinity;
      for (final n in pool) {
        final d = distance(n.rect);
        if (d < bestD) (best, bestD) = (n, d);
      }
      return best;
    }

    switch (dir) {
      case TraversalDirection.up || TraversalDirection.down:
        final down = dir == TraversalDirection.down;
        final column = others.where((n) {
          final r = n.rect;
          final beyond = down ? r.center.dy > at.center.dy + .5 : r.center.dy < at.center.dy - .5;
          return beyond && r.left < at.right && r.right > at.left;
        });
        return nearest(column, (r) => (r.center.dy - at.center.dy).abs());
      case TraversalDirection.left || TraversalDirection.right:
        final right = dir == TraversalDirection.right;
        final side = others.where((n) => right ? n.rect.left >= at.right : n.rect.right <= at.left).toList();
        final edge = nearest(side, (r) => (r.left - at.left).abs());
        if (edge == null) return null;
        final column = side.where((n) => (n.rect.left - edge.rect.left).abs() < .5);
        return nearest(column, (r) => (r.center.dy - at.center.dy).abs());
    }
  }

  /// An arrow while the Help mode itself has the keys: into the grid, on the first key in view.
  bool arrow(KeyEvent e) {
    final dir = _arrow(e);
    if (dir == null) return false;
    moveInGrid(dir);
    return true;
  }

  /// `/`: empty the field and the highlights, and type in the field.
  /// `gi`: the search field, its text kept.
  void focusSearch() => _focus.requestFocus();

  void startSearch() {
    _search.clear();
    setState(() {});
    _focus.requestFocus();
  }

  /// A key typed anywhere in Help: it starts (or goes on with) the search, and the field takes the
  /// keyboard.
  void type(String ch) {
    _search.text += ch;
    _search.selection = TextSelection.collapsed(offset: _search.text.length);
    setState(() {});
    _focus.requestFocus();
  }

  void _leave({required bool clear}) {
    if (clear) _search.clear();
    setState(() {});
    widget.onLeave?.call();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PaneHeader(title: const Text('Keys'), trailing: [Flexible(child: _field())]),
      Expanded(child: LayoutBuilder(builder: (context, box) => _columns(box.maxWidth))),
    ],
  );

  Widget _field() => SizedBox(
    width: 240,
    child: CallbackShortcuts(
      bindings: {
        const CharacterActivator('/'): startSearch,
        const SingleActivator(LogicalKeyboardKey.escape): () => _leave(clear: true),
      },
      child: SearchFieldScope(
        controller: _search,
        child: ClearOnAltX(
          controller: _search,
          onCleared: (_) => setState(() {}),
          child: TextField(
            controller: _search,
            focusNode: _focus,
            style: T.body,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search, size: 15, color: C.muted),
              prefixIconConstraints: const BoxConstraints(minWidth: 30),
              suffixIcon: ClearButton(controller: _search, onCleared: (_) => setState(() {})),
              suffixIconConstraints: ClearButton.constraints,
              hintText: 'Search (/)',
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _leave(clear: false),
          ),
        ),
      ),
    ),
  );

  static int _countFor(double width) => (width ~/ _columnWidth).clamp(1, _maxColumns);

  static double _floorWidth(int count) => count * _minColumnWidth + _padding;

  /// Build the table for [count] columns at [width] (already at or above the 250 px floor).
  void _build(int count, double width, {required bool compact}) {
    _columnCount = count;
    _columnQuery = _search.text;
    _layoutWidth = width;
    _columnArea = SelectionArea(
      focusNode: _selectionFocus,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(_padding / 2, 4, _padding / 2, 20),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxTableWidth),
            child: _grid(count, compact: compact),
          ),
        ),
      ),
    );
  }

  Widget _grid(int count, {required bool compact}) => Focus(
    canRequestFocus: false,
    onKeyEvent: _onGridKey,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: _columnGap,
      children: [
        for (final c in splitColumns(_heights, count))
          Expanded(
            child: _KeyColumn(groups: c, query: _columnQuery, compact: compact, nodeFor: _keyNode),
          ),
      ],
    ),
  );

  /// Lay the table out for the current width: the normal, wrapping rows, at the column count the
  /// width allows and never narrower than the 250 px floor.
  void _settle(double width) {
    _resizeTimer?.cancel();
    _resizeTimer = null;
    final count = _countFor(width);
    _build(count, max(width, _floorWidth(count)), compact: false);
    _resizing = false;
    _settledWidth = width;
  }

  void _reflow() {
    if (mounted) setState(() => _settle(_latestWidth));
  }

  Widget _columns(double width) {
    _latestWidth = width;
    if (_columnArea == null || _columnQuery != _search.text) {
      _settle(width);
    } else if (!_resizing && width >= _fullWidth && _layoutWidth >= _fullWidth) {
      // The table keeps its width and only moves: layout alone, nothing to rebuild or scale.
      _layoutWidth = _settledWidth = width;
    } else if (!_resizing && width != _settledWidth) {
      _timeResize();
      final now = SchedulerBinding.instance.currentFrameTimeStamp;
      final recent = _recentChangeAt;
      if (recent != null && now - recent < quiet) {
        // A second change within [quiet]: a drag. Rebuild the frozen table once with one-line
        // descriptions, then every further frame only scales it.
        _recentChangeAt = null;
        _resizing = true;
        _build(_columnCount!, _layoutWidth, compact: true);
      } else {
        // A single change reflows at once, as at rest.
        _settle(width);
        _recentChangeAt = now;
      }
    }
    if (_resizing) {
      _resizeTimer?.cancel();
      _resizeTimer = Timer(quiet, _reflow);
    }
    return _shown(width);
  }

  /// Time this width change (a direct reflow or the start of a drag) to the frame on screen.
  void _timeResize() {
    if (_resize != null) return;
    final span = _resize = UiTiming.instance.span('help.resize');
    WidgetsBinding.instance.addPostFrameCallback((_) => _resize = null);
    span.markPainted();
  }

  /// The table, scaled uniformly to [width] while the drag goes on; when nothing is being dragged
  /// it is the layout itself, clipped at the right when the floor makes it wider than the window.
  Widget _shown(double width) {
    final area = _columnArea!;
    final layout = _layoutWidth;
    if (!_resizing && layout == width) return area;
    final target = max(width, _floorWidth(_columnCount ?? 1));
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: layout,
        maxWidth: layout,
        child: _resizing
            ? Transform.scale(scale: target / layout, alignment: Alignment.topLeft, child: area)
            : area,
      ),
    );
  }
}

class _KeyColumn extends StatelessWidget {
  const _KeyColumn({required this.groups, required this.query, required this.nodeFor, this.compact = false});

  final List<int> groups;
  final String query;
  final FocusNode Function(String group, String key) nodeFor;

  /// One line per description (a window drag): fixed row heights, no wrapping to re-layout.
  final bool compact;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final i in groups)
          _KeyGroup(title: keyTable[i].$1, keys: keyTable[i].$2, query: query, compact: compact, nodeFor: nodeFor),
      ],
    ),
  );
}

class _KeyGroup extends StatelessWidget {
  const _KeyGroup({
    required this.title,
    required this.keys,
    required this.query,
    required this.nodeFor,
    this.compact = false,
  });

  final String title, query;
  final List<(String, String)> keys;
  final FocusNode Function(String group, String key) nodeFor;

  /// One line per description (a window drag).
  final bool compact;

  /// The key column is as wide as the group's widest key: descriptions sit right after their keys,
  /// and still line up inside the group.
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 4),
        child: Text.rich(TextSpan(children: highlight(title.toUpperCase(), query)), style: T.section),
      ),
      Table(
        columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
        defaultVerticalAlignment: TableCellVerticalAlignment.top,
        children: [for (final (key, what) in keys) _row(key, what, query, compact)],
      ),
    ],
  );

  TableRow _row(String keys, String what, String query, bool compact) => TableRow(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(0, 2, 12, 2),
        child: _KeyCell(node: nodeFor(title, keys), child: KeyLabel(keys, query: query)),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text.rich(
          TextSpan(children: highlight(what, query)),
          style: T.small,
          maxLines: compact ? 1 : null,
          overflow: compact ? TextOverflow.ellipsis : TextOverflow.clip,
        ),
      ),
    ],
  );
}

/// A key cell in the grid: focusable, shaded while it has the focus. It does nothing on Enter or a click.
class _KeyCell extends StatelessWidget {
  const _KeyCell({required this.node, required this.child});

  final FocusNode node;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: node,
    child: ListenableBuilder(
      listenable: node,
      builder: (context, _) => DecoratedBox(
        decoration: BoxDecoration(color: node.hasFocus ? C.surface2 : null, borderRadius: BorderRadius.circular(3)),
        child: child,
      ),
    ),
  );
}

/// A key label. Every key, the named ones (Enter, Space, Alt, Esc, ...) and the arrows included, is
/// drawn in the accent colour, so they stand out from the letter keys, which stay
/// plain text. `{up}` `{down}` `{left}` `{right}` in the label are the arrows. Keys that go
/// together are written next to each other ("jk", "hl"), without a slash between them.
class KeyLabel extends StatelessWidget {
  const KeyLabel(this.label, {super.key, this.query = ''});

  final String label;

  /// Text to highlight (the Help search).
  final String query;

  static const arrows = {
    'up': Icons.keyboard_arrow_up,
    'down': Icons.keyboard_arrow_down,
    'left': Icons.keyboard_arrow_left,
    'right': Icons.keyboard_arrow_right,
  };

  /// The keys drawn in the accent colour.
  static const named = ['Alt', 'Ctrl', 'Shift', 'Enter', 'Esc', 'Space', 'Tab', 'click'];

  static final _token = RegExp(r'\{(up|down|left|right)\}|' + named.join('|'));

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      style: T.code.copyWith(color: C.accent),
      children: spans(label, query: query),
    ),
  );

  /// The label cut at its special keys: plain text, accent-coloured names and arrow icons.
  static List<InlineSpan> spans(String label, {String query = ''}) {
    final out = <InlineSpan>[];
    var from = 0;
    for (final m in _token.allMatches(label)) {
      if (m.start > from) out.addAll(_plain(label.substring(from, m.start), query));
      final arrow = m[1];
      out.add(
        arrow == null
            ? TextSpan(
                children: highlight(m[0]!, query),
                style: const TextStyle(color: C.accent),
              )
            : WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Icon(arrows[arrow], size: 14, color: C.accent),
              ),
      );
      from = m.end;
    }
    if (from < label.length) out.addAll(_plain(label.substring(from), query));
    return out;
  }

  /// Plain text; the `+` that joins keys (Ctrl+B) and the `,` between alternatives are drawn in the
  /// border colour, nearly the background's, so they don't compete with the keys.
  static List<InlineSpan> _plain(String text, String query) => [
    for (final part in text.split(RegExp(r'(?=[+,])|(?<=[+,])')))
      if (part == '+' || part == ',')
        TextSpan(
          text: part,
          style: const TextStyle(color: C.border),
        )
      else
        ...highlight(part, query),
  ];
}

/// [text] with every case-insensitive occurrence of [query] marked (a coloured background); the
/// text as it is when [query] is empty.
List<InlineSpan> highlight(String text, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return [TextSpan(text: text)];
  final lower = text.toLowerCase();
  final out = <InlineSpan>[];
  var from = 0;
  for (var at = lower.indexOf(q); at >= 0; at = lower.indexOf(q, from)) {
    if (at > from) out.add(TextSpan(text: text.substring(from, at)));
    out.add(
      TextSpan(
        text: text.substring(at, at + q.length),
        style: const TextStyle(backgroundColor: C.found),
      ),
    );
    from = at + q.length;
  }
  if (from < text.length) out.add(TextSpan(text: text.substring(from)));
  return out;
}
