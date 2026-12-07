import 'dart:convert';
import 'dart:io';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../state/session.dart';

/// When `OPS_INTERACTIVE=1`, force the semantics bridge (so UIA can see more than FLUTTERVIEW)
/// and write focus + shown mode to a status file for `make test-interactive`.
///
/// Path: `OPS_INTERACTIVE_STATUS`, or `%TEMP%/nvimos-interactive-status.json`.
class InteractiveProbe {
  InteractiveProbe._(this._session, this._path);

  final Session _session;
  final String _path;

  static InteractiveProbe? _instance;

  /// No-op unless `OPS_INTERACTIVE=1`. Safe to call once from app start.
  static void install(Session session) {
    if (_instance != null) return;
    if (Platform.environment['OPS_INTERACTIVE'] != '1') return;
    SemanticsBinding.instance.ensureSemantics();
    final path = Platform.environment['OPS_INTERACTIVE_STATUS'] ??
        '${Directory.systemTemp.path}${Platform.pathSeparator}nvimos-interactive-status.json';
    final probe = InteractiveProbe._(session, path);
    _instance = probe;
    FocusManager.instance.addListener(probe._write);
    session.shownMode.addListener(probe._write);
    probe._write();
  }

  void _write() {
    final focus = FocusManager.instance.primaryFocus?.debugLabel ?? '';
    final mode = _session.shownMode.value ?? '';
    final body = jsonEncode({
      'focus': focus,
      'mode': mode,
      'ms': DateTime.now().millisecondsSinceEpoch,
    });
    try {
      File(_path).writeAsStringSync('$body\n');
    } on FileSystemException {
      // status path unwritable: interactive runner will time out on reads
    }
  }
}
