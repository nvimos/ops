import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/add_ignore.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/add_ignore_view.dart';
import 'package:nvimos_poc/ui/preview_pane.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'add_ignore_preview_speed_test.dart' show settle, unmount;
import 'support/temp_dirs.dart';

/// Page Up / Page Down in Add and Ignore's file preview (TASK-254, the user's finding of
/// 2026-12-04: the preview did not page like the lists and the diff).
void main() {
  late Session session;
  late AddIgnoreState state;

  Future<void> mount(WidgetTester t, {required String name, required String text}) async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_aipage_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    final root = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_aipage_repo_'));
    await t.runAsync(() async {
      await File('${root.path}/$name').writeAsString(text);
      await File('${root.path}/other.txt').writeAsString('other\n');
    });
    session = Session();
    session.repo = RepoInfo({'cwd': root.path, 'root': root.path});
    session.prefs.setText(Settings.sideViewKey, 'preview');
    session.store.status = Status({
      'branch': 'main',
      'files': [
        for (final p in [name, 'other.txt'])
          {'path': p, 'index': '?', 'worktree': '?', 'unstaged': true, 'untracked': true},
      ],
    });
    state = AddIgnoreState(session);
    addTearDown(() {
      state.dispose();
      session.dispose();
    });
    await t.binding.setSurfaceSize(const Size(1400, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(SessionScope(
      session: session,
      child: MaterialApp(theme: buildTheme(), home: Scaffold(body: AddIgnoreView(state: state))),
    ));
    t.state<AddIgnoreViewState>(find.byType(AddIgnoreView)).focus.requestFocus();
    await settle(t);
  }

  Finder scrollable() => find.descendant(of: find.byType(PreviewPane), matching: find.byType(Scrollable)).first;

  /// The raw lines wholly inside the preview's view, by their number.
  List<int> fullLines(WidgetTester t) {
    final view = t.getRect(scrollable());
    return [
      for (final e in find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Line').evaluate())
        if (t.getRect(find.byElementPredicate((x) => x == e)) case final r
            when r.top >= view.top - .5 && r.bottom <= view.bottom + .5)
          (e.widget as dynamic).number as int,
    ]..sort();
  }

  String lines(int n) => [for (var i = 1; i <= n; i++) 'line $i'].join('\n');

  testWidgets('a click in the preview gives it the keys; Page Down keeps the last line seen on screen', (t) async {
    await mount(t, name: 'long.txt', text: lines(400));
    expect(find.text('line 1'), findsOneWidget);
    final cursor = state.cursor;

    await t.tap(find.text('line 3'));
    await t.pump();
    final before = fullLines(t);
    await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await t.pump();
    expect(state.cursor, cursor, reason: 'the keys are the preview\'s: the list cursor stays');
    final after = fullLines(t);
    expect(after.first, inInclusiveRange(before.last, before.last + 1),
        reason: 'the last line seen is at the top (or just above it, cut by the edge)');
    final p = t.state<ScrollableState>(scrollable()).position;
    expect(p.pixels, closeTo(p.viewportDimension - PreviewPane.lineHeight, .01),
        reason: 'a view less one line of the preview\'s own height');

    await t.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await t.pump();
    expect(fullLines(t), before, reason: 'Page Up goes back to where it was');
    await unmount(t);
  });

  testWidgets('from the list, Right then Page Down pages the preview, not the list', (t) async {
    await mount(t, name: 'long.txt', text: lines(400));
    final cursor = state.cursor;
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    final before = fullLines(t);
    await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await t.pump();
    expect(state.cursor, cursor);
    expect(fullLines(t).first, inInclusiveRange(before.last, before.last + 1));
    await unmount(t);
  });

  testWidgets('a rendered markdown file pages by a view less about one line', (t) async {
    await mount(t, name: 'long.md', text: [for (var i = 1; i <= 300; i++) 'Paragraph $i of the document.\n'].join('\n'));
    final p = t.state<ScrollableState>(scrollable()).position;
    expect(p.maxScrollExtent, greaterThan(p.viewportDimension), reason: 'long enough to page');
    await t.tap(find.textContaining('Paragraph 2 of'));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await t.pump();
    expect(p.pixels, lessThan(p.viewportDimension), reason: 'less than a whole view');
    expect(p.pixels, greaterThan(p.viewportDimension - 40), reason: 'a view less about one line');
    await unmount(t);
  });
}
