import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

export '../state/page_stepper.dart';

/// Page Up / Page Down (TASK-254): a page less one item, so the item that was last on screen ends
/// up first (Page Down) and the first ends up last (Page Up). Nothing is a fixed count: the step
/// follows the height of the view, and never drops below one item.

/// +1 for Page Down, -1 for Page Up, else null. Modifiers are the caller's business.
int? pageKey(KeyEvent e) => switch (e.logicalKey) {
  LogicalKeyboardKey.pageDown => 1,
  LogicalKeyboardKey.pageUp => -1,
  _ => null,
};

/// Rows one page key steps in a list of [extent]-high rows shown in [viewport] pixels: the rows
/// that fit, less one, at least one.
int pageRows(double viewport, double extent) =>
    extent <= 0 ? 1 : math.max(1, (viewport / extent + 1e-6).floor() - 1);

/// Pixels one page key scrolls a pane of [line]-high text lines shown in [viewport] pixels: the
/// view less one line, at least one line.
double pagePixels(double viewport, double line) => math.max(line, viewport - line);

/// Scrolls a list of [extent]-high rows by a page in [dir] (clamped at the ends) and returns how
/// many rows that page is, for the cursor to move by the same.
int pageList(ScrollController controller, int dir, double extent) {
  if (!controller.hasClients) return 1;
  final p = controller.position;
  final rows = pageRows(p.viewportDimension, extent);
  controller.jumpTo((p.pixels + dir * rows * extent).clamp(p.minScrollExtent, p.maxScrollExtent));
  return rows;
}

/// Scrolls a pane of [line]-high text lines by a page in [dir], clamped at the ends.
void pagePane(ScrollController controller, int dir, double line) {
  if (!controller.hasClients) return;
  final p = controller.position;
  controller.jumpTo((p.pixels + dir * pagePixels(p.viewportDimension, line)).clamp(p.minScrollExtent, p.maxScrollExtent));
}

/// The app's page step for every pane Flutter's own scroll action moves (Help, the preview, a
/// focused scroll view): a view less one line instead of Flutter's 80%. The line is the text height
/// of the scroll view's default text style. Line steps stay Flutter's.
class PageStepScrollAction extends ScrollAction {
  @override
  void invoke(ScrollIntent intent, [BuildContext? context]) {
    if (intent.type != ScrollIncrementType.page || context == null) return super.invoke(intent, context);
    final state = Scrollable.maybeOf(context) ?? _primary(context);
    if (state == null || !state.position.hasPixels) return;
    if (axisDirectionToAxis(intent.direction) != axisDirectionToAxis(state.axisDirection)) return;
    final style = DefaultTextStyle.of(state.context).style;
    final line = (style.fontSize ?? 14) * (style.height ?? 1.3);
    final step = pagePixels(state.position.viewportDimension, line);
    final p = state.position;
    p.jumpTo((p.pixels + (intent.direction == state.axisDirection ? step : -step)).clamp(p.minScrollExtent, p.maxScrollExtent));
  }

  static ScrollableState? _primary(BuildContext context) {
    final c = PrimaryScrollController.maybeOf(context);
    if (c == null || c.positions.length != 1) return null;
    final at = c.position.context.notificationContext;
    return at == null ? null : Scrollable.maybeOf(at);
  }
}
