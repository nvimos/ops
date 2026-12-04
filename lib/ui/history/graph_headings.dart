import 'package:material_ui/material_ui.dart';

import '../../state/history.dart';
import '../theme.dart';
import 'columns_menu.dart';
import 'graph_list.dart';
import '../pointer_tooltip.dart';

/// The heading row above the graph or the grouped list: what each column holds. It is laid out as
/// the rows are ([GraphRowLayout], the same insets), so the headings line up with their columns at
/// any width, and it is not in the list, so it stays put when that scrolls. A right click opens
/// the columns menu; closing that calls [onMenuClose].
class GraphHeadings extends StatelessWidget {
  const GraphHeadings({
    super.key,
    required this.graph,
    required this.columns,
    required this.grouped,
    required this.onMenuClose,
  });

  final HistoryGraph graph;
  final HistoryColumns columns;
  final bool grouped;
  final VoidCallback onMenuClose;

  static const height = 24.0;

  void _openAt(MenuController menu, TapUpDetails d) => menu.open(position: d.localPosition);

  /// A click on the row is not outside its menu, so it doesn't close that by itself.
  void _close(MenuController menu) {
    if (menu.isOpen) menu.close();
  }

  @override
  Widget build(BuildContext context) => ColumnsMenu(
    columns: columns,
    onClose: onMenuClose,
    builder: (context, menu, shown) => Semantics(
      container: true, // apart from the menu's node
      child: Tooltip(positionDelegate: pointerTooltipPosition, 
        message: 'Right-click to show or hide columns',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _close(menu),
            onSecondaryTapUp: (d) => _openAt(menu, d),
            child: _bar(grouped ? HistoryColumns.grouped(shown) : shown),
          ),
        ),
      ),
    ),
  );

  Widget _bar(Set<HistoryColumn> on) => Container(
    height: height,
    padding: graphRowPadding.copyWith(left: grouped ? 0 : graphBarWidth),
    decoration: const BoxDecoration(
      color: C.surface,
      border: Border(bottom: BorderSide(color: C.border)),
    ),
    child: CustomMultiChildLayout(
      delegate: GraphRowLayout(on),
      children: [
        if (grouped)
          LayoutId(id: HistoryColumn.lanes, child: const SizedBox(width: groupedDotWidth))
        else if (on.contains(HistoryColumn.lanes))
          LayoutId(id: HistoryColumn.lanes, child: _lanes()),
        for (final column in on)
          if (column != HistoryColumn.lanes) LayoutId(id: column, child: _cell(column)),
      ],
    ),
  );

  /// The subject's heading is above the text, not above the merge icon's room.
  Widget _cell(HistoryColumn column) => column == HistoryColumn.subject
      ? Padding(padding: subjectIndent, child: _heading(column))
      : _heading(column);

  Widget _lanes() => SizedBox(
    width: lanesWidth(graph),
    child: Padding(padding: const EdgeInsets.only(left: 4), child: _heading(HistoryColumn.lanes)),
  );

  /// Aligned as the column's cells are.
  Widget _heading(HistoryColumn column) => Text(
    column.label,
    style: T.section,
    textAlign: column == HistoryColumn.date || column == HistoryColumn.hash ? TextAlign.right : TextAlign.left,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
}
