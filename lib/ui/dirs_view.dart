import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../state/prefs.dart' show BackendKind;
import '../state/repos.dart';
import 'connect.dart';
import 'error_view.dart';
import 'key_sequence.dart';
import 'nav_keys.dart';
import 'page_step.dart';
import 'path_cells.dart';
import 'reveal.dart' show builtRowExtent, revealIndex;
import 'search_field_scope.dart';
import 'text_width.dart';
import 'theme.dart';
import 'wheel_mode.dart';
import 'widgets.dart';
import 'pointer_tooltip.dart';

/// The Repos mode: the repositories the crawl finds, ordered by the hints (the open one, the start
/// dirs of a connected Neovim, the recent folders; stale ones greyed, with Remove), a filter, and the
/// Active Directory. Picking opens a repository locally, or with Neovim moves it there (`:cd`) or
/// starts a new Neovim when "New Neovim per directory" is on.
///
/// Page: owns keys and event handlers; [ReposState] does the work.
class DirsView extends StatefulWidget {
  const DirsView({super.key, required this.state, this.onRail, this.onOpen});

  final ReposState state;

  /// Gives the keyboard to the mode rail (Left, Tab round the cycle).
  final VoidCallback? onRail;

  /// A click on the Active Directory again: on to the Tasks mode.
  final VoidCallback? onOpen;

  @override
  State<DirsView> createState() => DirsViewState();
}

class DirsViewState extends State<DirsView> {
  final focus = FocusNode(debugLabel: 'dirs');
  final _filterFocus = FocusNode(debugLabel: 'dirs filter');
  final _filter = TextEditingController();
  final _start = GlobalKey<ConnectScreenState>();

  /// The start screen's Recent cursor, kept here: the screen is built only while shown, and Esc
  /// away and back should find the cursor where it was (TASK-241).
  int _startCursor = 0;
  Timer? _auto;
  static const _far = 1 << 20;
  late final _keys = KeySequence({
    '{': () => _move(-3),
    '}': () => _move(3),
    'gg': () => _move(-_far),
    'G': () => _move(_far),
    'gi': focusFilter, // go input: the filter field, as in the other modes
    'n': () => st.session.kind == BackendKind.nvim ? st.toggleNewNeovim() : null,
    'r': st.load,
  });

  ReposState get st => widget.state;

  final _scroll = ScrollController();

  /// On the cursor's row, so a move can bring it into view.
  final _cursorRow = GlobalKey(debugLabel: 'repos cursor row');

  /// Every cursor move (keys, the wheel mode's steps): the cursor and its row kept in view.
  void _move(int delta) {
    st.move(delta);
    revealIndex(_scroll, _cursorRow, st.cursor);
  }

  /// Page Up / Page Down (TASK-254): the list a page less one row, the cursor as many rows.
  void _page(int dir) => _move(dir * pageList(_scroll, dir, builtRowExtent(_scroll) ?? 32));

  void _toRail() => widget.onRail?.call();

  /// Tab from the rail: the filter; Shift+Tab from the rail: the list. On the start screen: its
  /// first or last stop.
  void enterFromRail({required bool forward}) {
    if (st.startShown) return _start.currentState?.enter(forward: forward);
    forward ? focusFilter() : focus.requestFocus();
  }

  /// The shell calls this on a switch to Directories: the filter takes the keyboard, so typing
  /// filters at once; Esc, Tab or arrow down go to the list. While the start screen shows, it
  /// takes the keyboard. Clears a pending key sequence so a half-typed `g` cannot steal the next key.
  void focusFilter() {
    _keys.clear();
    if (st.startShown) {
      _start.currentState?.takeFocus();
      return;
    }
    _filterFocus.requestFocus();
  }

  /// Esc on the list: the start screen takes its place, once it is built.
  void _showStart() {
    _auto?.cancel();
    Tooltip.dismissAllToolTips();
    st.showStart(true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _start.currentState?.takeFocus());
  }

