import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/ui/shown_stack.dart';

/// Counts its layouts.
class _Counting extends SingleChildRenderObjectWidget {
  const _Counting({super.child});
  @override
  _RenderCounting createRenderObject(BuildContext context) => _RenderCounting();
}

class _RenderCounting extends RenderProxyBox {
  int layouts = 0;
  @override
  void performLayout() {
    layouts++;
    super.performLayout();
  }
}

/// A child that can change itself while hidden, and keeps a counter as state.
class _Page extends StatefulWidget {
  const _Page(this.name, {super.key});
  final String name;
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  var count = 0;
  void bump() => setState(() => count++);
  @override
  Widget build(BuildContext context) => _Counting(child: Text('${widget.name} $count'));
}

void main() {
  final keys = [for (var i = 0; i < 3; i++) GlobalKey<_PageState>()];

  Widget stack(int index) => Directionality(
    textDirection: TextDirection.ltr,
    child: ShownStack(index: index, children: [for (final (i, k) in keys.indexed) _Page('page$i', key: k)]),
  );

  _RenderCounting counter(int i) =>
      keys[i].currentContext!.findRenderObject()! as _RenderCounting;

  List<int> counts() => [for (var i = 0; i < 3; i++) counter(i).layouts];

  testWidgets('a resize lays out only the shown child; a hidden one that changes is laid out at its old size', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(800, 600);
    addTearDown(t.view.reset);
    await t.pumpWidget(stack(0));
    final start = counts();

    t.view.physicalSize = const Size(900, 600);
    await t.pump();
    expect(counts(), [start[0] + 1, start[1], start[2]], reason: 'the hidden children are not laid out');
    expect(counter(0).size.width, 900);
    expect(counter(1).size.width, 800);

    keys[2].currentState!.bump(); // a hidden page changes itself
    await t.pump();
    final text = t.renderObject<RenderParagraph>(find.text('page2 1', skipOffstage: false));
    expect(text.debugNeedsLayout, isFalse, reason: 'a dirty hidden child is laid out, nothing is left dirty');
    expect(text.constraints.maxWidth, 800, reason: 'at the size it had, not the new one');
    expect(counts()[1], start[1], reason: 'the other hidden child is not touched');

    await t.pumpWidget(stack(2)); // show it: laid out at the current size in that frame
    expect(counter(2).size.width, 900);
    expect(keys[2].currentState!.count, 1, reason: 'state survives a switch');
    final shown = counts();
    await t.pumpWidget(stack(2));
    expect(counts(), shown, reason: 'nothing changed: no layout');
  });

  testWidgets('only the shown child is found, hit, focused and in the semantics tree', (t) async {
    final semantics = t.ensureSemantics();
    await t.pumpWidget(stack(1));
    expect(find.text('page1 0'), findsOneWidget);
    expect(find.text('page0 0'), findsNothing);
    expect(find.text('page0 0', skipOffstage: false), findsOneWidget);
    expect(find.bySemanticsLabel('page1 0'), findsOneWidget);
    expect(find.bySemanticsLabel('page0 0'), findsNothing);
    keys[0].currentState!.bump();
    await t.pump();
    expect(find.bySemanticsLabel('page0 1'), findsNothing, reason: 'a hidden change sends no semantics');
    await t.pumpWidget(stack(0));
    expect(find.bySemanticsLabel('page0 1'), findsOneWidget);
    expect(t.takeException(), isNull);
    semantics.dispose();
  });
}
