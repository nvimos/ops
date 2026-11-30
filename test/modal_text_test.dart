// The rule for modals (PLAN.md, General requirements): the title and the text are selectable in one
// drag, the buttons are not part of it and keep the pointing hand, Esc closes.
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/preview_links.dart';
import 'package:nvimos_poc/ui/commit_message_dialog.dart';
import 'package:nvimos_poc/ui/debug_bar.dart';
import 'package:nvimos_poc/ui/link_dialog.dart';
import 'package:nvimos_poc/ui/tasks/dialogs.dart';
import 'package:nvimos_poc/ui/tasks/milestone_menu.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/tooltip_semantics.dart';

/// Opens [dialog], then checks: select all and copy gives [texts] and none of [buttons], every
/// button shows the pointing hand, the tooltips are in the semantics tree, and Esc closes.
Future<void> expectSelectableModal(
  WidgetTester t,
  Widget dialog, {
  required List<String> texts,
  required List<String> buttons,
}) async {
  final copied = <String>[];
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
    return null;
  });
  addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  await t.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<void>(context: context, builder: (_) => dialog),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  await expectTooltipsInSemantics(t);

  final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  for (final b in buttons) {
    await mouse.moveTo(t.getCenter(find.text(b)));
    await t.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.click,
      reason: 'the pointer over $b',
    );
  }
  await mouse.removePointer();

  t.state<SelectableRegionState>(find.byType(SelectableRegion)).selectAll();
  await t.pump();
  Actions.invoke(t.element(find.text(texts.first)), CopySelectionTextIntent.copy); // what Ctrl+C does
  await t.pump();
  expect(copied, hasLength(1));
  for (final text in texts) {
    expect(copied.single, contains(text));
  }
  for (final b in buttons.where((b) => !texts.any((text) => text.contains(b)))) {
    expect(copied.single, isNot(contains(b)));
  }

  await t.sendKeyEvent(LogicalKeyboardKey.escape);
  await t.pumpAndSettle();
  expect(find.byType(dialog.runtimeType), findsNothing);
}

void main() {
  testWidgets('archive: the shared question modal', (t) async {
    await expectSelectableModal(
      t,
      const ArchiveDialog(lines: ['2 requirements move into the spec', 'the folder moves to the archive']),
      texts: ['Archive this change?', '2 requirements move into the spec', 'the folder moves to the archive'],
      buttons: ['Cancel', 'Archive'],
    );
  });

  testWidgets('new task', (t) async {
    await expectSelectableModal(
      t,
      const NewTaskDialog(statuses: ['To Do', 'Done']),
      texts: ['New task'],
      buttons: ['Create task', 'To Do'],
    );
  });

  testWidgets('new change', (t) async {
    await expectSelectableModal(
      t,
      const NewChangeDialog(),
      texts: ['New change', 'Describe it in a sentence.'],
      buttons: ['Cancel', 'Draft with an agent'],
    );
  });

  testWidgets('new milestone', (t) async {
    await expectSelectableModal(t, const MilestoneNameDialog(), texts: ['New milestone'], buttons: ['Cancel', 'Plan']);
  });

  testWidgets('commit message', (t) async {
    await expectSelectableModal(
      t,
      const CommitMessageDialog(message: 'a', template: '# b'),
      texts: ['Commit message'],
      buttons: ['Cancel', 'Use message  (Ctrl+Enter)'],
    );
  });

  testWidgets('a link that is not opened', (t) async {
    await expectSelectableModal(
      t,
      const RefusedLinkDialog(link: TextLink('smb://server/share', 'smb: links are not opened.')),
      texts: ['Link not opened', 'smb: links are not opened.', 'smb://server/share'],
      buttons: ['Close', 'Copy'],
    );
  });

  testWidgets('focus path', (t) async {
    final focus = FocusNode(debugLabel: 'shell');
    addTearDown(focus.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => TextButton(onPressed: () => showFocusPath(context, focus), child: const Text('open')),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await expectTooltipsInSemantics(t);
    expect(find.descendant(of: find.byType(SelectionArea), matching: find.text('Focus path')), findsOneWidget);
    expect(find.descendant(of: find.byType(SelectionArea), matching: find.text('shell')), findsOneWidget);
  });
}
