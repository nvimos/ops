import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../state/interactive_control.dart';
import '../state/session.dart';

/// When `OPS_INTERACTIVE=1`, force the semantics bridge (so UIA can see more than FLUTTERVIEW),
/// write focus + shown mode to a status file for `make test-interactive`, and take its commands.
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

  /// The last status did not reach the file (the runner or a scanner had it open): write again.
  bool _unwritten = false;

  static InteractiveProbe? _instance;

  /// Set by the shell: how to put the window back to its starting state. Unused without a probe.
  static InteractiveReset? resetHandler;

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
    FocusManager.instance.addListener(probe._write);
    session.shownMode.addListener(probe._write);
    Timer.periodic(_pollEvery, probe._poll);
    probe._write();
  }

  Future<void> _poll(Timer _) async {
    if (await _control.poll() || _unwritten) _write();
  }

  void _write() {
    final focus = FocusManager.instance.primaryFocus?.debugLabel ?? '';
    final mode = _session.shownMode.value ?? '';
    final body = jsonEncode({
      'focus': focus,
      'mode': mode,
      'seq': ++_seq,
      'done': _control.done,
      'error': _control.error,
      'ms': DateTime.now().millisecondsSinceEpoch,
    });
    try {
      File(_path).writeAsStringSync('$body\n');
      _unwritten = false;
    } on FileSystemException {
      _unwritten = true; // the next poll tries again; a path never writable times the runner out
    }
  }
}