  /// Esc on the start screen: back to the list, with the cursor where it was.
  void _showList() {
    Tooltip.dismissAllToolTips();
    focus.requestFocus();
    st.showStart(false);
  }

  @override
  void dispose() {
    _keys.dispose();
    _auto?.cancel();
    _scroll.dispose();
    focus.dispose();
    _filterFocus.dispose();
    _filter.dispose();
    super.dispose();
  }

  // Event handlers -------------------------------------------------------------------------------

  Future<void> _pick(String dir) async {
    _auto?.cancel();
    final err = await st.pick(dir);
    if (mounted) showActionError(context, err);
  }

  void _pickCursor() {
    final shown = st.shown;
    if (shown.isNotEmpty) _pick(shown[st.cursor.clamp(0, shown.length - 1)]);
  }

  /// Enter in the filter: the field drops its focus on submit (to the route scope, outside the
  /// shell's keys), so the list takes the keyboard back before the pick.
  void _submitFilter() {
    if (st.startShown) {
      _start.currentState?.takeFocus();
      _start.currentState?.openCursor();
      return;
    }
    focus.requestFocus();
    _pickCursor();
  }

  /// Where the filter gives the keyboard back: the start screen's list while it shows, else the
  /// repo list.
  void _leaveFilter() => st.startShown ? _start.currentState?.takeFocus() : focus.requestFocus();

  /// A click picks the directory; a click on the one that already is the Active Directory opens the project (the first mode with something to do).
  void _tap(String dir) {
    if (dir == st.active && widget.onOpen != null) return widget.onOpen!();
    focus.requestFocus();
    _pick(dir);
  }

  Future<void> _terminal(String path) async => _say(await st.openTerminal(path));

  Future<void> _folder(String path) async => _say(await st.openInFileManager(path));

  /// Manage, from the row's menu: make it the Active Directory and go on to the project, as Purrage's
  /// "Manage" opened the repository in Changes.
  Future<void> _manage(String path) async {
    await _pick(path);
    if (mounted) widget.onOpen?.call();
  }

  /// A right click on a row: offer what can be done to it, as Purrage's Directories list did.
  Future<void> _menu(RepoEntry entry, Offset at) async {
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final choice = await showMenu<RepoMenu>(
      context: context,
      position: RelativeRect.fromRect(at & Size.zero, Offset.zero & overlay.size),
      items: repoMenuItems(stale: entry.stale),
    );
    if (!mounted) return;
    switch (choice) {
      case RepoMenu.manage:
        _manage(entry.path);
      case RepoMenu.open:
        _folder(entry.path);
      case RepoMenu.terminal:
        _terminal(entry.path);
      case RepoMenu.crawl:
        st.scanFrom(entry.path);
      case RepoMenu.remove:
        st.remove(entry.path);
      case null:
        break;
    }
  }

  void _say(String? err) {
    if (mounted) showActionError(context, err);
  }

  /// When the filter leaves one dir, it becomes the Active Directory after a short pause, so
  /// typing on doesn't switch to a dir the next key filters out anyway.
  void _filtered(String q) {
    st.setFilter(q);
    _auto?.cancel();
    // On the start screen the filter narrows Recent (the screen reads the text); no repo is picked.
    if (st.startShown) return setState(() {});
    final hits = st.shown;
    if (q.trim().isEmpty || hits.length != 1 || hits.single == st.active) return;
    _auto = Timer(const Duration(milliseconds: 300), () {
      if (mounted && st.shown.length == 1) _pick(st.shown.single);
    });
  }

  void _clearFilter() {
    _filter.clear();
    st.setFilter('');
  }

