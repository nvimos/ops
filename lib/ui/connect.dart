import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../state/nvim_launcher.dart';
import '../state/prefs.dart';
import '../state/session.dart';
import 'nav_keys.dart';
import 'reveal.dart';
import 'theme.dart';
import 'widgets.dart';
import 'pointer_tooltip.dart';

/// The start screen: the recent entries, open a folder, connect to or start a Neovim. Shown while
/// not connected, and in the Repos mode over an open session (Esc, [onBack]).
///
/// Keys: the motion keys move through Recent (past its last row: the folder field), Enter opens the
/// entry, Delete forgets it, Tab / Shift+Tab visit every stop and then the rail.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({
    super.key,
    this.onBack,
    this.onRail,
    this.autofocus = false,
    this.query = '',
    this.cursor = 0,
    this.onCursor,
    this.onSearch,
  });

  /// Esc: back to what the screen covers; null while there is nothing behind it.
  final VoidCallback? onBack;

  /// Gives the keyboard to the mode rail (Left, Tab round the cycle).
  final VoidCallback? onRail;

  /// Take the keyboard when the screen appears.
  final bool autofocus;

  /// Only the Recent entries whose folder or address contains it (the Repos filter, TASK-241).
  final String query;

  /// The Recent row the cursor starts on, and where it went: the Repos mode keeps it while the
  /// screen is not shown, so Esc away and back finds it where it was (TASK-241).
  final int cursor;
  final ValueChanged<int>? onCursor;

  /// `/` on the list: the keyboard to the filter of what the screen sits in.
  final VoidCallback? onSearch;

  @override
  State<ConnectScreen> createState() => ConnectScreenState();
}

class ConnectScreenState extends State<ConnectScreen> {
  late final TextEditingController _addr;
  final _folder = TextEditingController();
  final _root = FocusNode(debugLabel: 'start screen', canRequestFocus: false, skipTraversal: true);
  final _listFocus = FocusNode(debugLabel: 'recent list');
  final _folderFocus = FocusNode(debugLabel: 'open folder');
  final _addrFocus = FocusNode(debugLabel: 'nvim address');
  final _scroll = ScrollController();
  final _cursorRow = GlobalKey();

  /// The Recent row under the keyboard, in [_recents].
  late int _cursor = widget.cursor;

  int get cursor => _cursor;

  set cursor(int i) {
    _cursor = i;
    widget.onCursor?.call(i);
  }

  /// The Recent entries the list shows: those matching [ConnectScreen.query].
  List<Recent> get _recents {
    final all = SessionScope.read(context).recents;
    final q = widget.query.trim().toLowerCase();
    return q.isEmpty ? all : [for (final r in all) if (r.target.toLowerCase().contains(q)) r];
  }

  @override
  void didUpdateWidget(ConnectScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new filter: the cursor on the first match.
    if (oldWidget.query != widget.query) cursor = 0;
  }

  /// Ways to start a Neovim the app can connect to.
  static const _howTo =
      'nvim --listen 127.0.0.1:6666\n'
      ':NvimosServe        (in a running Neovim)\n'
      'make nvim           (in the ops checkout)\n'
      'ssh -L 6666:127.0.0.1:6666 user@host   (supported remote)';

  static const _remoteExplain =
      'This address is not loopback: the session is unencrypted. Anyone on the path can read and '
      'change it. Prefer SSH port forwarding to a Neovim that listens on 127.0.0.1. A remote '
      'address is not saved in Recent.';

  @override
  void initState() {
    super.initState();
    _addr = TextEditingController(text: SessionScope.read(context).address)..addListener(_onAddr);
    if (widget.autofocus) WidgetsBinding.instance.addPostFrameCallback((_) => _autofocus());
  }

