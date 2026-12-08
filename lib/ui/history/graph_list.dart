import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/history.dart';
import '../dates.dart';
import '../theme.dart';
import '../widgets.dart';
import '../pointer_tooltip.dart';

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

/// The colour of a branch named [name], from the same palette and in the same way as
/// [segmentColor]; the root of the unmerged map takes the accent instead.
Color branchColor(String name) {
  var h = 0;
  for (final u in name.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return _palette[h % _palette.length];
}

const laneWidth = 14.0;
const graphRowHeight = 26.0;

// The insets and the first cell of a row, for the heading row to line up with.

/// Around a row's cells; the timeline's rows also have the stack bar on the left.
const graphRowPadding = EdgeInsets.only(right: 10);
const graphBarWidth = 3.0;

/// The grouped view's dot, with the room around it.
const _dotPadding = EdgeInsets.fromLTRB(28, 0, 10, 0);
const _dotSize = 8.0;
const groupedDotWidth = 28.0 + _dotSize + 10.0;

/// The lanes' width where there is room for them.
double lanesWidth(HistoryGraph g) => g.lanes * laneWidth + 6;

/// The background of a merge commit's row: a marker in the list between the commits around it.
const mergeRowBackground = BoxDecoration(gradient: LinearGradient(colors: [C.mergeRow, C.mergeRowEnd]));

BoxDecoration? _restingOf(GraphRow row) => row.commit.isMerge ? mergeRowBackground : null;

/// The graph: one row per commit, the lanes drawn left of the text. Rows have one height, so the
/// list scrolls to a row without building the ones between.
class GraphList extends StatelessWidget {
  const GraphList({
    super.key,
    required this.graph,
    required this.selected,
    required this.columns,
    required this.onTap,
    required this.scroll,
    required this.onEnd,
    this.onContextMenu,
  });

  final HistoryGraph graph;
  final ValueListenable<int?> selected;

  /// Each row's content listens to it: a toggle rebuilds the visible rows, not the list.
  final ValueListenable<Set<HistoryColumn>> columns;
  final ValueChanged<int> onTap;
  final ScrollController scroll;

  /// A right click on a commit's row, with the row and where it happened.
  final void Function(int row, Offset at)? onContextMenu;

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
    final content = ValueListenableBuilder(
      valueListenable: columns,
      builder: (context, on, _) => GraphRowContent(graph: graph, row: row, columns: on),
    );
    final band = graph.inStack(row) ? segmentColor(graph, row.segment) : Colors.transparent;
    return ValueListenableBuilder<int?>(
      valueListenable: selected,
      child: content,
      builder: (context, sel, child) => HoverRow(
        selected: sel == i,
        resting: _restingOf(row),
        bar: band,
        padding: graphRowPadding,
        onTap: () => onTap(i),
        onContextMenu: onContextMenu == null ? null : (at) => onContextMenu!(i, at),
        child: child!,
      ),
    );
  }
}

/// One commit's row: lanes, labels, subject, author, date and short hash.
class GraphRowContent extends StatelessWidget {
  const GraphRowContent({super.key, required this.graph, required this.row, required this.columns, this.grouped = false});

  final HistoryGraph graph;
  final GraphRow row;

  /// The columns the user chose to see.
  final Set<HistoryColumn> columns;

  /// The grouped view: a dot in the branch's colour instead of the lanes, whatever [columns] says
  /// about those.
  final bool grouped;

  @override
  Widget build(BuildContext context) {
    final on = grouped ? HistoryColumns.grouped(columns) : columns;
    return CustomMultiChildLayout(
      delegate: GraphRowLayout(on),
      children: [
        if (grouped || on.contains(HistoryColumn.lanes))
          LayoutId(id: HistoryColumn.lanes, child: grouped ? _dot() : _lanes()),
        for (final column in on)
          if (_cell(column) case final cell?) LayoutId(id: column, child: cell),
      ],
    );
  }