  // Keys: j/k, gg/G, Ctrl+D/U move, Enter picks, / or Tab filters, n toggles, Esc clears the
  // filter, then shows the start screen.
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    final k = e.logicalKey;
    // The filter row sits above both screens; then the start screen has its own keys, and what it
    // leaves goes on to the shell, not to the hidden list.
    if (_filterFocus.hasFocus) return _filterKey(k);
    if (st.startShown) return _startKey(e);
    final action = switch (k) {
      LogicalKeyboardKey.keyD when hw.isControlPressed => () => _move(10),
      LogicalKeyboardKey.keyU when hw.isControlPressed => () => _move(-10),
      _ when hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed => null,
      _ when pageKey(e) != null => () => _page(pageKey(e)!),
      LogicalKeyboardKey.enter => _pickCursor,
      _ when e.character == '/' => _filterFocus.requestFocus, // the character: `?` shares the key
      LogicalKeyboardKey.tab => hw.isShiftPressed ? _filterFocus.requestFocus : _toRail,
      LogicalKeyboardKey.escape when _filter.text.isNotEmpty => _clearFilter,
      LogicalKeyboardKey.escape when e is KeyDownEvent => _showStart,
      _ => null,
    };
    if (action != null) {
      action();
      return KeyEventResult.handled;
    }
    // The arrows, hjkl and wasd are one set of keys (see nav_keys.dart); a pending `g` owns the next key.
    final nav = _keys.pending || hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed ? null : navKey(e);
    if (nav != null) {
      if (nav.vertical) _move(nav.delta);
      if (nav.dir == NavDir.left) _toRail();
      return KeyEventResult.handled;
    }
    // Character first; unshifted logical letter when character is null (live Windows path for `gi`).
    if (_keys.press(commandChar(e))) return KeyEventResult.handled;
    if (e.character != null || hw.isShiftPressed) return KeyEventResult.ignored;
    // Not a plain letter. Only the fallback is gated: AltGr (Ctrl+Alt) types `{` and `}` above.
    if (hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed) return KeyEventResult.ignored;
    return _keys.pressLogical(k) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  /// Esc with the keyboard on the view itself (a click beside the start screen's controls).
  KeyEventResult _startKey(KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
    _showList();
    return KeyEventResult.handled;
  }

  /// In the filter: Esc, Tab or arrow down go back to the list (the start screen's, while it shows).
  KeyEventResult _filterKey(LogicalKeyboardKey k) {
    if (k == LogicalKeyboardKey.tab && HardwareKeyboard.instance.isShiftPressed) {
      _toRail();
      return KeyEventResult.handled;
    }
    // Left moves the text cursor, except at the leftmost edge (or in an empty field): the rail.
    if (k == LogicalKeyboardKey.arrowLeft && !HardwareKeyboard.instance.isShiftPressed && cursorAtStart(_filter)) {
      _toRail();
      return KeyEventResult.handled;
    }
    const back = [LogicalKeyboardKey.escape, LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.tab];
    if (!back.contains(k)) return KeyEventResult.ignored;
    _leaveFilter();
    return KeyEventResult.handled;
  }

  // Layout -------------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focus,
    onKeyEvent: _onKey,
    child: ListenableBuilder(listenable: st, builder: (context, _) => _panes()),
  );

  /// Title, crawl line and the filter row stay above both screens. Below: the repo list (kept
  /// built while hidden so its scroll survives) or the start / connect / recent screen.
  Widget _panes() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _ReposHeader(state: st, showNeovimSwitch: st.session.kind == BackendKind.nvim),
      _DirsFilter(
        controller: _filter,
        focus: _filterFocus,
        onChanged: _filtered,
        onSubmitted: _submitFilter,
        onScanUp: st.scanUp,
        onRefresh: st.load,
        startShown: st.startShown,
        onToggleStart: () => st.startShown ? _showList() : _showStart(),
      ),
      Expanded(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: st.startShown,
              child: ExcludeFocus(excluding: st.startShown, child: _body()),
            ),
            if (st.startShown)
              ConnectScreen(
                key: _start,
                onBack: _showList,
                onRail: _toRail,
                query: _filter.text,
                cursor: _startCursor,
                onCursor: (i) => _startCursor = i,
                onSearch: _filterFocus.requestFocus,
              ),
          ],
        ),
      ),
    ],
  );

  Widget _body() {
    if (st.error != null) return ErrorPane(st.error!, onRetry: st.load);
    if (st.entries.isEmpty) return Empty(st.loading || st.browser.scanning ? 'Looking for repositories…' : 'No repositories found.');
    if (st.shown.isEmpty) return const Empty('No directory matches.');
    // A middle click on the list (TASK-240): the wheel steps the cursor a row a notch, as in Tasks
    // and Add and Ignore; Shift + the wheel steps Settings' wheel step.
    return WheelMode(
      onStep: _move,
      step: st.session.wheelStep,
      builder: (context, steps) => _RepoList(
        controller: _scroll,
        scrolls: !steps,
        cursorRow: _cursorRow,
        entries: st.shownEntries,
        cursor: st.cursor,
        active: st.active,
        onTap: _tap,
        onMenu: _menu,
      ),
    );
  }
}

