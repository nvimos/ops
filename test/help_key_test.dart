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
import 'support/temp_dirs.dart';
import 'support/view_backend.dart';

/// `?` and `/` share a key: `?` is Help wherever `/` goes to a field, also in that field while it
/// is empty.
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

  /// Shift + the slash key, as a US layout sends `?`; returns whether the app used the key (an
  /// unused one goes on to the text field).
  Future<bool> question(WidgetTester t, [LogicalKeyboardKey key = LogicalKeyboardKey.slash]) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final used = await t.sendKeyDownEvent(key, character: '?');
    await t.sendKeyUpEvent(key);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await settle(t);
    return used;
  }

  Future<Session> mount(WidgetTester t, Mode m) async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_help_key_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    final s = Session(port: 1)
      ..backend = m == Mode.tasks ? FakeBackend({}) : ViewBackend() // Tasks needs planning files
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

  /// From [from]: `?` opens Help, `?` again comes back to the same element.
  Future<void> roundTrip(WidgetTester t, Mode m, String from) async {
    node(from).requestFocus();
    await settle(t);
    expect(await question(t), isTrue, reason: '$from: used by the app, not typed');
    expect(mode(t), Mode.help, reason: from);
    await question(t);
    expect((mode(t), focused()), (m, from));
  }

  for (final (m, list, field) in [
    (Mode.repos, 'dirs', 'dirs filter'),
    (Mode.addIgnore, 'add and ignore', 'add and ignore filter'),
    (Mode.tasks, 'tasks', 'tasks filter'),
    (Mode.history, 'history', 'history search'),
    (Mode.history, 'history', 'history path'),
  ]) {
    testWidgets('$field: ? from the list and from the empty field is Help; / is the field', (t) async {
      final s = await mount(t, m);
      await roundTrip(t, m, list);
      await roundTrip(t, m, field);

      final controller = t
          .widgetList<TextField>(find.byType(TextField, skipOffstage: false))
          .firstWhere((f) => f.focusNode?.debugLabel == field)
          .controller!;
      controller.text = 'why';
      node(field).requestFocus();
      await settle(t);
      expect(await question(t), isFalse, reason: 'a field with text types it');
      expect((mode(t), focused()), (m, field));

      if (field != 'history path') {
        controller.clear();
        node(list).requestFocus();
        await settle(t);
        await t.sendKeyEvent(LogicalKeyboardKey.slash);
        await settle(t);
        expect((mode(t), focused()), (m, field));
        // a layout where `/` is Shift+7: the character counts, not the key
        node(list).requestFocus();
        await settle(t);
        await t.sendKeyEvent(LogicalKeyboardKey.digit7, character: '/');
        await settle(t);
        expect((mode(t), focused()), (m, field));
      }
      await unmount(t, s);
    });
  }

  testWidgets('a layout with ? on another key opens Help from a list too', (t) async {
    final s = await mount(t, Mode.repos);
    node('dirs').requestFocus();
    await settle(t);
    await question(t, LogicalKeyboardKey.minus);
    expect(mode(t), Mode.help);
    await unmount(t, s);
  });

  testWidgets('the commit message types ?, empty or not', (t) async {
    final s = await mount(t, Mode.changes);
    node('commit message').requestFocus();
    await settle(t);
    expect(focused(), 'commit message');
    expect(await question(t), isFalse);
    expect((mode(t), focused()), (Mode.changes, 'commit message'));
    await unmount(t, s);
  });

  testWidgets('Help: ? in its empty search goes back, with text it types; / starts a new search', (t) async {
    final s = await mount(t, Mode.addIgnore);
    node('add and ignore').requestFocus();
    await settle(t);
    await question(t);
    node('help search').requestFocus();
    await settle(t);
    expect(await question(t), isTrue);
    expect((mode(t), focused()), (Mode.addIgnore, 'add and ignore'));

    await question(t);
    final search = t.widget<TextField>(find.byType(TextField)).controller!;
    search.text = 'tab';
    node('help search').requestFocus();
    await settle(t);
    expect(await question(t), isFalse);
    expect(mode(t), Mode.help);
    await t.sendKeyEvent(LogicalKeyboardKey.digit7, character: '/');
    await settle(t);
    expect(search.text, isEmpty);
    await unmount(t, s);
  });
}
