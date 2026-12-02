// TASK-247: a mode switch (Alt+[ / Alt+], Alt+1..9, a rail click, the wheel) gives the keyboard to
// the mode shown, never the rail, and a mode switched back to gets the element it had when it was left.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/mode_rail.dart' show Mode, ModeRail;
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'pr_task_jump_test.dart' show FakeBackend;
import 'shell_modes_test.dart' show alt;
import 'support/temp_dirs.dart';
import 'support/view_backend.dart';

void main() {
  Mode mode(WidgetTester t) => t.widget<ModeRail>(find.byType(ModeRail)).mode;

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  FocusNode node(String label) =>
      FocusManager.instance.rootScope.descendants.firstWhere((n) => n.debugLabel == label);

  String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

  Future<Session> mount(WidgetTester t, Mode m) async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_mode_focus_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    final s = Session(port: 1)
      ..backend = m == Mode.tasks ? FakeBackend({}) : ViewBackend()
      ..conn = Conn.connected;
    await t.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await settle(t);
    t.widget<ModeRail>(find.byType(ModeRail)).onSelect(m);
    await settle(t);
    return s;
  }

  Future<void> unmount(WidgetTester t, Session s) async {
    await t.pumpWidget(const SizedBox());
    s.dispose();
    await t.pump(const Duration(seconds: 2));
  }

  // an element that is not the mode's default, so coming back to it is memory, not the fallback
  for (final (m, element) in [
    (Mode.changes, 'commit message'),
    (Mode.addIgnore, 'add and ignore filter'),
    (Mode.history, 'history search'),
    (Mode.tasks, 'tasks filter'),
    (Mode.repos, 'dirs'),
  ]) {
    testWidgets('$m: Alt+] goes into the next mode, Alt+[ back to $element', (t) async {
      final s = await mount(t, m);
      node(element).requestFocus();
      await settle(t);

      await alt(t, LogicalKeyboardKey.bracketRight);
      await settle(t);
      expect(mode(t), isNot(m));
      expect(focused(), isNot('rail'), reason: 'the keyboard is in the mode shown');
      expect(focused(), isNotNull);

      await alt(t, LogicalKeyboardKey.bracketLeft);
      await settle(t);
      expect((mode(t), focused()), (m, element));
      await unmount(t, s);
    });
  }

  testWidgets('Alt+N and a rail click remember too; the rail is never kept as the place', (t) async {
    final s = await mount(t, Mode.addIgnore);
    node('add and ignore filter').requestFocus();
    await settle(t);
    await alt(t, LogicalKeyboardKey.digit2); // Changes
    await settle(t);
    expect((mode(t), focused()), (Mode.changes, 'changes'), reason: 'first visit: the mode\'s own pane');
    t.widget<ModeRail>(find.byType(ModeRail)).onSelect(Mode.addIgnore);
    await settle(t);
    expect((mode(t), focused()), (Mode.addIgnore, 'add and ignore filter'));
    await alt(t, LogicalKeyboardKey.digit2);
    await settle(t);
    node('rail').requestFocus(); // Tab to the rail, then Alt+3: the rail is not Changes' place
    await alt(t, LogicalKeyboardKey.digit3);
    await settle(t);
    await alt(t, LogicalKeyboardKey.digit2);
    await settle(t);
    expect((mode(t), focused()), (Mode.changes, 'changes'));
    await unmount(t, s);
  });
}
