import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../backend/models.dart';
import '../state/hot_reload.dart';
import '../state/prefs.dart' show BackendKind;
import '../state/session.dart';
import 'debug_bar.dart';
import 'error_view.dart';
import 'nvim_logo.dart';
import 'theme.dart';
import 'ui_dump.dart';
import 'widgets.dart';
import 'pointer_tooltip.dart';

/// Neovim's current file and cursor (live), the backend and the connection state. The Active
/// Directory and the branch are in `ActiveDirHeader` at the top.
class StatusBar extends StatelessWidget {
  const StatusBar({super.key, this.stateHeader});

  /// The header lines of the copied UI state; with it, a debug build has the Copy state button.
  final ValueGetter<List<String>>? stateHeader;

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    final cur = s.cursor;
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(
        color: C.surface,
        border: Border(top: BorderSide(color: C.border)),
      ),
      child: Row(
        children: [
          Expanded(child: cur == null ? const SizedBox() : _Cursor(cursor: cur, root: s.repo?.root)),
          BackendIndicator(kind: s.kind, connected: s.conn == Conn.connected),
          const SizedBox(width: 8),
          _Connection(
            conn: s.conn,
            address: s.kind == BackendKind.local ? 'local' : s.address,
            remote: s.remoteUnencrypted,
          ),
          if (const HotReload().available) ...[
            const SizedBox(width: 10),
            HotButtons(
              onReload: () => _hot(context, const HotReload().reload),
              onRestart: () => _hot(context, const HotReload().restart),
            ),
          ],
          const SizedBox(width: 10),
          if (kDebugMode) ...[
            if (stateHeader != null) ...[_CopyState(header: stateHeader!), const SizedBox(width: 8)],
            const _InspectToggle(),
            const SizedBox(width: 8),
          ],
          const _DebugToggle(),
        ],
      ),
    );
  }

  /// Runs [action]; a failure is shown and thrown again, so the button stops its pulse.
  static Future<void> _hot(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (context.mounted) showActionError(context, '$e');
      rethrow;
    }
  }
}

/// Hot reload and hot restart: for the debug run (`make run`, `make live`) only;
/// the caller leaves them out of a release build. The clicked one pulses yellow until its action is
/// done, and both take no click meanwhile; a restart pulses until the new app replaces this one.
class HotButtons extends StatefulWidget {
  const HotButtons({super.key, required this.onReload, required this.onRestart});

  final FutureOr<void> Function() onReload;
  final FutureOr<void> Function() onRestart;

  @override
  State<HotButtons> createState() => _HotButtonsState();
}

enum _Hot { reload, restart }

class _HotButtonsState extends State<HotButtons> {
  _Hot? _busy;

  Future<void> _run(_Hot which) async {
    if (_busy != null) return;
    setState(() => _busy = which);
    var done = false;
    try {
      await (which == _Hot.reload ? widget.onReload() : widget.onRestart());
      done = true;
    } catch (_) {
      // the caller shows the error; the pulse stops
    } finally {
      // a restart that went through keeps pulsing: the new app replaces this one
      if (mounted && !(done && which == _Hot.restart)) setState(() => _busy = null);
    }
  }

  Widget _button(_Hot which, IconData icon, String tooltip, String busyTip) {
    if (_busy == which) return _PulsingIcon(icon: icon, tooltip: busyTip);
    return IconAction(icon: icon, tooltip: tooltip, onPressed: _busy == null ? () => _run(which) : null);
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _button(_Hot.reload, Icons.bolt, 'Hot reload: the changed code, the state kept', 'Hot reload running'),
      _button(_Hot.restart, Icons.restart_alt, 'Hot restart: start the app again', 'Hot restart running'),
    ],
  );
}

/// A hot button while its action runs: the icon pulses between muted and yellow. The animation
/// runs only while this is shown.
class _PulsingIcon extends StatefulWidget {
  const _PulsingIcon({required this.icon, required this.tooltip});

  final IconData icon;
  final String tooltip;

  @override
  State<_PulsingIcon> createState() => _PulsingIconState();
}

class _PulsingIconState extends State<_PulsingIcon> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 450))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Tooltip(
    positionDelegate: pointerTooltipPosition,
    message: widget.tooltip,
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) => Icon(widget.icon, size: 15, color: Color.lerp(C.muted, C.yellow, _pulse.value)),
      ),
    ),
  );
}

/// Neovim's current file (relative to the repo) and cursor.
class _Cursor extends StatelessWidget {
  const _Cursor({required this.cursor, required this.root});