  /// What [column] shows after the lanes; null for the lanes, and for a commit without labels.
  Widget? _cell(HistoryColumn column) {
    final c = row.commit;
    return switch (column) {
      HistoryColumn.lanes => null,
      HistoryColumn.labels => row.labels.isEmpty ? null : _labels(),
      HistoryColumn.subject => switch (row.plainMerge) {
        final name? => MergeSubject(name),
        null => Padding(padding: subjectIndent, child: _text(c.subject, T.body)),
      },
      HistoryColumn.author => _text(c.author, T.small),
      HistoryColumn.date => _date(c.date),
      HistoryColumn.hash => _text(c.short, T.code.copyWith(fontSize: 11.5, color: C.faint), align: TextAlign.right),
    };
  }

  Widget _text(String text, TextStyle style, {TextAlign? align}) =>
      Text(text, style: style, textAlign: align, maxLines: 1, overflow: TextOverflow.ellipsis);

  /// How long ago, without the word: the column says what it is. The tooltip has the date and time.
  /// None in a pane too narrow for the column: a cell without a size has no semantics node, so a
  /// bubble shown while the pane shrinks would be orphaned. The cell's width only changes then.
  Widget _date(DateTime date) => LayoutBuilder(
    builder: (context, box) => box.maxWidth == 0
        ? const SizedBox.shrink()
        : Semantics(
            container: true,
            child: Tooltip(positionDelegate: pointerTooltipPosition, message: dateAndTime(date), child: _text(age(date), T.tiny, align: TextAlign.right)),
          ),
  );

  Widget _lanes() => SizedBox(
    width: lanesWidth(graph),
    height: graphRowHeight,
    child: CustomPaint(painter: LanePainter(row, (s) => segmentColor(graph, s), graph.lanes)),
  );

  Widget _dot() => Padding(
    padding: _dotPadding,
    child: Icon(Icons.circle, size: _dotSize, color: segmentColor(graph, row.segment)),
  );

  /// The labels share the labels' column, each cut short with an ellipsis.
  Widget _labels() {
    final head = graph.stackHead(row);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [for (final l in row.labels) Flexible(child: _label(l, head))],
    );
  }

  /// [head]: the stacked branch whose tip this is; only its own label says what it sits on.
  Widget _label(GraphLabel l, Segment? head) {
    final color = switch (l.kind) {
      LabelKind.branch => segmentColor(graph, graph.segments.indexWhere((s) => s.live && s.name == l.name)),
      LabelKind.remote => C.muted,
      LabelKind.tag => C.yellow,
    };
    final stacked = head != null && l.kind == LabelKind.branch && l.name == head.name;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: LabelPill(
        l.kind == LabelKind.tag ? '◆ ${l.name}' : l.name,
        color: color,
        note: stacked ? _branchNote(head, head.commits) : null,
      ),
    );
  }
}

const _mergeIconSize = 12.0, _mergeIconGap = 4.0;

/// The room of [MergeSubject]'s icon, in front of a subject (and the heading) without one, so the
/// text of all of them lines up.
const subjectIndent = EdgeInsets.only(left: _mergeIconSize + _mergeIconGap);

/// The subject of a merge that only says "Merge branch 'x'": a tiny merge icon (a variation of the
/// Pull request mode's) and the branch, 2 px smaller than the other subjects.
class MergeSubject extends StatelessWidget {
  const MergeSubject(this.branch, {super.key});

  final String branch;

  static final style = T.body.copyWith(fontSize: T.body.fontSize! - 2);

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Icon(Icons.merge_type_rounded, size: _mergeIconSize, color: C.muted, semanticLabel: 'Merged'),
      const SizedBox(width: _mergeIconGap),
      Expanded(child: Text(branch, style: style, maxLines: 1, overflow: TextOverflow.ellipsis)),
    ],
  );
}

/// "on PR-a · 2 commits": what a branch sits on (if anything) and its own commits.
String _branchNote(Segment s, int commits) =>
    '${s.stackedOn == null ? '' : 'on ${s.stackedOn} · '}$commits commit${commits == 1 ? '' : 's'}';

