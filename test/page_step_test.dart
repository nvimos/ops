import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/diff_prefs.dart';
import 'package:nvimos_poc/ui/file_tree.dart';
import 'package:nvimos_poc/ui/page_step.dart';
import 'package:nvimos_poc/ui/reveal.dart';
import 'package:nvimos_poc/ui/theme.dart';

// TASK-254: Page Up / Page Down step a page less one item, so the row that was last on screen ends
// up first (Page Down) and the first ends up last (Page Up).

/// A FileTree of [n] top-level files in a box [height] high, paged through [pager].
class _Tree extends StatefulWidget {
  const _Tree({super.key, required this.n, required this.height, required this.pager});

  final int n;
  final double height;
  final PageStepper pager;

  @override
  State<_Tree> createState() => _TreeState();
}

class _TreeState extends State<_Tree> {
  String? selected = 'f000.txt';

  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    width: 400,
    child: FileTree(
      files: [for (var i = 0; i < widget.n; i++) TreeFile(path: 'f${i.toString().padLeft(3, '0')}.txt', status: 'modified')],
      selected: selected,
      onSelect: (p) => setState(() => selected = p),
      pager: widget.pager,
    ),
  );
}

void main() {
  test('the step: the rows that fit less one, at least one; a pane: the view less one line', () {
    expect(pageRows(250, 25), 9, reason: '10 rows shown: 9');
    expect(pageRows(625, 25), 24, reason: '25 rows shown: 24');
    expect(pageRows(260, 25), 9, reason: 'a part row does not count');
    expect(pageRows(30, 25), 1, reason: 'never less than one');
    expect(pagePixels(300, 20), 280);
    expect(pagePixels(15, 20), 20, reason: 'at least one line');
  });

  testWidgets('FileTree: Page Down puts the last fully shown row first and selects it; ends clamp; Page Up mirrors', (t) async {
    final pager = PageStepper();
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: Align(alignment: Alignment.topLeft, child: _Tree(n: 60, height: 300, pager: pager)))));
    await t.pump();
    final state = t.state<_TreeState>(find.byType(_Tree));
    final scroll = t.widget<ListView>(find.byType(ListView)).controller!;
    final lastShown = lastFullyVisibleIndex(scroll)!;
    final extent = builtRowExtent(scroll)!;

    expect(pager.page(1), isTrue);
    await t.pump();
    await t.pump();
    final rows = pageRows(scroll.position.viewportDimension, extent);
    expect(scroll.offset, closeTo(rows * extent, 0.5));
    expect(state.selected, 'f${rows.toString().padLeft(3, '0')}.txt', reason: 'the cursor moved as many rows');
    // the row that was last on screen is now the first fully shown one
    final firstShown = (scroll.offset - 4) / extent; // 4: the tree's top padding
    expect(firstShown.ceil(), lastShown);

    for (var i = 0; i < 20; i++) {
      pager.page(1);
      await t.pump();
    }
    expect(scroll.offset, scroll.position.maxScrollExtent);
    expect(state.selected, 'f059.txt', reason: 'stops at the last file');

    final before = scroll.offset;
    pager.page(-1);
    await t.pump();
    expect(before - scroll.offset, closeTo(rows * extent, 0.5), reason: 'Page Up: the same step back');
    for (var i = 0; i < 20; i++) {
      pager.page(-1);
      await t.pump();
    }
    expect(scroll.offset, 0);
    expect(state.selected, 'f000.txt');
  });

  testWidgets('the step follows the view: a taller list steps more rows', (t) async {
    Future<int> stepAt(double height) async {
      final pager = PageStepper();
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: Align(alignment: Alignment.topLeft, child: _Tree(key: ValueKey(height), n: 200, height: height, pager: pager))),
      ));
      await t.pump();
      pager.page(1);
      await t.pump();
      final s = t.state<_TreeState>(find.byType(_Tree)).selected!;
      return int.parse(s.substring(1, 4));
    }

    final small = await stepAt(200), big = await stepAt(600);
    expect(big, greaterThan(small * 2), reason: '$small rows at 200 px, $big at 600 px');
  });

  testWidgets('a diff pages by its view less one line', (t) async {
    final scroll = DiffScroll();
    addTearDown(scroll.dispose);
    await t.pumpWidget(MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          height: 180,
          child: ListView.builder(controller: scroll, itemExtent: DiffScroll.lineHeight, itemCount: 100, itemBuilder: (_, i) => Text('$i')),
        ),
      ),
    ));
    scroll.page(1);
    expect(scroll.offset, 180 - DiffScroll.lineHeight);
    scroll.page(-1);
    expect(scroll.offset, 0);
  });

  testWidgets('a pane Flutter scrolls (Help, the preview): Page Down moves the view less one text line', (t) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final node = FocusNode();
    addTearDown(node.dispose);
    await t.pumpWidget(MaterialApp(
      home: Actions(
        actions: {ScrollIntent: PageStepScrollAction()},
        child: DefaultTextStyle(
          style: const TextStyle(fontSize: 10, height: 2), // a line of 20 px
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              height: 300,
              child: ListView(
                controller: scroll,
                // one tall child: it stays built (and focused) wherever the view is
                children: [Focus(focusNode: node, child: const SizedBox(height: 3000))],
              ),
            ),
          ),
        ),
      ),
    ));
    node.requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await t.pump();
    expect(scroll.offset, 280);
    await t.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await t.pump();
    expect(scroll.offset, 0);
  });
}