/// What a repository's right-click menu offers, as in Purrage.
enum RepoMenu { manage, open, terminal, crawl, remove }

/// The menu: "Manage" makes it the Active Directory and opens the project, "Open" shows the folder as
/// Settings says, "Terminal" starts a terminal there, "Crawl from here" walks from it. A stale hint
/// only offers "Remove".
List<PopupMenuEntry<RepoMenu>> repoMenuItems({required bool stale}) => stale
    ? [
        const PopupMenuItem(
          value: RepoMenu.remove,
          height: 32,
          child: Tooltip(positionDelegate: pointerTooltipPosition, message: 'Remove this hint from the list', child: Text('Remove')),
        ),
      ]
    : [
        const PopupMenuItem(
          value: RepoMenu.manage,
          height: 32,
          child: Tooltip(positionDelegate: pointerTooltipPosition, message: 'Make it the Active Directory and open the project', child: Text('Manage')),
        ),
        const PopupMenuItem(
          value: RepoMenu.open,
          height: 32,
          child: Tooltip(positionDelegate: pointerTooltipPosition, message: 'Open this folder: in the editor or the file manager, as Settings says', child: Text('Open')),
        ),
        const PopupMenuItem(
          value: RepoMenu.terminal,
          height: 32,
          child: Tooltip(positionDelegate: pointerTooltipPosition, message: 'Open a terminal in this folder', child: Text('Terminal')),
        ),
        const PopupMenuItem(
          value: RepoMenu.crawl,
          height: 32,
          child: Tooltip(positionDelegate: pointerTooltipPosition, message: 'Look for repositories from this folder', child: Text('Crawl from here')),
        ),
      ];

