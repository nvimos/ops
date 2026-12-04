// The commit message as a dialog from any mode (TASK-209): Ctrl+Shift+C, one draft shared with the
// Changes field, Accept / Hide / Cancel, and X, Esc or a click outside keeping the text.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/commit_draft_dialog.dart';
import 'package:nvimos_poc/ui/mode_rail.dart' show Mode, ModeRail;
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/theme.dart';
import 'package:nvimos_poc/ui/widgets.dart' show SmallButton;

import 'support/tooltip_semantics.dart';
import 'support/view_backend.dart';

class _CommitBackend extends ViewBackend {
  _CommitBackend({this.fail = false});

  final bool fail;
  final committed = <String>[];

  @override
  Future<String> commit(String message) async {
    if (fail) throw StateError('hook rejected it');
    committed.add(message);
    return 'abc1234';
  }
}

Future<Session> _show(WidgetTester t, _CommitBackend b) async {
  final s = Session()
    ..backend = b
    ..repo = RepoInfo({'cwd': '/webshop', 'root': '/webshop', 'head': 'main'});
  addTearDown(s.dispose);
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(2000, 1000);
  addTearDown(t.view.reset);
  await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
  await t.pump(const Duration(milliseconds: 100));
  return s;
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 30));
  }
}

Future<void> _open(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.keyC);
  await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _settle(t);
}

Finder get _dialog => find.byType(CommitDraftDialog);
Finder get _field => find.descendant(of: _dialog, matching: find.byType(TextField));

void main() {
  testWidgets('the key opens it from a mode other than Changes, about 90 x 6, with tooltips', (t) async {
    final s = await _show(t, _CommitBackend());
    t.widget<ModeRail>(find.byType(ModeRail)).onSelect(Mode.history);
    await _settle(t);
    await _open(t);
    expect(_dialog, findsOneWidget);
    final box = t.getSize(_field);
    final chars = (TextPainter(text: TextSpan(text: 'M' * 90, style: T.code), textDirection: TextDirection.ltr)..layout());
    expect(box.width, closeTo(chars.width + 28, 1), reason: '90 characters of the code font');
    expect(box.height, closeTo(6 * T.code.fontSize! * T.code.height! + 28, 8), reason: '6 lines');
    for (final tip in ['Close and throw the text away', 'Close, the text is here again next time', 'Drag to resize']) {
      expect(find.byTooltip(tip), findsOneWidget);
    }
    await expectTooltipsInSemantics(t);
    expect(s.commitDraft.isBlank, isTrue);
  });

  testWidgets('Hide, the X, Esc and a click outside keep the text; Cancel clears it', (t) async {
    final s = await _show(t, _CommitBackend());
    await _open(t);
    await t.enterText(_field, 'tax: round up');
    expect(s.commitDraft.text.text, 'tax: round up');

    Future<void> closeBy(Future<void> Function() how) async {
      await how();
      await _settle(t);
      expect(_dialog, findsNothing);
      expect(s.commitDraft.text.text, 'tax: round up');
      await _open(t);
      expect(_dialog, findsOneWidget);
      expect(t.widget<TextField>(_field).controller!.text, 'tax: round up', reason: 'the text is there again');
    }

    await closeBy(() => t.tap(find.text('Hide')));
    await closeBy(() => t.tap(find.byKey(const ValueKey('commit-dialog-x'))));
    await closeBy(() => t.sendKeyEvent(LogicalKeyboardKey.escape));
    await closeBy(() => t.tapAt(const Offset(5, 5)));

    await t.tap(find.text('Cancel'));
    await _settle(t);
    expect(_dialog, findsNothing);
    expect(s.commitDraft.text.text, isEmpty);
  });

  testWidgets('Accept commits with the draft and clears it; a failure keeps it', (t) async {
    final b = _CommitBackend();
    final s = await _show(t, b);
    await _open(t);
    expect(t.widget<SmallButton>(find.widgetWithText(SmallButton, 'Accept')).onPressed, isNull, reason: 'no text yet');
    await t.enterText(_field, 'tax: round up');
    await t.pump();
    await t.tap(find.text('Accept'));
    await _settle(t);
    expect(_dialog, findsNothing);
    expect(b.committed, ['tax: round up']);
    expect(s.commitDraft.text.text, isEmpty);

    final bad = _CommitBackend(fail: true);
    final s2 = await _show(t, bad);
    await _open(t);
    await t.enterText(_field, 'will fail');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _settle(t);
    expect(_dialog, findsNothing);
    expect(s2.commitDraft.text.text, 'will fail');
    expect(find.textContaining('hook rejected it'), findsWidgets);
  });

  testWidgets('the corner resizes the text area, anchored to the pointer, and the size is kept', (t) async {
    final s = await _show(t, _CommitBackend());
    await _open(t);
    final before = t.getSize(_field);
    final grip = find.byKey(const ValueKey('commit-dialog-grip'));
    final g = await t.startGesture(t.getCenter(grip));
    await g.moveBy(const Offset(40, 0));
    await g.moveBy(const Offset(20, 30));
    await g.up();
    await _settle(t);
    final after = t.getSize(_field);
    expect(after.width - before.width, closeTo(60, 1));
    expect(after.height - before.height, closeTo(30, 1));
    expect(s.commitDraft.savedSize, isNotNull);
    expect(s.commitDraft.savedSize!.width, closeTo(after.width, 1));
  });
}
