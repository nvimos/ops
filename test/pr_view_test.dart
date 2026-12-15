// The Pull request view with data: every tooltip of its layouts and states has its bubble in the
// semantics tree.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/pr.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/file_tree.dart';
import 'package:nvimos_poc/ui/merge/merge_rows.dart' show MergeBarButton;
import 'package:nvimos_poc/ui/pr_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/tooltip_semantics.dart';
import 'support/view_backend.dart';

/// A backend that also has the sides of the conflicted file for the merge view.
class _MergeBackend extends ViewBackend {
  _MergeBackend({super.conflicting});

  @override
  Future<MergeSides> mergeSides(String path, String file) async => const MergeSides(
    base: 'total = base\n',
    ours: 'total = net\n',
    theirs: 'total = gross\n',
    result: '<<<<<<< ours\ntotal = net\n=======\ntotal = gross\n>>>>>>> theirs\n',
  );
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 20));
  }
}

Future<PrState> _show(WidgetTester t, ViewBackend backend) async {
  final s = Session()
    ..backend = backend
    ..repo = RepoInfo({'cwd': '/webshop', 'root': '/webshop', 'head': 'main'});
  final pr = PrState(s);
  addTearDown(s.dispose);
  addTearDown(pr.dispose);
  await t.binding.setSurfaceSize(const Size(1400, 900));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: Scaffold(body: PrView(state: pr)))));
  await _settle(t);
  expect((pr.commits.length, pr.diff?.files.length), (2, 3));
  return pr;
}

void main() {
  testWidgets('tooltips: unified, side by side and narrowed to a commit', (t) async {
    final pr = await _show(t, ViewBackend());
    await expectTooltipsInSemantics(t);

    pr.toggleLayout();
    await _settle(t);
    expect(pr.layout, DiffLayout.sideBySide);
    await expectTooltipsInSemantics(t);

    pr.clickCommit(0);
    await _settle(t);
    expect(pr.narrowed, isNotNull);
    await expectTooltipsInSemantics(t);
  });

  testWidgets('tooltips: the head picker with its list open', (t) async {
    final pr = await _show(t, ViewBackend());
    pr.openHead.value++;
    await _settle(t);
    expect(find.byTooltip('totals: already merged into base'), findsOneWidget);
    await expectTooltipsInSemantics(t);
  });

  testWidgets('tooltips: conflicting files, then the merge view of the open conflict', (t) async {
    final pr = await _show(t, ViewBackend(conflicting: ['lib/cart.dart', 'lib/tax.dart']));
    // in the file list with the rest, each with a red mark beside its name
    expect(find.text('cart.dart'), findsOneWidget);
    expect(find.text('tax.dart'), findsOneWidget);
    expect(find.byType(ConflictMark), findsNWidgets(2));
    final mark = t.widget<Icon>(find.descendant(of: find.byType(ConflictMark).first, matching: find.byType(Icon)));
    expect(mark.color, C.red);
    await expectTooltipsInSemantics(t);

    await pr.conflicts.merge(pr.base!, pr.head!);
    await _settle(t);
    expect((pr.layout, pr.conflicts.current?.hunks.length), (DiffLayout.conflict, 1));
    await expectTooltipsInSemantics(t);
  });

  testWidgets('tooltips: a conflict check that failed', (t) async {
    await _show(t, ViewBackend(preflightError: 'no merge base'));
    expect(find.byType(ConflictCheckFailed), findsOneWidget);
    await expectTooltipsInSemantics(t);
  });

  testWidgets('merge view: zb toggles base; Alt and Meta letters do not; AltGr types them', (t) async {
    final pr = await _show(t, _MergeBackend(conflicting: ['lib/cart.dart']));
    await pr.conflicts.merge(pr.base!, pr.head!);
    await _settle(t);
    final focus = FocusManager.instance.rootScope.descendants.firstWhere((n) => n.debugLabel == 'merge view');
    focus.requestFocus();
    await _settle(t);
    Future<void> press(LogicalKeyboardKey key, String ch, {List<LogicalKeyboardKey> mods = const []}) async {
      for (final m in mods) {
        await t.sendKeyDownEvent(m);
      }
      await t.sendKeyEvent(key, character: ch);
      for (final m in mods.reversed) {
        await t.sendKeyUpEvent(m);
      }
      await _settle(t);
    }

    expect(find.widgetWithText(MergeBarButton, 'base'), findsOneWidget);
    await press(LogicalKeyboardKey.keyZ, 'z');
    await press(LogicalKeyboardKey.keyB, 'b');
    expect(find.widgetWithText(MergeBarButton, 'hide base'), findsOneWidget, reason: 'plain zb shows the base column');
    await press(LogicalKeyboardKey.keyZ, 'z', mods: [LogicalKeyboardKey.altLeft]);
    await press(LogicalKeyboardKey.keyB, 'b', mods: [LogicalKeyboardKey.altLeft]);
    await press(LogicalKeyboardKey.keyZ, 'z', mods: [LogicalKeyboardKey.metaLeft]);
    await press(LogicalKeyboardKey.keyB, 'b', mods: [LogicalKeyboardKey.metaLeft]);
    expect(find.widgetWithText(MergeBarButton, 'hide base'), findsOneWidget, reason: 'Alt and Meta zb are not the plain command');
    await press(LogicalKeyboardKey.keyZ, 'z', mods: [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.altRight]);
    await press(LogicalKeyboardKey.keyB, 'b', mods: [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.altRight]);
    expect(find.widgetWithText(MergeBarButton, 'base'), findsOneWidget, reason: 'Ctrl+Alt is AltGr: typing zb runs the sequence');
  });
}