class _DirsFilter extends StatelessWidget {
  const _DirsFilter({
    required this.controller,
    required this.focus,
    required this.onChanged,
    required this.onSubmitted,
    required this.onScanUp,
    required this.onRefresh,
    required this.startShown,
    required this.onToggleStart,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;
  final VoidCallback onScanUp;
  final VoidCallback onRefresh;
  final bool startShown;
  final VoidCallback onToggleStart;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
    child: Row(
      children: [
        _LabeledIconAction(
          icon: Icons.arrow_upward,
          label: 'Up',
          tooltip: 'Crawl from the parent folder',
          onPressed: onScanUp,
        ),
        _LabeledIconAction(
          icon: Icons.refresh,
          label: 'Refresh',
          tooltip: 'Look again: the hints and the crawl (r)',
          onPressed: onRefresh,
        ),
        _LabeledIconAction(
          icon: startShown ? Icons.folder_outlined : Icons.home_outlined,
          label: startShown ? 'Repos' : 'Start',
          tooltip: startShown
              ? 'Back to the repository list (Esc)'
              : 'Start screen: recent, open folder, connect (Esc)',
          onPressed: onToggleStart,
        ),
        const SizedBox(width: 4),
        // The filter takes the keyboard on both screens: on the start screen it narrows Recent
        // (TASK-241; it was excluded from focus there, so it could not be typed in).
        Expanded(
          child: SearchFieldScope(
            controller: controller,
            child: ClearOnAltX(
              controller: controller,
              onCleared: onChanged,
              child: TextField(
                controller: controller,
                focusNode: focus,
                style: T.body,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 15, color: C.muted),
                  prefixIconConstraints: const BoxConstraints(minWidth: 30),
                  suffixIcon: ClearButton(controller: controller, onCleared: onChanged),
                  suffixIconConstraints: ClearButton.constraints,
                  hintText: 'Filter (/)',
                ),
                onChanged: onChanged,
                onSubmitted: (_) => onSubmitted(),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Icon + visible label; the whole chip is the tap target (label included).
class _LabeledIconAction extends StatelessWidget {
  const _LabeledIconAction({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(positionDelegate: pointerTooltipPosition, 
    message: tooltip,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: SelectionContainer.disabled(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: C.muted),
                const SizedBox(width: 4),
                Text(label, style: T.small),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}


// Organisms ---------------------------------------------------------------------------------------

/// The title, the Neovim-only switch, and the crawl line (folder, status, drives).
/// Up, Refresh and Start/Repos sit on the filter row below.
class _ReposHeader extends StatelessWidget {
  const _ReposHeader({required this.state, required this.showNeovimSwitch});

  final ReposState state;
  final bool showNeovimSwitch;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PaneHeader(
        title: Row(children: [const Text('Repos'), const SizedBox(width: 8), if (state.browser.scanning) const Spinner()]),
        trailing: [
          if (showNeovimSwitch) _NewNeovimSwitch(on: state.newNeovim, onToggle: state.toggleNewNeovim),
        ],
      ),
      _CrawlLine(state: state),
    ],
  );
}

/// Where the crawl walks from, the drives to walk instead, and what the last walk did.
class _CrawlLine extends StatelessWidget {
  const _CrawlLine({required this.state});

  final ReposState state;

  String get _status {
    final b = state.browser;
    if (b.scanning) return 'looking… ${b.repos.length} found';
    return state.lastReport?.summary ?? '';
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
    child: Row(
      children: [
        const Icon(Icons.travel_explore, size: 14, color: C.muted),
        const SizedBox(width: 6),
        Tooltip(positionDelegate: pointerTooltipPosition, 
          message: 'The crawl walks from here, ${state.browser.maxDepth <= 0 ? 'as far down as it goes' : '${state.browser.maxDepth} levels down'}',
          child: Text(state.crawlFolder, style: T.small),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(_status, style: T.tiny, overflow: TextOverflow.ellipsis)),
        _Drives(state: state),
      ],
    ),
  );
}

/// One small button per drive (Windows): the crawl starts from its root.
class _Drives extends StatefulWidget {
  const _Drives({required this.state});

  final ReposState state;

  @override
  State<_Drives> createState() => _DrivesState();
}

class _DrivesState extends State<_Drives> {
  late final Future<List<String>> _drives = widget.state.drives();

  @override
  Widget build(BuildContext context) => FutureBuilder<List<String>>(
    future: _drives,
    builder: (context, snap) {
      final drives = snap.data ?? const <String>[];
      if (drives.isEmpty) return const SizedBox.shrink();
      return Row(
        children: [
          const Text('scan from:', style: T.tiny),
          for (final d in drives)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Semantics(
                container: true, // each tooltip its own node (see CLAUDE.md, tooltip semantics)
                child: Tooltip(positionDelegate: pointerTooltipPosition, 
                  message: 'Crawl the whole drive $d',
                  child: SmallButton(d, onPressed: () => widget.state.scanFrom(d)),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _RepoList extends StatelessWidget {
  const _RepoList({
    required this.controller,
    required this.scrolls,
    required this.cursorRow,
    required this.entries,
    required this.cursor,
    required this.active,
    required this.onTap,
    required this.onMenu,
  });

  final ScrollController controller;

  /// False while the wheel steps the cursor ([WheelMode]): the list does not scroll on its own.
  final bool scrolls;

  /// On the cursor's row.
  final GlobalKey cursorRow;
  final List<RepoEntry> entries;
  final int cursor;
  final String? active;
  final ValueChanged<String> onTap;

  /// A right click on a row, with the row and where it happened.
  final void Function(RepoEntry entry, Offset at) onMenu;

  @override
  Widget build(BuildContext context) {
    final a = active?.toLowerCase();
    return ListView.builder(
      controller: controller,
      physics: scrolls ? null : const NeverScrollableScrollPhysics(),
      itemCount: entries.length,
      itemBuilder: (context, i) => DirRow(
        key: i == cursor ? cursorRow : null,
        entry: entries[i],
        selected: i == cursor,
        active: entries[i].path.toLowerCase() == a,
        onTap: () => onTap(entries[i].path),
        onMenu: (at) => onMenu(entries[i], at),
      ),
    );
  }
}

// Molecules and atoms -----------------------------------------------------------------------------

const _sourceLabels = {
  'connected': 'open',
  'active': 'open',
  'startdirs': 'start dirs',
  'recent': 'recent',
  'found': '',
};

/// The room a row's label takes: the widest of them, so the folder and name columns before it stay
/// the same width on every row.
final double _labelWidth = [
  'no longer a repository',
  'Active Directory',
  ..._sourceLabels.values.where((s) => s.isNotEmpty),
].map((s) => textWidth(s, T.tiny)).fold(0, (a, b) => a > b ? a : b);

/// A repository in the list: the folder right-aligned, the name in the folder amber, as in Purrage. The
/// Active Directory keeps the amber name and is marked by the accent bar, the accent tint and its label;
/// a stale hint is greyed. There are no row buttons: a right click opens the row's menu.
class DirRow extends StatelessWidget {
  const DirRow({
    super.key,
    required this.entry,
    required this.selected,
    required this.active,
    required this.onTap,
    required this.onMenu,
  });

  final RepoEntry entry;
  final bool selected, active;
  final VoidCallback onTap;

  /// A right click, with where it happened.
  final ValueChanged<Offset> onMenu;

  @override
  Widget build(BuildContext context) {
    final (folder, name) = splitPath(entry.path);
    final marked = active || selected;
    return HoverRow(
      selected: selected || active,
      selectedColor: active ? C.current : C.surface2,
      bar: marked ? C.accent : Colors.transparent,
      onTap: entry.stale ? null : onTap,
      onContextMenu: onMenu,
      padding: const EdgeInsets.fromLTRB(11, 7, 14, 7),
      child: Row(
        children: [
          Icon(
            active ? Icons.folder_special : Icons.folder_outlined,
            size: 15,
            color: entry.stale ? C.faint : (active ? C.accent : C.muted),
          ),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: PathFolder(folder)),
          const SizedBox(width: 8),
          Expanded(flex: 3, child: PathName(name, color: entry.stale ? C.faint : C.folder)),
          const SizedBox(width: 8),
          SizedBox(width: _labelWidth, child: _RowLabel(entry: entry, active: active)),
        ],
      ),
    );
  }
}

/// The end of a row, right-aligned in a fixed slot: what the hint is, "Active Directory", or that the
/// folder is gone.
class _RowLabel extends StatelessWidget {
  const _RowLabel({required this.entry, required this.active});

  final RepoEntry entry;
  final bool active;

  String get _text => entry.stale
      ? 'no longer a repository'
      : active
      ? 'Active Directory'
      : (_sourceLabels[entry.source] ?? '');

  @override
  Widget build(BuildContext context) => Text(
    _text,
    textAlign: TextAlign.right,
    overflow: TextOverflow.ellipsis,
    maxLines: 1,
    style: active ? T.tiny.copyWith(color: C.accent) : T.tiny,
  );
}

class _NewNeovimSwitch extends StatelessWidget {
  const _NewNeovimSwitch({required this.on, required this.onToggle});

  final bool on;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) => Tooltip(positionDelegate: pointerTooltipPosition, 
    message: 'Picking a dir starts a new Neovim there instead of moving this one (n)',
    child: Row(
      children: [
        const Text('New Neovim per directory', style: T.small),
        Transform.scale(scale: .7, child: Switch(value: on, onChanged: (_) => onToggle())),
      ],
    ),
  );
}
