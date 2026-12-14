// TASK-300: Changes, the rail and Pull request disable plain commands under Alt or Meta, while
// Ctrl+Alt (AltGr) counts as typing and still runs a character command.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/mode_rail.dart' show Mode, ModeRail;
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/temp_dirs.dart';
import 'support/view_backend.dart';

void main() {
  ModeRail rail(WidgetTester t) => t.widget<ModeRail>(find.byType(ModeRail));

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<Session> mount(WidgetTester t, Mode m) async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_modifier_keys_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    final s = Session(port: 1)
      ..backend = ViewBackend()
      ..repo = RepoInfo({'cwd': '/webshop', 'root': '/webshop', 'head': 'main'})
      ..conn = Conn.connected;
    addTearDown(s.dispose);
    await t.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await settle(t);
    rail(t).onSelect(m);
    await settle(t);
    return s;
  }

  Future<void> press(
    WidgetTester t,
    LogicalKeyboardKey key,
    String ch, {
    List<LogicalKeyboardKey> mods = const [],
  }) async {
    for (final m in mods) {
      await t.sendKeyDownEvent(m);
    }
    await t.sendKeyDownEvent(key, character: ch);
    await t.sendKeyUpEvent(key);
    for (final m in mods.reversed) {
      await t.sendKeyUpEvent(m);
    }
    await settle(t);
  }

  testWidgets('Changes: plain v toggles the layout; Alt and Meta v do not; AltGr v does', (t) async {
    final s = await mount(t, Mode.changes);
    final start = s.diffPrefs.layout;
    await press(t, LogicalKeyboardKey.keyV, 'v');
    expect(s.diffPrefs.layout, isNot(start), reason: 'plain v toggles the layout');

    final afterPlain = s.diffPrefs.layout;
    await press(t, LogicalKeyboardKey.keyV, 'v', mods: [LogicalKeyboardKey.altLeft]);
    await press(t, LogicalKeyboardKey.keyV, 'v', mods: [LogicalKeyboardKey.metaLeft]);
    expect(s.diffPrefs.layout, afterPlain, reason: 'Alt+V and Meta+V are not the plain v command');

    await press(t, LogicalKeyboardKey.keyV, 'v', mods: [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.altRight]);
    expect(s.diffPrefs.layout, isNot(afterPlain), reason: 'Ctrl+Alt is AltGr: it counts as typing');
  });

  testWidgets('rail: plain > expands; Alt and Meta > do not; AltGr > does', (t) async {
    await mount(t, Mode.changes);
    final railFocus = FocusManager.instance.rootScope.descendants.firstWhere((n) => n.debugLabel == 'rail');
    railFocus.requestFocus();
    await settle(t);
    expect(rail(t).expanded, isFalse);

    await press(t, LogicalKeyboardKey.period, '>');
    expect(rail(t).expanded, isTrue, reason: 'plain > expands the rail');
    await press(t, LogicalKeyboardKey.comma, '<');
    expect(rail(t).expanded, isFalse, reason: 'plain < collapses the rail');

    await press(t, LogicalKeyboardKey.period, '>', mods: [LogicalKeyboardKey.altLeft]);
    await press(t, LogicalKeyboardKey.period, '>', mods: [LogicalKeyboardKey.metaLeft]);
    expect(rail(t).expanded, isFalse, reason: 'Alt+> and Meta+> are not the plain > command');

    await press(t, LogicalKeyboardKey.period, '>', mods: [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.altRight]);
    expect(rail(t).expanded, isTrue, reason: 'Ctrl+Alt is AltGr: it counts as typing');
  });

  testWidgets('Pull request: plain v toggles the layout; Alt and Meta v do not; AltGr v does', (t) async {
    final s = await mount(t, Mode.pullRequest);
    final start = s.diffPrefs.layout;
    await press(t, LogicalKeyboardKey.keyV, 'v');
    expect(s.diffPrefs.layout, isNot(start), reason: 'plain v toggles the layout');

    final afterPlain = s.diffPrefs.layout;
    await press(t, LogicalKeyboardKey.keyV, 'v', mods: [LogicalKeyboardKey.altLeft]);
    await press(t, LogicalKeyboardKey.keyV, 'v', mods: [LogicalKeyboardKey.metaLeft]);
    expect(s.diffPrefs.layout, afterPlain, reason: 'Alt+V and Meta+V are not the plain v command');

    await press(t, LogicalKeyboardKey.keyV, 'v', mods: [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.altRight]);
    expect(s.diffPrefs.layout, isNot(afterPlain), reason: 'Ctrl+Alt is AltGr: it counts as typing');
  });
}
