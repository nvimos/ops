import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/picker_focus.dart';
import 'package:nvimos_poc/ui/file_tree.dart';
import 'package:nvimos_poc/state/branch_picker.dart';
import 'package:nvimos_poc/ui/branch_picker.dart';
import 'package:nvimos_poc/ui/theme.dart';
import 'package:nvimos_poc/ui/widgets.dart';
import 'branch_picker_state_test.dart' show fakeRemotes;
import 'support/semantics_focus.dart';
import 'support/tooltip_semantics.dart';

void main() {
  testWidgets('the branch drop-down stays closed when the keys land in the picker; typing opens it', (t) async {
    final focus = PickerFocusNode();
    final picked = <String>[];
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: BranchPicker(
                label: 'base',
                value: 'main',
                names: const ['main', 'dev', 'feature/x'],
                focus: focus,
                onPick: picked.add,
              ),
            ),
          ),
        ),
      ),
    );
    focus.requestFocus(); // a key put the keyboard here
    await t.pump();
    expect(find.text('dev'), findsNothing);
    expect(find.text('feature/x'), findsNothing);

    await t.enterText(find.byType(TextField), 'e'); // typing: the list of matches opens
    await t.pump();
    expect(find.text('dev'), findsOneWidget);
    expect(find.text('feature/x'), findsOneWidget);
    expect(find.text('main'), findsNothing); // filtered
    await t.pump(const Duration(seconds: 1)); // let the auto-pick timer run out
    focus.dispose();
    await expectTooltipsInSemantics(t);
  });

  testWidgets('a click on the picker opens the list of all branches, another click closes it', (t) async {
    final focus = PickerFocusNode();
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: BranchPicker(
                label: 'base',
                value: 'main',
                names: const ['main', 'dev', 'feature/x'],
                focus: focus,
                onPick: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byType(TextField));
    await t.pump();
    expect(find.text('dev'), findsOneWidget); // every branch is listed
    expect(find.text('feature/x'), findsOneWidget);
    expect(find.text('main'), findsWidgets);

    await t.pump(const Duration(milliseconds: 600)); // not a double click
    await t.tap(find.byType(TextField));
    await t.pump();
    expect(find.text('dev'), findsNothing); // closed again
    focus.dispose();
  });

  testWidgets('entering a file tree from below selects the lowest visible file, not the last one', (t) async {
    final request = ValueNotifier<int>(0);
    final selected = <String>[];
    final files = [for (var i = 1; i <= 30; i++) TreeFile(path: 'f${i.toString().padLeft(2, '0')}.txt', status: 'modified')];
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SizedBox(
            height: 130, // room for about four rows
            child: FileTree(files: files, selected: null, onSelect: selected.add, selectBottom: request),
          ),
        ),
      ),
    );
    request.value++;
    await t.pump();
    await t.pump();
    expect(selected, ['f04.txt']); // 4 rows fit in 130 - 8 px of padding
    request.dispose();
  });

  testWidgets('with the list open, Down moves the highlight and Space picks the highlighted branch', (t) async {
    final focus = PickerFocusNode();
    final picked = <String>[];
    addTearDown(focus.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: BranchPicker(value: 'main', names: const ['main', 'dev', 'feature/x'], focus: focus, onPick: picked.add),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byType(TextField)); // opens the list of all branches
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // main -> dev
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // dev -> feature/x
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // stays on the last one
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(picked, ['feature/x']);
    expect(find.text('dev'), findsNothing); // the list closed with the pick
  });

  testWidgets('a branch already merged into base is struck through in the list, and says so', (t) async {
    final focus = PickerFocusNode();
    addTearDown(focus.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: BranchPicker(value: 'dev', names: const ['dev', 'done'], merged: const {'done'}, focus: focus, onPick: (_) {}),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byType(TextField)); // opens the list of all branches
    await t.pump();
    TextDecoration? deco(String name) =>
        t.widget<Text>(find.descendant(of: find.byType(ListView), matching: find.text(name))).style?.decoration;
    expect(deco('done'), TextDecoration.lineThrough);
    expect(deco('dev'), isNot(TextDecoration.lineThrough));
    expect(find.byTooltip('done: already merged into base'), findsOneWidget);
    await expectTooltipsInSemantics(t);
  });

  testWidgets('Down past the visible rows moves the highlight on; Space picks it', (t) async {
    final focus = PickerFocusNode();
    final picked = <String>[];
    addTearDown(focus.dispose);
    final names = [for (var i = 0; i < 60; i++) 'b${i.toString().padLeft(2, '0')}'];
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: BranchPicker(value: 'b00', names: names, focus: focus, onPick: picked.add),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byType(TextField));
    await t.pump();
    for (var i = 0; i < 41; i++) { // the first Down takes the focus into the list, the rest step it
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
    }
    await t.pump();
    final row = find.descendant(of: find.byType(HoverRow), matching: find.text('b40'));
    expect(row.hitTestable(), findsOneWidget); // scrolled into view
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(picked, ['b40']);
  });

  testWidgets('Up from the first item returns to the field; Escape closes the list; Down reopens it', (t) async {
    final focus = PickerFocusNode();
    addTearDown(focus.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: BranchPicker(value: 'main', names: const ['main', 'dev', 'feature/x'], focus: focus, onPick: (_) {}),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byType(TextField));
    await t.pump();
    String field() => t.widget<TextField>(find.byType(TextField)).controller!.text;
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // into the list: the first item
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // the second
    await t.pump();
    expect(field(), 'dev'); // the field shows the item the keyboard is on
    expect(find.text('feature/x'), findsOneWidget); // the list still has every branch
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp); // the first
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp); // past the first: back to the field
    await t.pump();
    expect(field(), 'main'); // with its text back
    expect(find.text('dev'), findsOneWidget); // the list is still open
    expect(focus.hasPrimaryFocus, isTrue); // the keyboard stays in the field

    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(find.text('dev'), findsNothing); // Escape closes it, the focus stays in the field
    expect(focus.hasPrimaryFocus, isTrue);

    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // opens it again
    await t.pump();
    expect(find.text('dev'), findsOneWidget);
  });

  testWidgets('Down in an empty field opens the list and highlights the top item', (t) async {
    final focus = PickerFocusNode();
    final picked = <String>[];
    addTearDown(focus.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: BranchPicker(value: '', names: const ['main', 'dev', 'feature/x'], focus: focus, onPick: picked.add),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byType(TextField));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape); // close the list the tap opened
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // opens it and highlights the top item
    await t.pump();
    final selected = t.widgetList<HoverRow>(find.byType(HoverRow)).where((w) => w.selected).toList();
    expect(selected, hasLength(1));
    expect(selected.single.selectedColor, isNot(C.surface2)); // visible on the drop-down's box
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, 'main'); // shown in the field
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(picked, ['main']);
  });

  testWidgets('Escape with the list closed restores focus to leave (labelled), not the modal scope', (t) async {
    final focus = PickerFocusNode(debugLabel: 'branch switcher');
    final leave = FocusNode(debugLabel: 'changes');
    addTearDown(focus.dispose);
    addTearDown(leave.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Column(
            children: [
              SizedBox(
                width: 300,
                child: BranchPicker(
                  value: 'main',
                  names: const ['main', 'dev', 'feature/x'],
                  focus: focus,
                  next: leave,
                  leave: leave,
                  onPick: (_) {},
                  mode: PickMode.act,
                ),
              ),
              Focus(focusNode: leave, child: const SizedBox(height: 8, width: 8)),
            ],
          ),
        ),
      ),
    );
    focus.requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // open list into the rows
    await t.pump();
    expect(find.text('dev'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape); // close the list; field keeps focus
    await t.pump();
    expect(find.text('dev'), findsNothing);
    expect(focus.hasPrimaryFocus, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.escape); // leave the picker
    await t.pump();
    expect(leave.hasPrimaryFocus, isTrue);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'changes');
  });

  testWidgets('the openList notifier focuses the field and opens the list of all branches', (t) async {
    final focus = PickerFocusNode();
    final open = ValueNotifier<int>(0);
    addTearDown(focus.dispose);
    addTearDown(open.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: BranchPicker(
                value: 'main',
                names: const ['main', 'dev', 'feature/x'],
                focus: focus,
                onPick: (_) {},
                mode: PickMode.act,
                openList: open,
              ),
            ),
          ),
        ),
      ),
    );
    expect(focus.hasFocus, isFalse);
    expect(find.text('dev'), findsNothing);

    open.value++;
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(focus.hasFocus, isTrue);
    expect(find.text('dev'), findsOneWidget);
    expect(find.text('feature/x'), findsOneWidget);
  });

  group('remote sections', () {
    Future<void> pumpPicker(
      WidgetTester t,
      PickerFocusNode focus, {
      PickMode mode = PickMode.pick,
      bool fold = false,
      ValueChanged<String>? onPick,
      ValueChanged<RemoteBranch>? onPickRemote,
      RemoteLoader? load,
      List<String?>? fetched,
      FetchResult? result,
    }) => t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: BranchPicker(
                key: ValueKey('$mode $fold'),
                value: 'main',
                names: const ['main', 'dev'],
                focus: focus,
                onPick: onPick ?? (_) {},
                mode: mode,
                fold: fold,
                onPickRemote: onPickRemote,
                loadRemotes: load ?? () async => fakeRemotes(),
                fetchRemotes: ({String? remote}) async {
                  fetched?.add(remote);
                  return result ?? FetchResult({});
                },
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> openList(WidgetTester t, PickerFocusNode focus) async {
      focus.requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // the list opens, on the top row
      await t.pump();
      await t.pump();
    }

    Future<void> down(WidgetTester t, int n) async {
      for (var i = 0; i < n; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      }
      await t.pump();
    }

    testWidgets('a header per remote, origin first, collapsed; the URL is in the header tooltip', (t) async {
      final focus = PickerFocusNode();
      addTearDown(focus.dispose);
      await pumpPicker(t, focus);
      await openList(t, focus);
      expect(find.text('origin'), findsOneWidget);
      expect(find.text('m1'), findsOneWidget);
      expect(t.getTopLeft(find.text('origin')).dy, lessThan(t.getTopLeft(find.text('m1')).dy));
      expect(find.text('fix-login'), findsNothing);
      expect(find.byTooltip('origin: https://github.com/nvimos/ops.git\nRight or Left opens or closes it, F5 fetches it'), findsOneWidget);
      expect(find.text('↑2 ↓1'), findsOneWidget); // main's track
      await expectTooltipsInSemantics(t);
    });

    testWidgets('Right and Left on a header open and close it; elsewhere they leave the list alone', (t) async {
      final focus = PickerFocusNode();
      addTearDown(focus.dispose);
      await pumpPicker(t, focus);
      await openList(t, focus); // on main
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
      expect(find.text('fix-login'), findsNothing); // a local row: Right does nothing to sections
      await down(t, 2); // dev, then the origin header
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
      expect(find.text('fix-login'), findsOneWidget);
      expect(find.text('mac-run/main'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pump();
      expect(find.text('fix-login'), findsNothing);
    });

    testWidgets('a click on a header opens it, another closes it', (t) async {
      final focus = PickerFocusNode();
      addTearDown(focus.dispose);
      await pumpPicker(t, focus);
      await openList(t, focus);
      await t.tap(find.text('m1'));
      await t.pump();
      expect(find.text('mac-run/main'), findsOneWidget); // nested names stay whole
      await t.tap(find.text('m1'));
      await t.pump();
      expect(find.text('mac-run/main'), findsNothing);
    });

    testWidgets('typing filters the collapsed sections too and opens the ones with a match', (t) async {
      final focus = PickerFocusNode();
      addTearDown(focus.dispose);
      await pumpPicker(t, focus);
      await openList(t, focus);
      await t.sendKeyEvent(LogicalKeyboardKey.escape); // typing starts from a closed list, as keys do
      await t.pump();
      await t.enterText(find.byType(TextField), 'fix');
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.text('fix-login'), findsOneWidget);
      expect(find.text('main'), findsNothing);
      expect(find.text('origin'), findsOneWidget);
      expect(find.text('m1'), findsOneWidget); // a header stays with no rows
    });

    testWidgets('F5 fetches the remote under the cursor, all of them on a local row', (t) async {
      final focus = PickerFocusNode();
      final fetched = <String?>[];
      addTearDown(focus.dispose);
      await pumpPicker(t, focus, fetched: fetched);
      await openList(t, focus); // on main
      await t.sendKeyEvent(LogicalKeyboardKey.f5);
      await t.pump();
      expect(fetched, [null]);
      await down(t, 3); // dev, origin, m1
      await t.sendKeyEvent(LogicalKeyboardKey.f5);
      await t.pump();
      expect(fetched, [null, 'm1']);
    });

    testWidgets('the fetch button fetches all, and a failed remote is a short message', (t) async {
      final focus = PickerFocusNode();
      final fetched = <String?>[];
      addTearDown(focus.dispose);
      await pumpPicker(t, focus, fetched: fetched, result: FetchResult({'failed': {'m1': 'unreachable'}}));
      await openList(t, focus);
      await t.tap(find.text('Fetch all'));
      await t.pump();
      await t.pump();
      expect(fetched, [null]);
      expect(find.textContaining('Fetch failed: m1 (unreachable)'), findsOneWidget);
      await t.pump(const Duration(seconds: 4));
    });

    testWidgets('a loader that fails shows the local branches only', (t) async {
      final focus = PickerFocusNode();
      addTearDown(focus.dispose);
      await pumpPicker(t, focus, load: () async => throw UnimplementedError());
      await openList(t, focus);
      expect(find.text('dev'), findsOneWidget);
      expect(find.text('origin'), findsNothing);
    });

    testWidgets('fold: the upstream branch has no row in act mode, a marked one in pick mode', (t) async {
      final focus = PickerFocusNode();
      addTearDown(focus.dispose);
      await pumpPicker(t, focus, mode: PickMode.act, fold: true);
      await openList(t, focus);
      await t.tap(find.text('origin'));
      await t.pump();
      expect(find.text('fix-login'), findsOneWidget);
      expect(find.text('upstream of main'), findsNothing);

      await pumpPicker(t, focus);
      await openList(t, focus);
      await t.tap(find.text('origin'));
      await t.pump();
      expect(find.text('upstream of main'), findsOneWidget);
    });

    testWidgets('picking a remote branch: its full name in pick mode, the remote callback in act mode', (t) async {
      final focus = PickerFocusNode();
      final picked = <String>[];
      final remote = <String>[];
      addTearDown(focus.dispose);
      await pumpPicker(t, focus, onPick: picked.add, onPickRemote: (b) => remote.add(b.full));
      await openList(t, focus);
      await t.tap(find.text('origin'));
      await t.pump();
      await t.tap(find.text('fix-login'));
      await t.pump();
      expect(picked, ['origin/fix-login']);
      expect(remote, isEmpty);

      await pumpPicker(t, focus, mode: PickMode.act, onPick: picked.add, onPickRemote: (b) => remote.add(b.full));
      await openList(t, focus);
      await t.tap(find.text('origin'));
      await t.pump();
      await t.tap(find.text('fix-login'));
      await t.pump();
      expect(remote, ['origin/fix-login']);
      expect(picked, ['origin/fix-login']); // unchanged
    });

    testWidgets('tick mode: a click ticks, the list stays open, the callback has the names', (t) async {
      final focus = PickerFocusNode();
      final ticks = <Set<String>>[];
      addTearDown(focus.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                child: BranchPicker(
                  value: '',
                  names: const ['main', 'dev'],
                  focus: focus,
                  onPick: (_) {},
                  mode: PickMode.tick,
                  loadRemotes: () async => fakeRemotes(),
                  onTicked: ticks.add,
                ),
              ),
            ),
          ),
        ),
      );
      await openList(t, focus);
      final dev = find.widgetWithText(HoverRow, 'dev'), main = find.widgetWithText(HoverRow, 'main');
      await t.tap(dev);
      await t.pump();
      await t.tap(main);
      await t.pump();
      await t.tap(dev);
      await t.pump();
      expect(ticks, [
        {'dev'},
        {'dev', 'main'},
        {'main'},
      ]);
      expect(find.text('dev'), findsOneWidget); // still open
    });

    testWidgets('the field keeps its semantics node while typing (Windows)', (t) async {
      final focus = PickerFocusNode();
      addTearDown(focus.dispose);
      final handle = t.ensureSemantics();
      await pumpPicker(t, focus);
      await expectStableFocusWhileTyping(t, focus);
      await t.pump(const Duration(seconds: 1));
      handle.dispose();
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}