  /// On appearing, unless the keyboard is somewhere on purpose (the rail), or there is no Recent
  /// entry and nothing behind the screen: then the app keeps it. One step later than the frame, so
  /// a focus another callback asked for in this frame has arrived and is seen.
  void _autofocus() => scheduleMicrotask(() {
    if (!mounted || (widget.onBack == null && _recents.isEmpty)) return;
    if (FocusManager.instance.primaryFocus?.debugLabel != 'rail') takeFocus();
  });

  /// The keyboard to the Recent list. Without entries it still holds the keys (never a text field
  /// on its own, which would swallow the app's letter keys).
  void takeFocus() {
    if (mounted) _listFocus.requestFocus();
  }

  /// Tab / Shift+Tab from the rail: the first / last stop.
  void enter({required bool forward}) {
    if (forward) return takeFocus();
    final stops = _stops();
    if (stops.isNotEmpty) _focusStop(stops.last);
  }

  /// Every element that takes the keyboard, in reading order.
  List<FocusNode> _stops() => _root.traversalDescendants.toList()
    ..sort((a, b) {
      final dy = a.rect.center.dy - b.rect.center.dy;
      return dy.abs() > 12 ? dy.sign.toInt() : a.rect.left.compareTo(b.rect.left);
    });

  void _focusStop(FocusNode node) {
    node.requestFocus();
    final at = node.context;
    if (at != null) revealContext(_scroll, at);
  }

  void _step(int delta) {
    final stops = _stops();
    final now = FocusManager.instance.primaryFocus;
    final i = now == null ? -1 : stops.indexOf(now);
    final next = i < 0 ? 0 : i + delta;
    if (next >= 0 && next < stops.length) return _focusStop(stops[next]);
    widget.onRail?.call();
  }

  /// Move the Recent cursor; past the last row the folder field gets the keyboard.
  void moveCursor(int delta) {
    final n = _recents.length;
    if (delta > 0 && cursor >= n - 1) return _focusStop(_folderFocus);
    if (n == 0) return;
    setState(() => cursor = (cursor + delta).clamp(0, n - 1));
    _revealCursor();
  }

