import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/repo_backend.dart' show CheckoutHow;
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/ui/checkout_dialog.dart';

import 'support/tooltip_semantics.dart';

void main() {
  final files = [
    StatusFile({'path': 'src/a.txt', 'index': ' ', 'worktree': 'M', 'unstaged': true}),
  ];

  Future<List<CheckoutHow?>> open(WidgetTester tester, {List<String>? overwritten = const []}) async {
    final answers = <CheckoutHow?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                answers.add(await askCheckout(context, branch: 'other', files: files, overwritten: overwritten)),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 400));
    return answers;
  }

  testWidgets('lists the files; Enter and Space press Cancel, never the discard', (tester) async {
    final answers = await open(tester);
    expect(find.text('src/a.txt'), findsOneWidget);
    expect(find.text('Stash and checkout'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 400));
    expect(answers, [null]);

    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump(const Duration(milliseconds: 400));
    expect(answers, [null, null]);
  });

  testWidgets('every button has a tooltip, its bubble in the semantics tree', (tester) async {
    await open(tester);
    for (final label in ['Cancel', 'Stash and checkout', 'Checkout and discard']) {
      expect(find.ancestor(of: find.text(label), matching: find.byType(Tooltip)), findsOneWidget, reason: label);
    }
    await expectTooltipsInSemantics(tester);
  });

  testWidgets('lists the untracked files a discard overwrites, or says it cannot', (tester) async {
    await open(tester, overwritten: ['notes.txt']);
    expect(find.textContaining('1 untracked file that other has too: discarding overwrites it'), findsOneWidget);
    expect(find.text('notes.txt'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpWidget(const SizedBox());

    await open(tester, overwritten: null);
    expect(find.textContaining('Could not check which untracked files'), findsOneWidget);
  });

  testWidgets('the other buttons answer stash and force', (tester) async {
    final answers = await open(tester);
    await tester.tap(find.text('Stash and checkout'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Checkout and discard'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(answers, [CheckoutHow.stash, CheckoutHow.force]);
  });
}