/// A branch's or tag's pill, cut short when it has to be; its tooltip has the full name and, on a
/// line of its own, the [note].
class LabelPill extends StatelessWidget {
  const LabelPill(this.text, {super.key, required this.color, this.note});

  final String text;
  final Color color;
  final String? note;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Tooltip(positionDelegate: pointerTooltipPosition, 
      message: [text, ?note].join('\n'),
      child: Pill(text, color: color, maxLines: 1),
    ),
  );
}

/// Lays a commit's row out in whatever width the pane has, so a new width is layout only (no
/// rebuild). [columns] are the ones to show; a row may lack a cell of theirs (no labels) and still
/// lines up with the others. The lanes take at most 40 % (they draw closer together); the author,
/// then the hash, then the date go when the text would get too narrow, but never the last column;
/// the labels are a column of at most 200 px and 40 % of the text's room, empty on a row without
/// any, the subject takes the rest. Without both, the columns follow the lanes.
class GraphRowLayout extends MultiChildLayoutDelegate {
  GraphRowLayout(this.columns);

  final Set<HistoryColumn> columns;

  static const _gap = 8.0, _minText = 160.0, _minLabels = 80.0, _maxLabels = 200.0;

  /// The columns of one width, in the order they stand in the row.
  static const _widths = {HistoryColumn.author: 110.0, HistoryColumn.date: 56.0, HistoryColumn.hash: 56.0};

  /// In the order they go.
  static const _dropOrder = [HistoryColumn.author, HistoryColumn.hash, HistoryColumn.date];

  bool get _subject => columns.contains(HistoryColumn.subject);
  bool get _labels => columns.contains(HistoryColumn.labels);

  @override
  void performLayout(Size size) {
    final left = _placeLanes(size);
    final fit = _fitting(size.width - left);
    final wanted = fit.fold(0.0, (sum, c) => sum + _widths[c]!);
    var right = _subject || _labels ? size.width : math.min(size.width, left + wanted);
    for (final MapEntry(key: column, value: width) in _widths.entries.toList().reversed) {
      if (!hasChild(column)) continue;
      final w = fit.contains(column) ? math.min(width, math.max(0.0, right - left)) : 0.0;
      right -= w;
      _place(column, right, w, size, tight: true);
    }
    _placeText(left, math.max(0.0, right - left - (fit.isEmpty ? 0 : _gap)), size);
  }

  /// The lanes (or the grouped view's dot) first; without them a small margin. Returns where the
  /// rest starts.
  double _placeLanes(Size size) {
    if (!hasChild(HistoryColumn.lanes)) return math.min(_gap, size.width);
    final alone = columns.length == 1 && columns.contains(HistoryColumn.lanes);
    return _place(HistoryColumn.lanes, 0, size.width * (alone ? 1 : .4), size);
  }

  /// The labels' column has its width on every row, with or without labels, so the subjects line up.
  void _placeText(double left, double room, Size size) {
    final labels = !_labels ? 0.0 : (_subject ? math.min(_maxLabels, room * .4) : room);
    if (hasChild(HistoryColumn.labels)) _place(HistoryColumn.labels, left, labels, size);
    if (hasChild(HistoryColumn.subject)) _place(HistoryColumn.subject, left + labels, room - labels, size, tight: true);
  }

  /// The columns of one width that fit in [room]. One stays when nothing else is sure to show
  /// something on every row (the labels are not).
  Set<HistoryColumn> _fitting(double room) {
    final fit = {for (final c in _widths.keys) if (columns.contains(c)) c};
    final keepOne = !_subject && !columns.contains(HistoryColumn.lanes);
    final minText = _subject ? _minText : (_labels ? _minLabels : 0.0);
    final gap = _subject || _labels ? _gap : 0.0;
    for (final column in _dropOrder.where(columns.contains)) {
      final taken = fit.fold(gap, (sum, c) => sum + _widths[c]!);
      if (room - taken >= minText || (keepOne && fit.length == 1)) break;
      fit.remove(column);
    }
    return fit;
  }

