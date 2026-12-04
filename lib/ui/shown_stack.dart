import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The shell's mode stack: every child stays built (state, scroll, focus nodes survive a switch),
/// like an `IndexedStack`, but a size change lays out only the shown child (TASK-198).
///
/// An `IndexedStack` lays out all its children on every window resize; with nine modes loaded that
/// was 4,500 layout calls and 100-160 ms per width change in a debug widget test, about 90 % of it
/// in modes nobody saw. Here a hidden child keeps the constraints of its last layout:
/// - a resize lays out the shown child at the new size; the hidden ones are not touched
/// - a hidden child that changes itself (a load, a notice) is still laid out, at its old size. It
///   is its own relayout boundary, so the pipeline does it in the same frame and nothing is left
///   dirty. A stack that skipped dirty hidden children was tried on 2026-11-20 and reverted: the
///   semantics pass met render objects that needed layout and asserted in a storm
/// - showing a child lays it out at the current size in that frame (a no-op if the size didn't
///   change since it was last shown)
///
/// Only the shown child paints, takes hits, is in the semantics tree, takes focus and is found by
/// test finders (the same as `IndexedStack`). The stack fills its constraints, which must be bounded.
class ShownStack extends MultiChildRenderObjectWidget {
  ShownStack({super.key, required this.index, required List<Widget> children})
    : super(
        children: [
          for (final (i, child) in children.indexed) ExcludeFocus(excluding: i != index, child: child),
        ],
      );

  /// The child shown.
  final int index;

  @override
  RenderShownStack createRenderObject(BuildContext context) => RenderShownStack(index: index);

  @override
  void updateRenderObject(BuildContext context, RenderShownStack renderObject) => renderObject.index = index;

  @override
  MultiChildRenderObjectElement createElement() => _ShownStackElement(this);
}

class _ShownStackElement extends MultiChildRenderObjectElement {
  _ShownStackElement(ShownStack super.widget);

  /// Finders skip the hidden children, as with an `IndexedStack`.
  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) {
    final index = (widget as ShownStack).index;
    if (index < children.length) visitor(children.elementAt(index));
  }
}

class ShownStackParentData extends ContainerBoxParentData<RenderBox> {}

class RenderShownStack extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, ShownStackParentData>, RenderBoxContainerDefaultsMixin<RenderBox, ShownStackParentData> {
  RenderShownStack({required this._index});

  int get index => _index;
  int _index;
  set index(int value) {
    if (_index == value) return;
    _index = value;
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  RenderBox? get _shown {
    var child = firstChild;
    for (var i = 0; i < _index && child != null; i++) {
      child = childAfter(child);
    }
    return child;
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! ShownStackParentData) child.parentData = ShownStackParentData();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    assert(constraints.hasBoundedWidth && constraints.hasBoundedHeight, 'ShownStack fills its constraints: they must be bounded');
    size = constraints.biggest;
    final fill = BoxConstraints.tight(size);
    final shown = _shown;
    var child = firstChild;
    while (child != null) {
      // Not using the child's size makes it a relayout boundary: a hidden child that changes later is
      // laid out on its own, at the constraints it keeps here.
      if (child == shown || !child.hasSize) {
        child.layout(fill);
      } else {
        child.layout(child.constraints); // returns at once unless the child changed itself
      }
      child = childAfter(child);
    }
  }

  @override
  double computeMinIntrinsicWidth(double height) => _shown?.getMinIntrinsicWidth(height) ?? 0;
  @override
  double computeMaxIntrinsicWidth(double height) => _shown?.getMaxIntrinsicWidth(height) ?? 0;
  @override
  double computeMinIntrinsicHeight(double width) => _shown?.getMinIntrinsicHeight(width) ?? 0;
  @override
  double computeMaxIntrinsicHeight(double width) => _shown?.getMaxIntrinsicHeight(width) ?? 0;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_shown case final shown?) context.paintChild(shown, offset);
  }

  @override
  bool paintsChild(RenderBox child) => child == _shown;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _shown?.hitTest(result, position: position) ?? false;

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_shown case final shown?) visitor(shown);
  }
}
