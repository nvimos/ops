import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ops_asciidoc/ops_asciidoc.dart' show asciidocBuiltIn;
import 'package:ops_html/ops_html.dart' show htmlBuiltIn;
import 'package:ops_markdown/ops_markdown.dart' show markdownBuiltIn;

import '../state/action_queue.dart';
import '../state/add_ignore.dart';
import '../local/file_manager.dart';
import '../state/ignore_pane.dart';
import '../state/prefs.dart';
import '../state/preview.dart';
import '../state/preview_links.dart';
import '../timing/ui_timing.dart';
import 'add_ignore/filter.dart';
import 'add_ignore/header.dart';
import 'add_ignore/list.dart';
import 'add_ignore/row.dart';
import 'add_ignore/side_switch.dart';
import 'add_ignore/untrack_question.dart';
import 'confirm_dialog.dart';
import 'error_view.dart';
import 'ignore_dialog.dart';
import 'ignore_pane.dart';
import 'key_sequence.dart';
import 'link_dialog.dart';
import 'nav_history.dart';
import 'nav_keys.dart';
import 'page_step.dart';
import 'preview_pane.dart';
import 'reveal.dart';
import 'side_pane.dart';
import 'widgets.dart';
import 'wheel_mode.dart';
import 'pointer_tooltip.dart';

export 'add_ignore/row.dart' show SectionHeader, AddIgnoreRowTile, addIgnoreRowHeight, addIgnoreHeaderHeight;

/// The Add and Ignore mode: every changed or untracked path as one whole-file row, in sections
/// (conflicts, staged, changed, untracked), with a filter, a selection and the row actions add,
/// untrack, ignore and delete. Whole files only; hunks and the diff stay in Changes.
///
/// Page: owns keys and event handlers; [AddIgnoreState] does the work.
class AddIgnoreView extends StatefulWidget {
  const AddIgnoreView({super.key, required this.state, this.onRail});

  final AddIgnoreState state;

  /// Gives the keyboard to the mode rail (Left, Tab round the cycle).
  final VoidCallback? onRail;

  @override
  State<AddIgnoreView> createState() => AddIgnoreViewState();
}

class AddIgnoreViewState extends State<AddIgnoreView> {
  final focus = FocusNode(debugLabel: 'add and ignore');
  final _filterFocus = FocusNode(debugLabel: 'add and ignore filter');
  final _ignoreTabFocus = FocusNode(debugLabel: 'add and ignore ignore tab');
  final _previewTabFocus = FocusNode(debugLabel: 'add and ignore preview tab');
  final _ignoreFilesFocus = FocusNode(debugLabel: 'ignore files');
  final _ignoreLinesFocus = FocusNode(debugLabel: 'ignore lines');
  final _previewFocus = FocusNode(debugLabel: 'add and ignore preview');
  final _filter = TextEditingController();
  final _scroll = ScrollController();
  final _previewScroll = ScrollController();
  static const _far = 1 << 20;

  late final _keys = KeySequence({
    '{': () => st.move(-3),
    '}': () => st.move(3),
    'gg': () => st.move(-_far),
    'G': () => st.move(_far),
    'gi': focusFilter,
    't': _add,
    'u': _untrack,
    'e': st.toggleCursor, // mark the row, like "use" in a game; t, u, i, x then act on the marked rows
    'i': _ignoreDialog,
    'I': _hide,
    'p': () => _toggleSide(SideView.ignore),
    'v': () => _toggleSide(SideView.preview),
    'x': _delete,
    'r': () => st.store.refresh(),
    'T': st.toggleTracked,
  });

  AddIgnoreState get st => widget.state;

  IgnorePaneState? _ignorePane; // made when the pane first shows the rules
  PreviewState? _preview; // made when the pane first shows the preview

  /// The right-hand pane, as in Purrage: one view at a time, open on the remembered view until `p` or
  /// `v` hides it or shows the other.
  SideView _sideView = SideView.ignore;
  bool _sideOpen = true;

  /// The user chose open or closed with `p`, `v` or the switch: a later resize does not undo it.
  bool _sideChosen = false;

