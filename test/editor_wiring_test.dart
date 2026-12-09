// TASK-160: a click on a diff line and `o` on a task reach the editor with the file and the line.
// The editor is a stand-in that records; what it then starts is local_editor_open_test's.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/changes_view.dart';
import 'package:nvimos_poc/ui/pr_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'deadlines_view_test.dart' show close, navItem, open, taskFile;
import 'support/view_backend.dart';

class _Editor implements EditorSession {
  final calls = <String>[];

  @override
  Future<void> open(String path, int line) async => calls.add('open $path:$line');

  @override
  Future<void> show(String rev, String path, int line) async => calls.add('show $rev $path:$line');

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<_Editor> _mount(WidgetTester t, Widget view) async {
  final editor = _Editor();
  final s = Session(prefs: Prefs.memory())
    ..backend = ViewBackend()
    ..conn = Conn.connected
    ..editor = editor;
  addTearDown(s.dispose);
  await t.binding.setSurfaceSize(const Size(1400, 900));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: Scaffold(body: view))));
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  return editor;
}

Future<void> _click(WidgetTester t, String text) async {
  await t.tap(find.textContaining(text, findRichText: true).first);
  await t.pump(const Duration(milliseconds: 400));
}

Future<void> _unmount(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 2));
}

void main() {
  testWidgets('Changes: a click on a diff line opens the file at that line', (t) async {
    final editor = await _mount(t, const ChangesView());
    await _click(t, 'fresh();');
    expect(editor.calls.single, matches(r'^open lib/\w+\.dart:2$'));
    await _unmount(t);
  });

  testWidgets('Pull request: a click on a deleted line shows the old file at its revision', (t) async {
    final editor = await _mount(t, const PrView());
    await _click(t, 'old();');
    expect(editor.calls.single, 'show b45e1 lib/cart.dart:2');
    await _unmount(t);
  });

  testWidgets('Tasks: o opens the selected task file in the editor', (t) async {
    final o = await open(t, {'backlog/tasks/task-1 - one.md': taskFile(1, 'one')});
    final editor = _Editor();
    o.session.editor = editor;
    await t.tap(navItem('All tasks'));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('one').first);
    await t.pump(const Duration(milliseconds: 300));
    await t.sendKeyEvent(LogicalKeyboardKey.keyO, character: 'o');
    await t.pump(const Duration(milliseconds: 300));
    expect(editor.calls.single, contains('task-1 - one.md:'));
    await close(t, o);
  });
}
