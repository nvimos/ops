// The Pull request view with data: every tooltip of its layouts and states has its bubble in the
// semantics tree.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/pr.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/file_tree.dart';
import 'package:nvimos_poc/ui/pr_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/tooltip_semantics.dart';
import 'support/view_backend.dart';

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
}