  /// Only [SidePane] listens: dragging the edge rebuilds neither the list nor the pane.
  final _sideWidth = ValueNotifier<double>(sidePaneDefaultWidth);
  Span? _resize;
  String _previewKey = '';

  /// Below this window width the side pane starts hidden; `p` or the switch still opens it.
  static const narrowWidth = 600.0;

  @override
  void initState() {
    super.initState();
    st.selection.addListener(_onState); // data changes come through it too
    st.session.shownMode.addListener(_syncSide); // hidden with its mode: the ignore panes read nothing
    // The view and the width the user left behind, as in Purrage.
    final prefs = st.session.prefs;
    _sideView = prefs.text(Settings.sideViewKey) == 'preview' ? SideView.preview : SideView.ignore;
    _sideWidth.value = (prefs.number(Settings.sidePaneWidthKey) ?? sidePaneDefaultWidth.roundToDouble()).toDouble();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_sideChosen) {
      final wide = MediaQuery.sizeOf(context).width >= narrowWidth;
      if (_sideOpen != wide) {
        _sideOpen = wide;
        _syncSide();
      }
    }
    _loadPreview();
  }

  @override
  void dispose() {
    st.selection.removeListener(_onState);
    st.session.shownMode.removeListener(_syncSide);
    _previewQuiet?.cancel();
    _previewThrottle?.cancel();
    _preview?.dispose();
    _ignorePane?.dispose();
    _keys.dispose();
    focus.dispose();
    _filterFocus.dispose();
    _ignoreTabFocus.dispose();
    _previewTabFocus.dispose();
    _ignoreFilesFocus.dispose();
    _ignoreLinesFocus.dispose();
    _previewFocus.dispose();
    _filter.dispose();
    _scroll.dispose();
    _previewScroll.dispose();
    _sideWidth.dispose();
    super.dispose();
  }

  void _toRail() => widget.onRail?.call();

  /// Tab from the rail: the filter; Shift+Tab: the last stop of the cycle (the pane's lines, the
  /// preview, or the list while the pane is hidden).
  void enterFromRail({required bool forward}) {
    final stops = _stops.where((n) => n.context != null);
    if (stops.isEmpty) return focus.requestFocus();
    (forward ? stops.first : stops.last).requestFocus();
  }

  void focusFilter() => _filterFocus.requestFocus();

  /// Every Tab stop of the mode, in visual order: the filter, the list, the side pane's two switch
  /// buttons, then what the pane shows (the ignore files and lines, or the preview).
  List<FocusNode> get _stops => [
    _filterFocus,
    focus,
    if (_sideOpen) ...[_ignoreTabFocus, _previewTabFocus],
    if (_sideOpen && _sideView == SideView.ignore) ...[_ignoreFilesFocus, _ignoreLinesFocus],
    if (_sideOpen && _sideView == SideView.preview) _previewFocus,
  ];

  /// Tab / Shift+Tab round the stops; past either end the rail takes the cycle. A stop whose pane
  /// shows nothing (the ignore panes without a repository) has no node in the tree: skip it.
  void _cycle(int delta) {
    final stops = _stops;
    final primary = FocusManager.instance.primaryFocus;
    final at = _stopIndex(primary, stops);
    if (at < 0) return focus.requestFocus();
    var next = at + delta;
    while (next >= 0 && next < stops.length && stops[next].context == null) {
      next += delta;
    }
    if (next < 0 || next >= stops.length) return _toRail();
    stops[next].requestFocus();
  }

  /// The stop [node] is on, or the nearest one above it (a text field's own node, a button in the
  /// preview): the list node is an ancestor of everything in the view, so the walk starts there.
  int _stopIndex(FocusNode? node, List<FocusNode> stops) {
    if (node == null) return -1;
    for (final n in [node, ...node.ancestors]) {
      final at = stops.indexOf(n);
      if (at >= 0) return at;
    }
    return -1;
  }

  /// Right / `l` and Tab from the list: the pane on the right, whichever view it shows.
  void _toSide() {
    if (!_sideOpen) return;
    if (_sideView == SideView.preview) {
      _previewFocus.requestFocus();
    } else {
      _toIgnoreFiles();
    }
  }

  bool get _sideHasFocus =>
      _ignoreTabFocus.hasFocus ||
      _previewTabFocus.hasFocus ||
      _ignoreFilesFocus.hasFocus ||
      _ignoreLinesFocus.hasFocus ||
      _previewFocus.hasFocus;

  /// The list keeps the cursor row in view: its top follows from its index (fixed heights).
  void _reveal() {
    if (st.visible.isEmpty) return;
    final top = st.headersAbove(st.cursor) * addIgnoreHeaderHeight + st.cursor * addIgnoreRowHeight;
    revealRange(_scroll, top, addIgnoreRowHeight);
  }

  /// Page Up / Page Down: the list scrolls a page less one row and the cursor moves as many rows,
  /// so the row that was last on screen is first (TASK-254).
  void _page(int dir) => st.move(dir * pageList(_scroll, dir, addIgnoreRowHeight));

  // Event handlers -------------------------------------------------------------------------------

  void _report(ActionResult r) {
    if (!mounted) return;
    if (r.error == 'already tracked') return _briefNote(r.error!);
    showActionError(context, r.error == 'nothing to add' ? null : r.error);
  }

  /// A short note that stays out of the Log: it is a hint, not a result.
  void _briefNote(String text) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
  }

  Future<void> _add() async => _report(await st.trackSelected());

  Future<void> _untrack() async => _report(await st.untrackSelected());

  Future<void> _addOrUntrack() async => _report(await st.addOrUntrackSelected());

  /// i: ask what to ignore (the file, its kind, its folder) and where to write the rule.
  Future<void> _ignoreDialog() => showIgnoreDialog(context, st);

  /// `p` or `v`: show the pane on that view, or hide it when it already shows that view (Purrage's
  /// rule: one pane, the view remembered). [SidePane] shows the same switch above the pane.
  void _toggleSide(SideView view) {
    if (_sideOpen && _sideView == view) {
      _hideSide();
    } else {
      _showSide(view);
    }
  }

  /// The switch above the pane: open it on [view], keeping the view for next time.
  void _showSide(SideView view) {
    final wasSide = _sideHasFocus;
    setState(() {
      _sideChosen = true;
      _sideOpen = true;
      if (_sideView != view) {
        _sideView = view;
        if (view == SideView.preview) _previewKey = ''; // a fresh preview when it comes back
      }
      // Remember the view the user last asked for, even when it already was the one shown.
      st.session.prefs.setText(Settings.sideViewKey, view.name);
    });
    _syncSide();
    _loadPreview();
    // The other view's nodes are attached on the next frame: follow the switch when the pane had
    // the keyboard, rather than leaving it on a node that just went away.
    if (wasSide) WidgetsBinding.instance.addPostFrameCallback((_) => _toSide());
  }

  void _hideSide() {
    final wasSide = _sideHasFocus;
    setState(() {
      _sideChosen = true;
      _sideOpen = false;
    });
    _syncSide();
    if (wasSide) focus.requestFocus();
  }

  /// Tell the ignore panes whether they are on screen: hidden, they read nothing and mark themselves
  /// stale until shown again.
  void _syncSide() {
    final mode = st.session.shownMode.value;
    final modeShown = mode == null || mode == 'addIgnore';
    _ignorePane?.setVisible(modeShown && _sideOpen && _sideView == SideView.ignore);
  }

  /// The pane's edge moved: draw it wider or narrower now; [done] saves the width.
  /// Each step is timed from the pointer event to the frame on screen (`addIgnore.resizeSide`).
  void _sizeSide(double width) {
    if (_resize == null) {
      final span = _resize = UiTiming.instance.span('addIgnore.resizeSide');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _resize = null;
        span.markPainted();
      });
    }
    _sideWidth.value = width;
  }

  void _saveSideWidth() => st.session.prefs.setNumber(Settings.sidePaneWidthKey, _sideWidth.value.round());

  void _resetSideWidth() {
    _sideWidth.value = sidePaneDefaultWidth;
    _saveSideWidth();
  }

  void _onState() {
    _reveal();
    _askPreview();
  }

  /// Steps closer together than this are a moving cursor (a key held, the wheel).
  static const previewRest = Duration(milliseconds: 120);

  /// While the cursor moves, a file that is not stored loads at most this often, so the preview
  /// keeps up instead of waiting for the key to be let go.
  static const previewHeld = Duration(milliseconds: 40);

  /// Files read ahead the way the cursor moves, and behind it. Generous on purpose: the user would
  /// rather spend memory than wait (2026-12-04); the store keeps it bounded (`PreviewState.cached`).
  static const previewAhead = 12, previewBehind = 4;

  Timer? _previewQuiet, _previewThrottle;
  bool _previewWanted = false;
  int _previewCursor = 0;

  /// The preview follows the cursor without holding it up (TASK-251):
  /// - a file read before (or read ahead) and unchanged on disk draws in the same step
  /// - otherwise the shown content stays, dimmed, until the new file comes: the first step after a
  ///   rest loads after its frame is drawn; while the cursor moves, at most every [previewHeld]
  /// - the neighbours are read ahead, so a held key mostly steps onto stored files
  void _askPreview() {
    if (!_sideOpen || _sideView != SideView.preview) return;
    final moving = _previewQuiet?.isActive ?? false;
    _previewQuiet?.cancel();
    _previewQuiet = Timer(previewRest, _previewRested);
    final paths = [for (final r in st.actionRows) r.path];
    final key = paths.join('|');
    _prefetchPreview(paths.length == 1);
    if (key == _previewState.paths.join('|') && _previewKey == key) {
      _previewState.keep(); // back on the file shown: drop a load for another
      _previewWanted = false;
      return;
    }
    if (key == _previewKey) return; // its load is under way
    if (_previewState.showStored(paths)) {
      _previewKey = key;
      _previewWanted = false;
      UiTiming.instance.span('addIgnore.preview.hit').markPainted();
      return;
    }
    _previewState.pending.value = true;
    if (moving) {
      _previewWanted = true;
      _previewThrottle ??= Timer(previewHeld, () {
        _previewThrottle = null;
        _previewRested();
      });
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadPreview();
    });
  }

  void _previewRested() {
    if (!_previewWanted || !mounted) return;
    _previewWanted = false;
    _loadPreview();
  }

  /// Read the rows around the cursor into the preview's store, the way it moves first.
  void _prefetchPreview(bool single) {
    final rows = st.visible;
    final at = st.cursor;
    final back = at < _previewCursor;
    _previewCursor = at;
    if (!single || rows.isEmpty) return;
    final ahead = back ? -1 : 1;
    final order = [
      for (var i = 1; i <= previewAhead; i++) at + ahead * i,
      for (var i = 1; i <= previewBehind; i++) at - ahead * i,
    ];
    unawaited(_previewState.prefetch([for (final i in order) if (i >= 0 && i < rows.length) rows[i].path]));
  }

  /// The preview follows the highlighted rows; it reads only when they change.
  void _loadPreview() {
    if (!_sideOpen || _sideView != SideView.preview) return;
    final paths = [for (final r in st.actionRows) r.path];
    final key = paths.join('|');
    if (key == _previewKey) return;
    _previewKey = key;
    unawaited(UiTiming.instance.time('addIgnore.preview', () => _previewState.load(paths)));
  }

  /// The preview's state, made when the pane first shows; PDF pages and rendered or raw as set, and
  /// the document kinds this build renders.
  PreviewState get _previewState => _preview ??= PreviewState(
    root: () => st.session.repo?.root ?? '.',
    stamp: statStamp,
    renderable: {
      if (markdownBuiltIn) DocKind.markdown,
      if (htmlBuiltIn) DocKind.html,
      if (asciidocBuiltIn) DocKind.asciidoc,
    },
  )
    ..renderPdf = st.session.prefs.flag('previewPdf', fallback: false)
    ..rendered = st.session.prefs.flag(_renderedPref, fallback: true);

  static const _renderedPref = 'previewRendered';

  /// The Preview button's rendered / raw toggle; remembered for the next file and the next start.
  void _pickDocumentView(bool rendered) {
    _previewState.rendered = rendered;
    st.session.prefs.setFlag(_renderedPref, rendered);
  }

  /// A link in a rendered document: a local file shows in the preview (the mouse's back and forward
  /// buttons walk the trail; a file followed this way has its Open button there), a web or mail
  /// address goes to the system, any other link is shown as text.
  void _followLink(String href, String from) {
    final link = resolveLink(href, from: from, root: st.session.repo?.root ?? '.');
    switch (link) {
      case null:
        return;
      case WebLink(:final url):
        _openUrl(url);
      case TextLink():
        showRefusedLink(context, link);
      case FileLink(:final path):
        _visit(path, followed: true);
      case DocumentLink(:final path):
        _visit(path);
    }
  }

  void _visit(String path, {bool followed = false}) {
    final before = _previewState.paths;
    final wasFollowed = _previewState.followed;
    NavScope.maybeOf(context)?.push(
      NavPlace('Back to ${before.join(', ')}', () => _previewState.load(before, followed: wasFollowed)),
      to: NavPlace('Forward to $path', () => _previewState.load([path], followed: followed)),
    );
    _previewState.load([path], followed: followed);
  }

  Future<void> _openUrl(String url) async {
    try {
      await FileManager().openUrl(url);
    } on FileManagerException catch (e) {
      if (mounted) showActionError(context, '$e');
    }
  }

  Future<void> _launch(String file, {bool program = false}) async {
    try {
      await FileManager().launch(file, program: program);
    } on FileManagerException catch (e) {
      if (mounted) showActionError(context, '$e');
    }
  }

  /// The row's eye and `I`: ignore every highlighted row, and untrack the tracked ones too, so the
  /// file leaves the list (the rule goes into the project `.gitignore`; the file itself stays on
  /// disk).
  Future<void> _hide() async => _report(await ignoreAndUntrack(context, st));

  /// Delete (the key or the menu): to the trash or for good, after asking only when Settings says so.
  Future<void> _delete() async {
    final target = st.deleteTarget(), rows = target.rows;
    if (rows.isEmpty) return;
    final permanent = !st.session.deleteToTrash;
    if (st.session.confirmDelete) {
      final what = rows.length == 1 ? rows.single.path : '${rows.length} files';
      final ok = await confirm(
        context,
        title: permanent ? 'Delete for good?' : 'Move to the trash?',
        text: permanent
            ? '$what is removed at once; there is no way back.'
            : '$what goes to the trash; a tracked file shows as deleted in Changes.',
        okLabel: permanent ? 'Delete for good' : 'Move to trash',
        okTip: permanent ? 'Remove from the disk, no way back' : 'Send to the trash',
        danger: true,
      );
      if (!ok || !mounted) return;
    }
    _report(await st.deleteSelected(target));
  }

  void _tap(int index) {
    final hw = HardwareKeyboard.instance;
    focus.requestFocus();
    st.click(index, ctrl: hw.isControlPressed || hw.isMetaPressed, shift: hw.isShiftPressed);
  }

  /// A right-click or the row's own buttons act on the row, or on the highlighted rows when it
  /// is one of them.
  void _target(int index) {
    final row = st.visible[index];
    if (!st.isSelected(row)) st.click(index);
    focus.requestFocus();
  }

  void _clearFilter() {
    _filter.clear();
    st.setFilter('');
  }

  // Keys ---------------------------------------------------------------------------------------

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (_filterFocus.hasFocus) return _filterKey(e.logicalKey);
    if (_ignoreTabFocus.hasFocus || _previewTabFocus.hasFocus) return _switchKey(e);
    if (_ignoreFilesFocus.hasFocus) return _paneKey(e, atLines: false);
    if (_ignoreLinesFocus.hasFocus) return _paneKey(e, atLines: true);
    if (_previewFocus.hasFocus) return _previewPaneKey(e);
    final hw = HardwareKeyboard.instance;
    final page = hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed ? null : pageKey(e);
    if (page != null) {
      _page(page);
      return KeyEventResult.handled;
    }
    final action = _action(e, hw);
    if (action != null) {
      action();
      return KeyEventResult.handled;
    }
    // Ctrl + arrow jumps between the panes: the list, the shown side pane.
    if (hw.isControlPressed) {
      if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
        _toSide();
        return KeyEventResult.handled;
      }
      if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
        _toRail();
        return KeyEventResult.handled;
      }
    }
    // Shift + arrow extends the highlight; the other direction keys move (see nav_keys.dart).
    final nav = _keys.pending || hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed ? null : navKey(e);
    if (nav != null) {
      _navigate(e, nav, hw.isShiftPressed);
      return KeyEventResult.handled;
    }
    return _keys.press(e) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  /// The keys of the side pane's switch buttons: Tab walks on, Enter and Space press the button
  /// itself, Esc goes back to the list. `p` and `v` keep working here.
  KeyEventResult _switchKey(KeyEvent e) {
    final hw = HardwareKeyboard.instance;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.tab) {
      _cycle(hw.isShiftPressed ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      focus.requestFocus();
      return KeyEventResult.handled;
    }
    final ch = commandChar(e)?.toLowerCase();
    if (ch == 'p' || ch == 'v') {
      _toggleSide(ch == 'p' ? SideView.ignore : SideView.preview);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// The preview has the keyboard: Tab walks the stops, Esc / Left / `h` goes back to the list, and
  /// Up / Down / `j` / `k` and the page keys scroll the preview.
  KeyEventResult _previewPaneKey(KeyEvent e) {
    final hw = HardwareKeyboard.instance;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.tab) {
      _cycle(hw.isShiftPressed ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.arrowLeft) {
      focus.requestFocus();
      return KeyEventResult.handled;
    }
    final ch = commandChar(e)?.toLowerCase();
    if (ch == 'p' || ch == 'v') {
      _toggleSide(ch == 'p' ? SideView.ignore : SideView.preview);
      return KeyEventResult.handled;
    }
    final page = hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed ? null : pageKey(e);
    if (page != null) {
      pagePane(_previewScroll, page, PreviewPane.lineHeight);
      return KeyEventResult.handled;
    }
    final nav = hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed ? null : navKey(e);
    if (nav == null) return KeyEventResult.ignored;
    if (nav.dir == NavDir.left) {
      focus.requestFocus();
      return KeyEventResult.handled;
    }
    if (nav.vertical && _previewScroll.hasClients) {
      final p = _previewScroll.position;
      final step = nav.delta * (nav.big ? 200.0 : 48.0);
      _previewScroll.jumpTo((p.pixels + step).clamp(p.minScrollExtent, p.maxScrollExtent));
    }
    return KeyEventResult.handled;
  }

  /// The keys of the ignore file list ([atLines] false) and of the lines (true). They are two stops
  /// in the Tab cycle; Right / `l` and Left / `h` move between the main list, the files and the lines.
  KeyEventResult _paneKey(KeyEvent e, {required bool atLines}) {
    final hw = HardwareKeyboard.instance;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.tab) {
      _cycle(hw.isShiftPressed ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      focus.requestFocus();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      final pane = _ignorePane;
      if (pane == null) return KeyEventResult.handled;
      _runPaneEdit(atLines ? pane.openLine() : pane.openSelected());
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.delete && atLines) {
      final pane = _ignorePane;
      if (pane != null && pane.lineCursor > 0) _runPaneEdit(pane.deleteLine(pane.lineCursor));
      return KeyEventResult.handled;
    }
    final ch = commandChar(e)?.toLowerCase();
    if (ch == 'p' || ch == 'v') {
      _toggleSide(ch == 'p' ? SideView.ignore : SideView.preview);
      return KeyEventResult.handled;
    }
    if (hw.isControlPressed && (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight)) {
      if (k == LogicalKeyboardKey.arrowRight) {
        atLines ? null : _toIgnoreLines();
      } else {
        atLines ? _toIgnoreFiles() : focus.requestFocus();
      }
      return KeyEventResult.handled;
    }
    final nav = navKey(e);
    if (nav == null) return KeyEventResult.ignored;
    if (nav.vertical) {
      final pane = _ignorePane;
      if (pane != null) {
        final step = nav.delta * (nav.big ? 10 : 1);
        atLines ? pane.moveLine(step) : pane.moveFile(step);
      }
      return KeyEventResult.handled;
    }
    if (nav.dir == NavDir.left) {
      atLines ? _toIgnoreFiles() : focus.requestFocus();
    } else if (!atLines) {
      _toIgnoreLines();
    }
    return KeyEventResult.handled;
  }

  void _toIgnoreFiles() {
    if (_sideOpen && _sideView == SideView.ignore) _ignoreFilesFocus.requestFocus();
  }

  void _toIgnoreLines() {
    if (_sideOpen && _sideView == SideView.ignore) _ignoreLinesFocus.requestFocus();
  }

  /// A line edit from the keyboard or the pane's own buttons: the same notice and Undo as its menu.
  Future<void> _runPaneEdit(Future<IgnoreEdit> edit) async {
    final result = await edit;
    if (!mounted) return;
    if (!result.ok) return showActionError(context, result.refusal);
    final undo = result.undo;
    if (undo == null) return;
    showAutoStatus(context, result.message!, onUndo: () async {
      final undone = await undo();
      if (mounted && !undone.ok) showActionError(context, undone.refusal);
    });
  }

  VoidCallback? _action(KeyEvent e, HardwareKeyboard hw) => switch (e.logicalKey) {
    LogicalKeyboardKey.keyA when hw.isControlPressed => st.selectAll,
    LogicalKeyboardKey.keyD when hw.isControlPressed => () => st.move(10),
    LogicalKeyboardKey.keyU when hw.isControlPressed => () => st.move(-10),
    _ when hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed => null,
    LogicalKeyboardKey.space when hw.isShiftPressed => _hide,
    LogicalKeyboardKey.space => _addOrUntrack,
    LogicalKeyboardKey.delete => _delete,
    _ when commandChar(e) == '/' => _filterFocus.requestFocus, // the character: `?` shares the key
    LogicalKeyboardKey.tab => () => _cycle(hw.isShiftPressed ? -1 : 1),
    LogicalKeyboardKey.escape when _filter.text.isNotEmpty => _clearFilter,
    LogicalKeyboardKey.escape => st.collapseSelection,
    _ => null,
  };

  void _navigate(KeyEvent e, NavKey nav, bool shift) {
    if (nav.dir == NavDir.left) return _toRail();
    if (nav.dir == NavDir.right) return _toSide();
    final arrow = e.logicalKey == LogicalKeyboardKey.arrowUp || e.logicalKey == LogicalKeyboardKey.arrowDown;
    if (shift && arrow) return st.extend(nav.delta);
    st.move(nav.delta * (nav.big ? 10 : 1));
  }

  /// In the filter: Esc or arrow down goes back to the list; Tab walks the cycle.
  KeyEventResult _filterKey(LogicalKeyboardKey k) {
    if (k == LogicalKeyboardKey.tab) {
      _cycle(HardwareKeyboard.instance.isShiftPressed ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft && !HardwareKeyboard.instance.isShiftPressed && cursorAtStart(_filter)) {
      _toRail();
      return KeyEventResult.handled;
    }
    const back = [LogicalKeyboardKey.escape, LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.enter];
    if (!back.contains(k)) return KeyEventResult.ignored;
    focus.requestFocus();
    return KeyEventResult.handled;
  }

  // Layout -------------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focus,
    onKeyEvent: _onKey,
    child: Row(
      children: [
        Expanded(child: RepaintBoundary(child: _listColumn())),
        if (_sideOpen)
          SidePane(
            width: _sideWidth,
            onWidth: _sizeSide,
            onDone: _saveSideWidth,
            onReset: _resetSideWidth,
            child: _sidePane(),
          ),
      ],
    ),
  );

  /// The one pane on the right: the ignore panes or the preview of the highlighted files, with a
  /// visible switch above them.
  Widget _sidePane() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AddIgnoreSideSwitch(
        view: _sideView,
        preview: _sideView == SideView.preview ? _previewState : null,
        ignoreFocus: _ignoreTabFocus,
        previewFocus: _previewTabFocus,
        onPick: _showSide,
        onRender: _pickDocumentView,
        onHide: _hideSide,
      ),
      Expanded(
        child: _sideView == SideView.ignore
            ? IgnorePane(
                state: _ignorePane ??= IgnorePaneState(st),
                filesFocus: _ignoreFilesFocus,
                linesFocus: _ignoreLinesFocus,
                wheelStep: st.session.wheelStep,
              )
            : Focus(
                focusNode: _previewFocus,
                child: StalePreview(
                  pending: _previewState.pending,
                  child: PreviewPane(
                    state: _previewState,
                    onLaunch: _launch,
                    onLink: _followLink,
                    scrollController: _previewScroll,
                  ),
                ),
              ),
      ),
    ],
  );

  Widget _listColumn() => ListenableBuilder(
    listenable: Listenable.merge([st, focus]),
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AddIgnoreHeader(
          count: st.rows.length,
          selection: st.selection,
          selected: () => st.selectionCount,
          lit: focus.hasFocus,
          view: _sideOpen ? _sideView : null,
          allFiles: st.showTracked,
          onAllFiles: st.toggleTracked,
          onReload: st.store.refresh,
          onIgnoreView: () => _toggleSide(SideView.ignore),
          onPreviewView: () => _toggleSide(SideView.preview),
        ),
        AddIgnoreFilter(controller: _filter, focus: _filterFocus, onChanged: st.setFilter),
        Expanded(child: _body()),
      ],
    ),
  );

  Widget _body() {
    if (st.store.error != null) return ErrorPane(st.store.error!, onRetry: st.store.refresh);
    if (st.store.status == null) return const Empty('Loading…');
    if (st.rows.isEmpty) return const Empty('Nothing to add or ignore: the working tree is clean.');
    if (st.visible.isEmpty) return Empty('No path matches "${st.filter}".');
    return WheelMode(
      onStep: st.move,
      step: st.session.wheelStep,
      builder: (context, steps) => AddIgnoreList(
        rows: st.visible,
        items: st.items,
        sectionCount: st.sectionCount,
        selection: st.selection,
        cursor: () => st.cursor,
        controller: _scroll,
        scrolls: !steps,
        isSelected: st.isSelected,
        onTap: _tap,
        onAdd: (i) => _rowAction(i, _add),
        onUntrack: (i) => _rowAction(i, _untrack),
        onIgnore: (i) => _rowAction(i, _hide),
        onMenu: _menu,
      ),
    );
  }

  void _rowAction(int index, VoidCallback action) {
    _target(index);
    action();
  }

  /// Open the row in the editor Settings names (a folder opens as a folder).
  Future<void> _open(int index) async {
    if (index >= st.visible.length) return;
    final err = await st.openInEditor(st.visible[index].path);
    if (mounted) showActionError(context, err);
  }

  /// A right click on a row: act on it (or on the highlight when it is in it), then offer what can be
  /// done to it, as Purrage's Changes list did.
  Future<void> _menu(int index, Offset at) async {
    _target(index);
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final choice = await showMenu<RowMenu>(
      context: context,
      position: RelativeRect.fromRect(at & Size.zero, Offset.zero & overlay.size),
      items: rowMenuItems(permanent: !st.session.deleteToTrash),
    );
    if (!mounted) return;
    switch (choice) {
      case RowMenu.open:
        _open(index);
      case RowMenu.ignore:
        _ignoreDialog();
      case RowMenu.delete:
        _delete();
      case null:
        break;
    }
  }
}

