import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/history.dart';
import '../pr_view.dart' show ago;
import '../theme.dart';
import '../widgets.dart';

/// The colours of the lines of work: the default branch takes the accent, the others a colour from
/// their name, so a branch keeps its colour between loads.
const _palette = [
  C.green,
  C.yellow,
  C.purple,
  Color(0xFF5CCFE6),
  Color(0xFFF2996B),
  Color(0xFFE57CA6),
  Color(0xFF9CC4FF),
  Color(0xFFB5D96B),
];

Color segmentColor(HistoryGraph g, int segment) {
  if (segment < 0) return C.faint;
  final s = g.segments[segment];
  if (s.name == g.defaultBranch || s.name == 'origin/${g.defaultBranch}') return C.accent;
  if (!s.live && !s.remote && s.name == 'unnamed') return C.faint;
  var h = 0;
  for (final u in s.name.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return _palette[h % _palette.length];
}

const laneWidth = 14.0;
const graphRowHeight = 26.0;

/// The graph: one row per commit, the lanes drawn left of the text. Rows have one height, so the
/// list scrolls to a row without building the ones between.
class GraphList extends StatelessWidget {
  const GraphList({super.key, required this.graph, required this.selected, required this.onTap, required this.scroll});

  final HistoryGraph graph;
  final ValueListenable<int?> selected;
  final ValueChanged<int> onTap;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) => ListView.builder(
    controller: scroll,
    itemExtent: graphRowHeight,
    itemCount: graph.rows.length,
    itemBuilder: _row,
  );

  Widget _row(BuildContext context, int i) {
    final row = graph.rows[i];
    final content = GraphRowContent(graph: graph, row: row);
    final band = graph.inStack(row) ? segmentColor(graph, row.segment) : Colors.transparent;
    return ValueListenableBuilder<int?>(
      valueListenable: selected,
      child: content,
      builder: (context, sel, child) => HoverRow(
        selected: sel == i,
        bar: band,
        padding: const EdgeInsets.only(right: 10),
        onTap: () => onTap(i),
        child: child!,
      ),
    );
  }
}

/// One commit's row: lanes, labels, subject, author, date and short hash.
class GraphRowContent extends StatelessWidget {
  const GraphRowContent({super.key, required this.graph, required this.row});

  final HistoryGraph graph;
  final GraphRow row;

  @override
  Widget build(BuildContext context) {
    final c = row.commit;
    return Row(
      children: [
        SizedBox(
          width: graph.lanes * laneWidth + 6,
          height: graphRowHeight,
          child: CustomPaint(painter: LanePainter(row, (s) => segmentColor(graph, s))),
        ),
        for (final l in row.labels) _label(l),
        if (graph.stackHead(row) case final s?) _stackNote(s),
        Expanded(child: Text(c.subject, style: T.body, maxLines: 1, overflow: TextOverflow.ellipsis)),
        const SizedBox(width: 8),
        SizedBox(width: 110, child: Text(c.author, style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis)),
        SizedBox(width: 56, child: Text(ago(c.date), style: T.tiny, textAlign: TextAlign.right)),
        const SizedBox(width: 8),
        Text(c.short, style: T.code.copyWith(fontSize: 11.5, color: C.faint)),
      ],
    );
  }

  Widget _label(GraphLabel l) {
    final color = switch (l.kind) {
      LabelKind.branch => segmentColor(graph, graph.segments.indexWhere((s) => s.live && s.name == l.name)),
      LabelKind.remote => C.muted,
      LabelKind.tag => C.yellow,
    };
    final text = l.kind == LabelKind.tag ? '◆ ${l.name}' : l.name;
    return Padding(padding: const EdgeInsets.only(right: 6), child: Pill(text, color: color));
  }

  Widget _stackNote(Segment s) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Text('on ${s.stackedOn} · ${s.commits} commit${s.commits == 1 ? '' : 's'}', style: T.tiny),
  );
}

/// The lanes of one row: edges from the top into the dot (or passing by), edges from the dot to
/// the parents' lanes (or passing by), and the dot in the commit's own lane.
class LanePainter extends CustomPainter {
  LanePainter(this.row, this.color);

  final GraphRow row;
  final Color Function(int segment) color;

  double _x(int lane) => lane * laneWidth + laneWidth / 2 + 3;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    final line = Paint()
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    for (final e in row.top) {
      line.color = color(e.segment);
      _edge(canvas, line, Offset(_x(e.from), 0), Offset(_x(e.to), mid), down: false);
    }
    for (final e in row.bottom) {
      line.color = color(e.segment);
      _edge(canvas, line, Offset(_x(e.from), mid), Offset(_x(e.to), size.height), down: true);
    }
    final dot = Offset(_x(row.lane), mid);
    final merge = row.commit.parents.length > 1;
    canvas.drawCircle(dot, merge ? 3.2 : 4, Paint()..color = color(row.segment));
    if (merge) {
      canvas.drawCircle(dot, 4.6, line..color = color(row.segment));
    }
  }

  /// A straight line, or an S curve when the edge changes lanes.
  void _edge(Canvas canvas, Paint p, Offset a, Offset b, {required bool down}) {
    if (a.dx == b.dx) {
      canvas.drawLine(a, b, p);
      return;
    }
    final path = Path()
      ..moveTo(a.dx, a.dy)
      ..cubicTo(a.dx, (a.dy + b.dy) / 2, b.dx, (a.dy + b.dy) / 2, b.dx, b.dy);
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(LanePainter old) => old.row != row;
}
