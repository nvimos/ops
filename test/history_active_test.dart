import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/history.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/history_view.dart';
import 'package:nvimos_poc/ui/mode_rail.dart' show Mode, RailState;
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/view_backend.dart';

Session connected({Prefs? prefs}) => Session(port: 1, prefs: prefs ?? Prefs.memory())
  ..conn = Conn.connected
  ..backend = ViewBackend()
  ..repo = RepoInfo({'cwd': '/repo', 'root': '/repo'});

HistoryState historyState(WidgetTester t) => t.widget<HistoryView>(find.byType(HistoryView, skipOffstage: false)).state;

Future<void> alt(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await t.sendKeyEvent(key);
  await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await t.pump();
}

void main() {
  testWidgets('the shell tells History when it is shown and when it is hidden', (t) async {
    final s = connected();
    addTearDown(s.dispose);
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await t.pump();
    final h = historyState(t);
    expect(h.isActive, isFalse, reason: 'the app starts in Pull request');

    await alt(t, LogicalKeyboardKey.digit4); // History is the fourth mode
    expect(h.isActive, isTrue);
    await alt(t, LogicalKeyboardKey.digit1);
    expect(h.isActive, isFalse);
    await alt(t, LogicalKeyboardKey.digit4);
    expect(h.isActive, isTrue);
    await alt(t, LogicalKeyboardKey.digit5);
    expect(h.isActive, isFalse);
  });

  testWidgets('the mode the app starts in counts: History first means active at once', (t) async {
    final prefs = Prefs.memory()
      ..setStrings(RailState.hiddenKey, [for (final m in Mode.values) if (m != Mode.history && m != Mode.help) m.name]);
    final s = connected(prefs: prefs);
    addTearDown(s.dispose);
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await t.pump();
    expect(historyState(t).isActive, isTrue);
  });
}
