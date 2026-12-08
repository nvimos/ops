// The soft reset between interactive cases: from another mode, with a dialog open, a back trail and
// the head picker remembered as Pull request's focus, the window is on Pull request with the shell's
// keyboard and nothing to go back to.
import 'dart:io';

import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/interactive_probe.dart';
import 'package:nvimos_poc/ui/mode_rail.dart' show Mode, ModeRail;
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'shell_modes_test.dart' show alt;
import 'support/temp_dirs.dart';
import 'support/view_backend.dart';

void main() {
  Mode mode(WidgetTester t) => t.widget<ModeRail>(find.byType(ModeRail)).mode;

  String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> reset(WidgetTester t) async {
    final done = InteractiveProbe.resetHandler!();
    await settle(t);
    expect(await done, isTrue);
    await t.pump(const Duration(milliseconds: 300)); // a dialog it closed fades out
    await t.pump();
  }

  Future<void> focusHeadPicker(WidgetTester t) async {
    FocusManager.instance.rootScope.descendants.firstWhere((n) => n.debugLabel == 'head picker').requestFocus();
    await settle(t);
    expect(focused(), 'head picker');
  }

  testWidgets('reset: no dialog, Pull request, the shell has the keys, no way back', (t) async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_shell_reset_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    final s = Session(port: 1)
      ..backend = ViewBackend()
      ..conn = Conn.connected;
    await t.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await settle(t);

    // leaving Pull request remembers the head picker: the reset must forget that
    await focusHeadPicker(t);
    t.widget<ModeRail>(find.byType(ModeRail)).onSelect(Mode.changes);
    await settle(t);
    await alt(t, LogicalKeyboardKey.digit3);
    await settle(t);
    showDialog<void>(context: t.element(find.byType(Shell)), builder: (_) => const AlertDialog(title: Text('open')));
    await settle(t);

    await reset(t);
    expect(find.text('open'), findsNothing);
    expect((mode(t), focused()), (Mode.pullRequest, 'shell'));

    await t.tapAt(const Offset(700, 450), buttons: kBackMouseButton);
    await settle(t);
    expect(mode(t), Mode.pullRequest, reason: 'the back trail is empty');

    // a second reset, on Pull request already, with a field holding the keys
    await focusHeadPicker(t);
    await reset(t);
    expect((mode(t), focused()), (Mode.pullRequest, 'shell'));

    await t.pumpWidget(const SizedBox());
    expect(InteractiveProbe.resetHandler, isNull);
    s.dispose();
    await t.pump(const Duration(seconds: 2));
  });
}
