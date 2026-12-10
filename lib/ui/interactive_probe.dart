import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../state/interactive_control.dart';
import '../state/session.dart';
import 'interactive_snapshot.dart';

/// When `OPS_INTERACTIVE=1`, force the semantics bridge (so UIA can see more than FLUTTERVIEW),
/// write focus, shown mode and [interactiveSnapshot] to a status file for `make test-interactive`,
/// and take its commands.
///
/// Status: `OPS_INTERACTIVE_STATUS`, or `%TEMP%/nvimos-interactive-status.json`. Commands:
/// `OPS_INTERACTIVE_COMMAND`, or `nvimos-interactive-command.json` beside the status file; the
/// status field `done` is the id of the last command that ran.
class InteractiveProbe {
  InteractiveProbe._(this._session, this._path, String commandPath)
      : _control = InteractiveControl(commandPath: commandPath, reset: () => resetHandler);

  final Session _session;
  final String _path;
  final InteractiveControl _control;
  int _seq = 0;

  /// The state last written, without its sequence number and time.
  String _written = '';

  /// The last status did not reach the file (the runner or a scanner had it open): write again.
  bool _unwritten = false;

  static InteractiveProbe? _instance;

  /// Set by the shell: how to put the window back to its starting state. Unused without a probe.
  static InteractiveReset? resetHandler;

  /// Set by the shell: the tasks the workspace holds, for the status file's `tasks`.
  static List<Map<String, Object?>> Function()? tasksSource;

  /// Set by the shell: the Log mode's lines, newest first, for the status file's `log`. A verify case
  /// reads them (a notice is gone after a few seconds; its Log line stays).
  static List<Map<String, Object?>> Function()? logSource;

  static const _pollEvery = Duration(milliseconds: 100);

  /// No-op unless `OPS_INTERACTIVE=1`. Safe to call once from app start.
  static void install(Session session) {
    if (_instance != null) return;
    if (Platform.environment['OPS_INTERACTIVE'] != '1') return;
    SemanticsBinding.instance.ensureSemantics();
    final path = Platform.environment['OPS_INTERACTIVE_STATUS'] ??
        '${Directory.systemTemp.path}${Platform.pathSeparator}nvimos-interactive-status.json';
    final command = Platform.environment['OPS_INTERACTIVE_COMMAND'] ??
        '${File(path).parent.path}${Platform.pathSeparator}nvimos-interactive-command.json';
    final probe = InteractiveProbe._(session, path, command);
    _instance = probe;
    FocusManager.instance.addListener(probe._soon);
    session.shownMode.addListener(probe._soon);
    Timer.periodic(_pollEvery, probe._poll);
    probe._soon();
  }

  Future<void> _poll(Timer _) async {
    final ran = await _control.poll();
    _write(force: ran || _unwritten);
  }

  /// A listener may fire during a build, where the tree cannot be walked: write just after.
  void _soon() => Timer.run(() => _write(force: true));

  /// Write the status; without [force] only when something in it changed.
  void _write({required bool force}) {
    final connected = _session.conn == Conn.connected;
    final state = jsonEncode({
      'focus': FocusManager.instance.primaryFocus?.debugLabel ?? '',
      'mode': _session.shownMode.value ?? '',
      'done': _control.done,
      'error': _control.error,
      ...interactiveSnapshot(
        connected ? _session.store.status : null,
        tasks: tasksSource?.call() ?? const [],
        log: logSource?.call() ?? const [],
        notice: _session.notices.current?.message ?? '',
      ),
    });
    if (!force && state == _written) return;
    // seq and ms lead, so the state itself compares equal from one write to the next.
    final head = '{"seq":${++_seq},"ms":${DateTime.now().millisecondsSinceEpoch},';
    try {
      File(_path).writeAsStringSync('$head${state.substring(1)}\n');
      _written = state;
      _unwritten = false;
    } on FileSystemException {
      _unwritten = true; // the next poll tries again; a path never writable times the runner out
    }
  }
}