  void _revealCursor() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final row = _cursorRow.currentContext;
    if (row != null && row.mounted) revealContext(_scroll, row);
  });

  /// Up from the folder field: the list, on its lowest row.
  void _upToList() {
    final n = _recents.length;
    if (n == 0) return;
    setState(() => cursor = n - 1);
    _listFocus.requestFocus();
    _revealCursor();
  }

  Recent? get _atCursor {
    final all = _recents;
    return all.isEmpty ? null : all[cursor.clamp(0, all.length - 1)];
  }

  /// Enter on the list, or in the filter above the screen: open the entry under the cursor.
  void openCursor() {
    final s = SessionScope.read(context);
    final r = _atCursor;
    if (r != null && s.conn != Conn.connecting) s.openRecent(r);
  }

  void _forgetCursor() {
    final s = SessionScope.read(context);
    final r = _atCursor;
    if (r == null) return;
    s.forget(r);
    final n = _recents.length;
    setState(() => cursor = cursor.clamp(0, n == 0 ? 0 : n - 1));
  }

  // Keys -----------------------------------------------------------------------------------------

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed) return KeyEventResult.ignored;
    final action = switch (e.logicalKey) {
      LogicalKeyboardKey.tab => () => _step(hw.isShiftPressed ? -1 : 1),
      LogicalKeyboardKey.escape when widget.onBack != null => widget.onBack,
      _ => _listFocus.hasPrimaryFocus ? _listAction(e) : _fieldAction(e.logicalKey),
    };
    if (action == null) return KeyEventResult.ignored;
    action();
    return KeyEventResult.handled;
  }

  VoidCallback? _listAction(KeyEvent e) {
    final nav = navKey(e);
    if (nav != null) {
      if (nav.vertical) return () => moveCursor(nav.delta);
      return nav.dir == NavDir.left ? widget.onRail : null;
    }
    return switch (e.logicalKey) {
      LogicalKeyboardKey.enter => openCursor,
      LogicalKeyboardKey.delete => _forgetCursor,
      _ when commandChar(e) == '/' => widget.onSearch, // the character: `?` shares the key and opens Help
      _ => null,
    };
  }

  /// In a text field: Esc (with nothing to go back to) leaves it for the list, Up / Down move
  /// between the stops, Left at the start of the text goes to the rail.
  VoidCallback? _fieldAction(LogicalKeyboardKey k) {
    final inFolder = _folderFocus.hasPrimaryFocus;
    if (!inFolder && !_addrFocus.hasPrimaryFocus) return null;
    final field = inFolder ? _folder : _addr;
    return switch (k) {
      LogicalKeyboardKey.escape => takeFocus,
      LogicalKeyboardKey.arrowUp => inFolder ? _upToList : () => _focusStop(_folderFocus),
      LogicalKeyboardKey.arrowDown => () => _step(1),
      LogicalKeyboardKey.arrowLeft when !HardwareKeyboard.instance.isShiftPressed && cursorAtStart(field) =>
        widget.onRail,
      _ => null,
    };
  }

  void _onAddr() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _addr.removeListener(_onAddr);
    _addr.dispose();
    _folder.dispose();
    _root.dispose();
    _listFocus.dispose();
    _folderFocus.dispose();
    _addrFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _remoteAddr {
    final a = _addr.text.trim();
    return a.isNotEmpty && !isLoopbackAddress(a);
  }

  void _openFolder() {
    final dir = _folder.text.trim();
    if (dir.isNotEmpty) SessionScope.read(context).openFolder(dir);
  }

  void _connect() => SessionScope.read(context).connect(address: _addr.text.trim());

  Future<void> _startNeovim(NvimKind kind) async {
    final s = SessionScope.read(context);
    try {
      final addr = _addr.text.trim();
      // Over an open session: connecting drops it, and a Neovim already listening there is used.
      if (s.conn == Conn.connected || addr != s.address) await s.connect(address: addr);
      await s.startNeovim(kind: kind);
    } catch (e) {
      s.showError('could not start ${kind.label}: $e');
    }
  }

  void _cancel() => SessionScope.read(context).cancelConnect();

  void _stopHeadless() => SessionScope.read(context).stopHeadlessNeovims();

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    return Focus(
      focusNode: _root,
      onKeyEvent: _onKey,
      child: Center(
        child: SingleChildScrollView(
          controller: _scroll,
          child: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [_recent(s), ..._openAndConnect(s), ..._outcome(s)],
            ),
          ),
        ),
      ),
    );
  }

  Widget _recent(Session s) {
    final recents = _recents;
    return Focus(
      focusNode: _listFocus,
      skipTraversal: recents.isEmpty, // an empty list shows nothing, so Tab passes it
      child: ListenableBuilder(
        listenable: _listFocus,
        builder: (context, _) => RecentList(
          recents: recents,
          onOpen: s.openRecent,
          onForget: s.forget,
          enabled: s.conn != Conn.connecting,
          cursor: _listFocus.hasFocus && recents.isNotEmpty ? cursor.clamp(0, recents.length - 1) : null,
          cursorKey: _cursorRow,
        ),
      ),
    );
  }

  List<Widget> _openAndConnect(Session s) => [
    OpenFolderRow(controller: _folder, focus: _folderFocus, onOpen: _openFolder, busy: s.conn == Conn.connecting),
    const SizedBox(height: 24),
    const Text('Connect to Neovim', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
    const SizedBox(height: 6),
    Text(
      s.conn == Conn.connected
          ? 'Start Neovim with the nvimos plugin listening, then connect. This replaces the open session.'
          : 'Start Neovim with the nvimos plugin listening, then retry.',
      style: T.small,
    ),
    const SizedBox(height: 16),
    AddressRow(
      controller: _addr,
      focus: _addrFocus,
      label: s.conn == Conn.connected ? 'Connect' : 'Retry',
      busy: s.conn == Conn.connecting || s.starting != null,
      onConnect: _connect,
      onCancel: _cancel,
      remote: _remoteAddr,
    ),
    if (_remoteAddr) ...[
      const SizedBox(height: 8),
      const ExcludeFocusTraversal(
        child: SelectableText(_remoteExplain, style: TextStyle(fontSize: 12, color: C.yellow)),
      ),
    ],
    const SizedBox(height: 8),
    StartButtons(
      starting: s.starting,
      enabled: s.conn != Conn.connecting,
      onStart: _startNeovim,
      onStopHeadless: _stopHeadless,
    ),
  ];

  /// Text only: selectable, but no Tab stops.
  List<Widget> _outcome(Session s) => [
    if (s.error != null) ExcludeFocusTraversal(child: ConnectError(s.error!)),
    if (s.notice != null) ExcludeFocusTraversal(child: ConnectNotice(s.notice!)),
    const SizedBox(height: 20),
    const ExcludeFocusTraversal(child: CodeBox(_howTo)),
    const SizedBox(height: 12),
    ExcludeFocusTraversal(child: LaunchLog(text: s.launchLog)),
  ];
}

