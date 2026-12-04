import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Where a tooltip goes: just above the mouse pointer, not below the control it belongs to, so a
/// large accessibility pointer never covers it (TASK-210, the user's rule of 2026-12-04).
///
/// - above the pointer's tip, with a gap of half the pointer's size, at most [maxGap]
/// - near the top edge, where it does not fit above: below the pointer, clear of the whole pointer
///   (its full size: the hand of a clickable reaches almost to the bottom of its box)
/// - centred on the pointer across, kept inside the window
/// - no pointer over the control (a keyboard focus, a long press): Flutter's own placement
///
/// Every `Tooltip` in the app passes [pointerTooltipPosition] as its `positionDelegate`; Flutter's
/// widgets that make their own tooltip (an `IconButton`) fall back to the theme (above the control).
class PointerTooltips {
  PointerTooltips._();

  static final instance = PointerTooltips._();

  /// The gap above the pointer never grows past this.
  static const maxGap = 8.0;

  /// The last mouse position, in global logical px; null before the mouse moved.
  Offset? pointer;

  /// The pointer's size in logical px (`PointerSize.pointerLogicalPx`); Windows' default is 32.
  double pointerSize = 32;

  bool _installed = false;

  /// Follow the mouse from now on (once; the app calls it at start).
  void install() {
    if (_installed) return;
    _installed = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_track);
  }

  void _track(PointerEvent e) {
    if (e.kind != PointerDeviceKind.mouse) return;
    if (e is PointerHoverEvent || e is PointerMoveEvent || e is PointerDownEvent) pointer = e.position;
  }

  /// For tests: forget the mouse.
  void reset() {
    pointer = null;
    pointerSize = 32;
  }
}

/// The gap between the pointer and a tooltip above it: half the pointer, at most 8 px.
double tooltipGap(double pointerSize) => math.min(pointerSize / 2, PointerTooltips.maxGap);

/// The tooltip's top left in the overlay, for [PointerTooltips]' rule; see there.
Offset placeTooltip({
  required Offset? pointer,
  required double pointerSize,
  required TooltipPositionContext context,
}) {
  final c = context;
  final target = Rect.fromCenter(center: c.target, width: c.targetSize.width, height: c.targetSize.height);
  final p = pointer;
  if (p == null || !target.inflate(2).contains(p)) {
    return positionDependentBox(
      size: c.overlaySize,
      childSize: c.tooltipSize,
      target: c.target,
      verticalOffset: c.verticalOffset,
      preferBelow: c.preferBelow,
    );
  }
  final gap = tooltipGap(pointerSize);
  final w = c.tooltipSize.width, h = c.tooltipSize.height;
  final x = (p.dx - w / 2).clamp(0.0, math.max(0.0, c.overlaySize.width - w)).toDouble();
  final above = p.dy - gap - h;
  if (above >= 0) return Offset(x, above);
  final below = p.dy + pointerSize + gap;
  return Offset(x, math.min(below, math.max(0.0, c.overlaySize.height - h)).toDouble());
}

/// The `positionDelegate` every `Tooltip` of the app takes.
Offset pointerTooltipPosition(TooltipPositionContext context) => placeTooltip(
  pointer: PointerTooltips.instance.pointer,
  pointerSize: PointerTooltips.instance.pointerSize,
  context: context,
);