  final Cursor cursor;
  final String? root;

  static String relative(String path, String? root) {
    var p = path.replaceAll('\\', '/');
    if (root != null && p.toLowerCase().startsWith('${root.toLowerCase()}/')) p = p.substring(root.length + 1);
    return p.isEmpty ? '[No Name]' : p;
  }

  @override
  Widget build(BuildContext context) => Text(
    '${relative(cursor.name, root)}  ${cursor.row}:${cursor.col + 1}',
    style: T.tiny,
    overflow: TextOverflow.ellipsis,
  );
}

/// Which backend the session runs on: a desktop for the local one (the app reads the repository
/// itself), Neovim's mark for Neovim. Faint while not connected.
class BackendIndicator extends StatelessWidget {
  const BackendIndicator({super.key, required this.kind, required this.connected});

  final BackendKind kind;
  final bool connected;

  @override
  Widget build(BuildContext context) => Tip(
    kind == BackendKind.local ? 'Backend is local' : 'Backend is nvim',
    child: kind == BackendKind.local
        ? Icon(Icons.desktop_windows_outlined, size: 13, color: connected ? C.muted : C.faint)
        : NvimLogo(size: 12, dimmed: !connected),
  );
}

class _Connection extends StatelessWidget {
  const _Connection({required this.conn, required this.address, this.remote = false});

  final Conn conn;
  final String address;
  final bool remote;

  @override
  Widget build(BuildContext context) {
    final (color, label) = switch (conn) {
      Conn.connected => (C.green, address),
      Conn.connecting => (C.yellow, 'connecting to $address'),
      Conn.disconnected => (C.faint, 'not connected'),
    };
    return Row(
      children: [
        Icon(Icons.circle, size: 8, color: color),
        const SizedBox(width: 6),
        Text(label, style: T.tiny),
        if (remote) ...[
          const SizedBox(width: 6),
          const Tooltip(positionDelegate: pointerTooltipPosition, 
            message: 'Anyone on the path can read and change this Neovim session; use SSH port forwarding',
            child: Pill('remote, unencrypted', color: C.yellow),
          ),
        ],
      ],
    );
  }
}

/// Debug only: puts the UI state as text ([dumpUi]) on the clipboard.
class _CopyState extends StatelessWidget {
  const _CopyState({required this.header});

  final ValueGetter<List<String>> header;

  static const tip = 'Copy state: what is on screen, as text';

  Future<void> _copy(BuildContext context) async {
    // our own tooltip is showing under the pointer: not part of what is asked about
    final text = dumpUi(header: header()).split('\n').where((l) => l.trim() != tip).join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    final note = 'Copied the UI state (${text.split('\n').length} lines)';
    logNote(context, note);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(note), duration: const Duration(seconds: 3)));
  }

  @override
  Widget build(BuildContext context) => Tooltip(positionDelegate: pointerTooltipPosition,
    message: tip,
    child: InkWell(
      mouseCursor: SystemMouseCursors.click,
      canRequestFocus: false, // the focus is part of what is copied
      onTap: () => _copy(context),
      child: const Icon(Icons.content_copy, size: 14, color: C.muted),
    ),
  );
}

/// Debug only: toggles Flutter's widget select mode
/// (`WidgetsBinding.instance.debugShowWidgetInspectorOverrideNotifier`).
class _InspectToggle extends StatelessWidget {
  const _InspectToggle();

  static const tip = 'Inspect: click an element to see its Flutter class';

  @override
  Widget build(BuildContext context) {
    final notifier = WidgetsBinding.instance.debugShowWidgetInspectorOverrideNotifier;
    return ValueListenableBuilder<bool>(
      valueListenable: notifier,
      builder: (context, on, _) => Tooltip(positionDelegate: pointerTooltipPosition, 
        message: tip,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: () => notifier.value = !on,
          child: Icon(Icons.filter_center_focus, size: 14, color: on ? C.yellow : C.muted),
        ),
      ),
    );
  }
}

/// The bottom-right button that shows or hides the debug bar.
class _DebugToggle extends StatelessWidget {
  const _DebugToggle();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: debugBarVisible,
    builder: (context, on, _) => Tooltip(positionDelegate: pointerTooltipPosition, 
      message: on ? 'Hide the debug bar' : 'Show the debug bar (what has the focus)',
      child: InkWell(
        onTap: () => debugBarVisible.value = !on,
        child: Icon(Icons.bug_report_outlined, size: 14, color: on ? C.yellow : C.muted),
      ),
    ),
  );
}
