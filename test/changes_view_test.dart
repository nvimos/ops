// The Changes view with data: every tooltip of its layouts and states has its bubble in the
// semantics tree.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/changes_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/tooltip_semantics.dart';
import 'support/view_backend.dart';

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 20));
  }
}

Future<(Session, GlobalKey<ChangesViewState>)> _show(WidgetTester t, ViewBackend backend) async {
  final s = Session()
    ..backend = backend
    ..repo = RepoInfo({'cwd': '/webshop', 'root': '/webshop', 'head': 'main'});
  addTearDown(s.dispose);
  await t.binding.setSurfaceSize(const Size(1400, 900));
  addTearDown(() => t.binding.setSurfaceSize(null));
  final key = GlobalKey<ChangesViewState>();
  final app = MaterialApp(theme: buildTheme(), home: Scaffold(body: ChangesView(key: key)));
  await t.pumpWidget(SessionScope(session: s, child: app));
  await s.store.refresh();
  await _settle(t);
  expect(find.byType(ConflictRow), findsOneWidget);
  expect(find.byType(ChangesDiff), findsOneWidget);
  return (s, key);
}

void main() {
  testWidgets('tooltips: unified and side by side, with a message in the commit box', (t) async {
    final (s, _) = await _show(t, ViewBackend());
    await t.enterText(find.descendant(of: find.byType(CommitBox), matching: find.byType(TextField)), 'tax: round up');
    await _settle(t);
    expect(find.byTooltip('Clear the message'), findsOneWidget);
    await expectTooltipsInSemantics(t);

    s.diffPrefs.toggleLayout();
    await _settle(t);
    expect(s.diffPrefs.layout, DiffLayout.sideBySide);
    await expectTooltipsInSemantics(t);
  });

  testWidgets('tooltips: a hovered file row shows its stage button', (t) async {
    await _show(t, ViewBackend());
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(t.getCenter(find.text('new.dart')));
    await _settle(t);
    expect(find.byTooltip('Stage current file'), findsWidgets);
    await expectTooltipsInSemantics(t);
  });

  testWidgets('tooltips: the branch switcher with its list open', (t) async {
    final (_, key) = await _show(t, ViewBackend());
    key.currentState!.openBranchSwitcher();
    await _settle(t);
    expect(find.byTooltip('Switch to totals'), findsOneWidget); // the switcher says what a click does
    await expectTooltipsInSemantics(t);
  });

  testWidgets('tooltips: the merge view of an open conflict', (t) async {
    final (s, _) = await _show(t, ViewBackend(conflicting: ['lib/tax.dart']));
    await s.conflicts.merge('main', 'invoices');
    await _settle(t);
    expect(s.diffPrefs.layout, DiffLayout.conflict);
    expect(s.conflicts.current?.hunks, hasLength(1));
    await expectTooltipsInSemantics(t);
  });
}