/// The address field and the Retry button; Enter in the field connects too.
/// While [busy] the button is Cancel. [remote] shows the unencrypted badge beside the field.
class AddressRow extends StatelessWidget {
  const AddressRow({
    super.key,
    required this.controller,
    required this.busy,
    required this.onConnect,
    required this.onCancel,
    this.remote = false,
    this.focus,
    this.label = 'Retry',
  });

  final TextEditingController controller;
  final FocusNode? focus;

  /// What the button says while not [busy].
  final String label;
  final bool busy;
  final bool remote;
  final VoidCallback onConnect, onCancel;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: TextField(controller: controller, focusNode: focus, style: T.body, onSubmitted: (_) => onConnect()),
      ),
      if (remote) ...[
        const SizedBox(width: 8),
        const Tooltip(positionDelegate: pointerTooltipPosition, 
          message: 'Anyone on the path can read and change this Neovim session',
          child: Pill('remote, unencrypted', color: C.yellow),
        ),
      ],
      const SizedBox(width: 8),
      if (busy)
        SmallButton('Cancel', danger: true, onPressed: onCancel)
      else
        SmallButton(label, primary: true, onPressed: onConnect),
    ],
  );
}

/// Start Neovim on the address with the backend plugin (console, nvim-qt or headless), then connect;
/// and stop every headless Neovim.
class StartButtons extends StatelessWidget {
  const StartButtons({
    super.key,
    required this.starting,
    required this.enabled,
    required this.onStart,
    required this.onStopHeadless,
  });

  /// The kind being started, if any.
  final NvimKind? starting;
  final bool enabled;
  final ValueChanged<NvimKind> onStart;
  final VoidCallback onStopHeadless;

  static const _buttons = [
    (NvimKind.console, 'Start Neovim', Icons.play_arrow, 'nvim in its own console window'),
    (NvimKind.qt, 'Start nvim-qt', Icons.web_asset, 'the nvim-qt GUI'),
    (NvimKind.headless, 'Start headless', Icons.dns_outlined, 'nvim --headless, detached: no window, keeps running after the app quits'),
  ];

  Widget _start((NvimKind, String, IconData, String) b) {
    final (kind, label, icon, tip) = b;
    return Tooltip(positionDelegate: pointerTooltipPosition, 
      message: tip,
      child: SmallButton(
        starting == kind ? 'Starting…' : label,
        icon: icon,
        onPressed: starting == null && enabled ? () => onStart(kind) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final b in _buttons) _start(b),
      Tooltip(positionDelegate: pointerTooltipPosition, 
        message: 'stop every nvim --headless of this user (from the process list)',
        child: SmallButton('Stop headless', icon: Icons.stop, danger: true, onPressed: starting == null ? onStopHeadless : null),
      ),
    ],
  );
}