/// What a row's right-click menu offers.
enum RowMenu { open, ignore, delete }

/// The right-click menu, as in Purrage: "Open" shows the file in the editor Settings names, "Ignore…"
/// opens the dialog that chooses a rule and its file, "Delete" sends the highlighted rows to the trash
/// (or removes them for good, as Settings says).
List<PopupMenuEntry<RowMenu>> rowMenuItems({required bool permanent}) => [
  const PopupMenuItem(
    value: RowMenu.open,
    height: 32,
    child: Tooltip(positionDelegate: pointerTooltipPosition, message: 'Open the row in the editor', child: Text('Open')),
  ),
  const PopupMenuItem(
    value: RowMenu.ignore,
    height: 32,
    child: Tooltip(positionDelegate: pointerTooltipPosition, message: 'Choose what to ignore and where the rule goes', child: Text('Ignore…')),
  ),
  PopupMenuItem(
    value: RowMenu.delete,
    height: 32,
    child: Tooltip(positionDelegate: pointerTooltipPosition, 
      message: permanent
          ? 'Delete the highlighted rows for good: there is no way back'
          : 'Delete the highlighted rows: to the Recycle Bin on Windows, the Trash on macOS, '
                'removed for good on Linux',
      child: const Text('Delete'),
    ),
  ),
];
