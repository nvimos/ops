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
  const GraphList({
    super.key,
    required this.graph,
    required this.selected,
    required this.onTap,
    required this.scroll,
    required this.onEnd,
  });

  final HistoryGraph graph;
  final ValueListenable<int?> selected;
  final ValueChanged<int> onTap;
  final ScrollController scroll;

  /// The list is scrolled to (near) its end: the next page.
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(
    onNotification: _onScroll,
    child: ListView.builder(
      controller: scroll,
      itemExtent: graphRowHeight,
      itemCount: graph.rows.length,
      itemBuilder: _row,
    ),
  );

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.extentAfter < graphRowHeight * 10) onEnd();
    return false;
  }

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
  const GraphRowContent({super.key, required this.graph, required this.row, this.lanes = true});

  final HistoryGraph graph;
  final GraphRow row;

  /// Off (the grouped view): a dot in the branch's colour instead of the lanes.
  final bool lanes;

  @override
  Widget build(BuildContext context) {
    final c = row.commit;
    return Row(
      children: [
        if (lanes)
          SizedBox(
            width: graph.lanes * laneWidth + 6,
            height: graphRowHeight,
            child: CustomPaint(painter: LanePainter(row, (s) => segmentColor(graph, s))),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 10, 0),
            child: Icon(Icons.circle, size: 8, color: segmentColor(graph, row.segment)),
          ),
        for (final l in row.labels) _label(l),
        if (lanes && graph.stackHead(row) != null) _stackNote(graph.stackHead(row)!),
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

/// The grouped view: a foldable heading per stack, its commits under it by branch; one height per
/// item like the graph, so it scrolls the same way.
class GroupedList extends StatelessWidget {
  const GroupedList({
    super.key,
    required this.graph,
    required this.items,
    required this.selected,
    required this.onTap,
    required this.onFold,
    required this.scroll,
  });

  final HistoryGraph graph;
  final List<GroupItem> items;
  final ValueListenable<int?> selected;
  final ValueChanged<int> onTap;
  final ValueChanged<String> onFold;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) => ListView.builder(
    controller: scroll,
    itemExtent: graphRowHeight,
    itemCount: items.length,
    itemBuilder: _item,
  );

  Widget _item(BuildContext context, int i) => switch (items[i]) {
    StackHeading h => StackHeadingRow(heading: h, onTap: () => onFold(h.key)),
    BranchHeading b => BranchHeadingRow(graph: graph, heading: b),
    CommitItem c => ValueListenableBuilder<int?>(
      valueListenable: selected,
      child: GraphRowContent(graph: graph, row: graph.rows[c.row], lanes: false),
      builder: (context, sel, child) => HoverRow(
        selected: sel == c.row,
        padding: const EdgeInsets.only(right: 10),
        onTap: () => onTap(c.row),
        child: child!,
      ),
    ),
  };
}

/// "▸ stack: PR-a → PR-b, 7 commits": a click folds or unfolds it.
class StackHeadingRow extends StatelessWidget {
  const StackHeadingRow({super.key, required this.heading, required this.onTap});

  final StackHeading heading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Tooltip(
      message: heading.folded ? 'Show its commits' : 'Hide its commits',
      child: HoverRow(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        onTap: onTap,
        child: Row(
          children: [
            Icon(heading.folded ? Icons.chevron_right : Icons.expand_more, size: 16, color: C.muted),
            const SizedBox(width: 4),
            Expanded(child: Text(heading.title, style: T.section.copyWith(color: C.text), overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
    ),
  );
}

/// A branch's heading inside a stack: its name, what it sits on, how many commits.
class BranchHeadingRow extends StatelessWidget {
  const BranchHeadingRow({super.key, required this.graph, required this.heading});

  final HistoryGraph graph;
  final BranchHeading heading;

  @override
  Widget build(BuildContext context) {
    final s = heading.segment;
    return Padding(
      padding: const EdgeInsets.only(left: 22),
      child: Row(
        children: [
          Pill(s.name, color: segmentColor(graph, s.index)),
          const SizedBox(width: 8),
          Text('${s.stackedOn == null ? '' : 'on ${s.stackedOn} · '}${heading.count} commit${heading.count == 1 ? '' : 's'}', style: T.tiny),
        ],
      ),
    );
  }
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