/// A neutral outcome under the address field.
class ConnectNotice extends StatelessWidget {
  const ConnectNotice(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: SelectableText(text, style: T.small),
  );
}

class ConnectError extends StatelessWidget {
  const ConnectError(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: SelectableText(text, style: const TextStyle(fontSize: 12, color: C.yellow)),
  );
}

/// What the last start ran and printed: the commands, their output, why it failed. Selectable, and
/// it scrolls when it is long.
class LaunchLog extends StatelessWidget {
  const LaunchLog({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: 240),
    child: SingleChildScrollView(
      child: CodeBox(text.isEmpty ? 'Start output shows here: the commands that run, and what they print.' : text),
    ),
  );
}

/// Selectable monospace text on a bordered box, for commands to copy.
class CodeBox extends StatelessWidget {
  const CodeBox(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: C.surface,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: C.border),
    ),
    child: SelectableText(text, style: T.code),
  );
}

/// The folders and addresses opened before, newest first; a click opens one with the backend it
/// was opened with. The cross forgets an entry.
class RecentList extends StatelessWidget {
  const RecentList({
    super.key,
    required this.recents,
    required this.onOpen,
    required this.onForget,
    required this.enabled,
    this.cursor,
    this.cursorKey,
  });

  final List<Recent> recents;
  final ValueChanged<Recent> onOpen, onForget;
  final bool enabled;

  /// The row under the keyboard, null while the list does not have it (the title is lit with it).
  final int? cursor;

  /// Goes on the cursor's row, to scroll it into view.
  final Key? cursorKey;

  @override
  Widget build(BuildContext context) {
    if (recents.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recent',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: cursor == null ? null : C.accent),
          ),
          const SizedBox(height: 6),
          for (final (i, r) in recents.indexed)
            RecentRow(
              key: i == cursor ? cursorKey : null,
              recent: r,
              selected: i == cursor,
              onOpen: enabled ? () => onOpen(r) : null,
              onForget: () => onForget(r),
            ),
        ],
      ),
    );
  }
}

class RecentRow extends StatelessWidget {
  const RecentRow({super.key, required this.recent, required this.onOpen, required this.onForget, this.selected = false});

  final Recent recent;
  final bool selected;
  final VoidCallback? onOpen;
  final VoidCallback onForget;

  bool get _folder => recent.kind == BackendKind.local;

  @override
  Widget build(BuildContext context) => Tooltip(positionDelegate: pointerTooltipPosition, 
    message: _folder ? 'open this folder (no Neovim)' : 'connect to this Neovim',
    child: HoverRow(
      onTap: onOpen,
      selected: selected,
      bar: selected ? C.accent : Colors.transparent,
      child: Row(
        children: [
          Icon(_folder ? Icons.folder_outlined : Icons.lan_outlined, size: 14, color: C.muted),
          const SizedBox(width: 8),
          Expanded(child: Text(recent.target, style: T.body, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          Pill(_folder ? 'folder' : 'Neovim'),
          const SizedBox(width: 4),
          Tooltip(positionDelegate: pointerTooltipPosition, 
            message: 'forget this entry',
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: onForget,
                child: const Padding(padding: EdgeInsets.all(2), child: Icon(Icons.close, size: 14, color: C.muted)),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A folder to open with the local backend: type or paste its path; Enter opens it too.
class OpenFolderRow extends StatelessWidget {
  const OpenFolderRow({super.key, required this.controller, required this.onOpen, required this.busy, this.focus});

  final TextEditingController controller;
  final FocusNode? focus;
  final VoidCallback onOpen;
  final bool busy;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: TextField(
          controller: controller,
          focusNode: focus,
          style: T.body,
          decoration: const InputDecoration(hintText: 'Folder of a git repository'),
          onSubmitted: (_) => onOpen(),
        ),
      ),
      const SizedBox(width: 8),
      SmallButton('Open folder', primary: true, icon: Icons.folder_open, onPressed: busy ? null : onOpen),
    ],
  );
}
