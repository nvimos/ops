/// The UI state as text, for pasting into a chat or a task: a header (mode, focus, selection), then
/// the text on screen, pane by pane. It reads what is rendered, not the app's data, so what is shown
/// wrong is copied wrong.
library;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Names a pane in the dump: the text under [child] is listed under `[name]`.
class UiRegion extends StatelessWidget {
  const UiRegion(this.name, {super.key, required this.child});

  final String name;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// A subtree the dump leaves out.
class UiDumpSkip extends StatelessWidget {
  const UiDumpSkip({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Text with no pane of its own.
const _rest = 'screen';

/// Gaps between two texts of one line, in logical pixels: wider than this reads as another column.
const _columnGap = 40.0;

/// [header] lines, then every visible text under [root] (the app's root when null), grouped by
/// [UiRegion] and dialog, one screen line per line.
String dumpUi({Element? root, List<String> header = const []}) {
  final regions = <String, List<(Rect, String)>>{};
  final view = RendererBinding.instance.renderViews.first;

  void walk(Element e, String region) {
    final w = e.widget;
    if (w is UiDumpSkip || (w is Opacity && w.opacity == 0)) return;
    var name = region;
    if (w is UiRegion) name = w.name;
    if (w is Dialog || w is AlertDialog) name = 'dialog';
    if (e is RenderObjectElement) {
      final r = e.renderObject;
      final text = _textOf(r);
      if (text != null) {
        final rect = _visibleRect(r as RenderBox, view);
        final clean = _withoutIcons(text).trimRight();
        if (rect != null && clean.trim().isNotEmpty) (regions[name] ??= []).add((rect, clean));
        // what sits inside a paragraph is already part of its text
        if (r is RenderParagraph) return;
      }
    }
    // onstage only: hidden modes and offstage routes are not on screen
    e.debugVisitOnstageChildren((c) => walk(c, name));
  }

  final from = root ?? WidgetsBinding.instance.rootElement;
  if (from != null) walk(from, _rest);

  return [
    ...header,
    for (final MapEntry(:key, :value) in regions.entries) ...['[$key]', ..._lines(value)],
  ].join('\n');
}

/// The text [r] draws itself; null for what draws none. A widget inside a paragraph (an inline code
/// chip) takes its place in the sentence.
String? _textOf(RenderObject? r) {
  if (r is RenderEditable) return r.plainText;
  if (r is! RenderParagraph) return null;
  final inline = <String>[];
  r.visitChildren((c) => inline.add(_textWithin(c)));
  var next = 0;
  return r.text
      .toPlainText(includeSemanticsLabels: false)
      .replaceAllMapped('\uFFFC', (_) => next < inline.length ? inline[next++] : '');
}

String _textWithin(RenderObject r) {
  final own = _textOf(r);
  if (own != null) return own;
  final parts = <String>[];
  r.visitChildren((c) => parts.add(_textWithin(c)));
  return parts.join();
}

/// Where [box] shows in the window; null when it is scrolled or clipped out of sight.
Rect? _visibleRect(RenderBox box, RenderView view) {
  if (!box.hasSize) return null;
  // to null: logical pixels, as view.size is (the view as the target adds the pixel ratio)
  Rect onScreen(RenderBox b) => MatrixUtils.transformRect(b.getTransformTo(null), Offset.zero & b.size);
  final rect = onScreen(box);
  var seen = Offset.zero & view.size;
  for (var p = box.parent; p != null; p = p.parent) {
    if (p is RenderBox && p.hasSize && (p is RenderAbstractViewport || p is RenderClipRect)) {
      seen = seen.intersect(onScreen(p));
    }
  }
  return seen.width > 0 && seen.height > 0 && seen.contains(rect.centerLeft + const Offset(1, 0)) ? rect : null;
}

/// Icons are text in an icon font's private use area: not readable, left out.
String _withoutIcons(String s) =>
    String.fromCharCodes(s.runes.where((c) => !(c >= 0xE000 && c <= 0xF8FF) && c < 0xF0000));

/// The texts of one region as lines: those level with each other share a line, left to right. The
/// indent follows the distance from the region's left edge.
List<String> _lines(List<(Rect, String)> items) {
  items.sort((a, b) => a.$1.top.compareTo(b.$1.top));
  final left = items.map((i) => i.$1.left).reduce((a, b) => a < b ? a : b);
  final rows = <List<(Rect, String)>>[];
  for (final item in items) {
    final first = rows.isEmpty ? null : rows.last.first.$1;
    if (first != null && item.$1.top < first.center.dy) {
      rows.last.add(item);
    } else {
      rows.add([item]);
    }
  }
  return [
    for (final row in rows) _line(row..sort((a, b) => a.$1.left.compareTo(b.$1.left)), left),
  ];
}

String _line(List<(Rect, String)> row, double left) {
  final out = StringBuffer('  ' * (1 + ((row.first.$1.left - left) / 16).floor().clamp(0, 8)));
  double? end;
  for (final (rect, text) in row) {
    if (end != null) out.write(rect.left - end > _columnGap ? '  |  ' : '  ');
    out.write(text);
    end = rect.right;
  }
  return out.toString();
}
