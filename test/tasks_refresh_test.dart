import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/workspace.dart';
import 'package:nvimos_poc/ui/tasks/tasks_nav.dart';
import 'package:nvimos_poc/ui/tasks/tasks_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'session_test.dart' show until;
import 'support/temp_dirs.dart';
import 'support/tooltip_semantics.dart';
import 'workspace_test.dart' show planRepo;

/// The Tasks mode on a local planning repo; the workspace loaded in real time.
Future<(Workspace, GlobalKey<TasksViewState>)> show(WidgetTester t) async {
  Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_appdata_')).path;
  addTearDown(() => Prefs.baseOverride = null);
  final (s, ws) = (await t.runAsync(() async {
    final repo = await planRepo();
    final s = Session();
    await s.openFolder(repo.path);
    final ws = Workspace(s);
    await until(() => ws.loaded && !ws.loading);
    return (s, ws);
  }))!;
  addTearDown(() => t.runAsync(() async {
    ws.dispose();
    await s.disconnect();
    s.dispose();
  }));
  final key = GlobalKey<TasksViewState>();
  await t.binding.setSurfaceSize(const Size(1400, 900));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    SessionScope(
      session: s,
      child: MaterialApp(theme: buildTheme(), home: Scaffold(body: TasksView(key: key, ws: ws))),
    ),
  );
  await t.pump();
  return (ws, key);
}

final refreshButton = find.descendant(of: find.byType(ProjectHeader), matching: find.byIcon(Icons.refresh));

/// The refresh by hand (OpenSpec change ops-tasks-incremental-reload): every planning file read
/// again. The load a tap or a key starts runs real I/O on the test clock, where it never finishes
/// (see CLAUDE.md), so the tests check that a full load started; the load itself is covered by
/// `workspace_reload_test.dart`.
void main() {
  testWidgets('the button by the project name reads every planning file again', (t) async {
    final (ws, _) = await show(t);
    expect(refreshButton, findsOneWidget);
    expect(find.byTooltip('Read every planning file again (r)'), findsOneWidget);
    final region = t.widget<MouseRegion>(find.ancestor(of: refreshButton, matching: find.byType(MouseRegion)).first);
    expect(region.cursor, SystemMouseCursors.click);
    await expectTooltipsInSemantics(t);

    expect(ws.loading, isFalse);
    await t.tap(refreshButton);
    expect(ws.loading, isTrue, reason: 'a full load started');
  });

  testWidgets('r in the Tasks mode reads every planning file again', (t) async {
    final (ws, key) = await show(t);
    key.currentState!.focus.requestFocus();
    await t.pump();
    expect(ws.loading, isFalse);
    await t.sendKeyEvent(LogicalKeyboardKey.keyR, character: 'r');
    expect(ws.loading, isTrue, reason: 'a full load started');
  });
}