  /// Lays [cell] out at [x], centred in the row's height; returns the width it took.
  double _place(HistoryColumn cell, double x, double width, Size row, {bool tight = false}) {
    final s = layoutChild(
      cell,
      BoxConstraints(minWidth: tight ? width : 0, maxWidth: width, maxHeight: row.height),
    );
    positionChild(cell, Offset(x, (row.height - s.height) / 2));
    return s.width;
  }

  @override
  bool shouldRelayout(GraphRowLayout oldDelegate) => !setEquals(oldDelegate.columns, columns);
}

/// The grouped view: a foldable heading per stack, its commits under it by branch; one height per
/// item like the graph, so it scrolls the same way.
class GroupedList extends StatelessWidget {
  const GroupedList({
    super.key,
    required this.graph,
    required this.items,
    required this.selected,
    required this.columns,
    required this.onTap,
    required this.onFold,
    required this.scroll,
    this.onContextMenu,
  });

  final HistoryGraph graph;
  final List<GroupItem> items;
  final ValueListenable<int?> selected;
  final ValueListenable<Set<HistoryColumn>> columns;
  final ValueChanged<int> onTap;
  final ValueChanged<String> onFold;
  final ScrollController scroll;

  /// A right click on a commit's row, with the row and where it happened.
  final void Function(int row, Offset at)? onContextMenu;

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
      child: ValueListenableBuilder(
        valueListenable: columns,
        builder: (context, on, _) => GraphRowContent(graph: graph, row: graph.rows[c.row], columns: on, grouped: true),
      ),
      builder: (context, sel, child) => HoverRow(
        selected: sel == c.row,
        resting: _restingOf(graph.rows[c.row]),
        padding: graphRowPadding,
        onTap: () => onTap(c.row),
        onContextMenu: onContextMenu == null ? null : (at) => onContextMenu!(c.row, at),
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
    child: Tooltip(positionDelegate: pointerTooltipPosition, 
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

/// A branch's heading inside a stack: its pill; the tooltip says what it sits on and how many
/// commits it has.
class BranchHeadingRow extends StatelessWidget {
  const BranchHeadingRow({super.key, required this.graph, required this.heading});

  final HistoryGraph graph;
  final BranchHeading heading;

  @override
  Widget build(BuildContext context) {
    final s = heading.segment;
    return Padding(
      padding: const EdgeInsets.only(left: 22),
      child: Align(
        alignment: Alignment.centerLeft,
        child: LabelPill(s.name, color: segmentColor(graph, s.index), note: _branchNote(s, heading.count)),
      ),
    );
  }
}

/// The lanes of one row: edges from the top into the dot (or passing by), edges from the dot to
/// the parents' lanes (or passing by), and the dot in the commit's own lane.
class LanePainter extends CustomPainter {
  LanePainter(this.row, this.color, this.lanes);

  final GraphRow row;
  final Color Function(int segment) color;

  /// The graph's lanes: they share the width, closer together than [laneWidth] when it is short.
  final int lanes;

  @override
  void paint(Canvas canvas, Size size) {
    final step = ((size.width - 6) / math.max(lanes, 1)).clamp(0.0, laneWidth);
    double x(int lane) => lane * step + step / 2 + 3;
    final mid = size.height / 2;
    final line = Paint()
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    for (final e in row.top) {
      line.color = color(e.segment);
      _edge(canvas, line, Offset(x(e.from), 0), Offset(x(e.to), mid), down: false);
    }
    for (final e in row.bottom) {
      line.color = color(e.segment);
      _edge(canvas, line, Offset(x(e.from), mid), Offset(x(e.to), size.height), down: true);
    }
    final dot = Offset(x(row.lane), mid);
    final merge = row.commit.isMerge;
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
  bool shouldRepaint(LanePainter old) => old.row != row || old.lanes != lanes;
}
