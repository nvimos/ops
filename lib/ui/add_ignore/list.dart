import 'package:material_ui/material_ui.dart';

import '../../state/add_ignore.dart';
import 'row.dart';

/// The rows with a header above the first row of each section. The list is built when the rows
/// change; a cursor move reaches each row through [selection], and only a row whose highlight
/// changed rebuilds ([_RowHighlight]).
class AddIgnoreList extends StatelessWidget {
  const AddIgnoreList({
    super.key,
    required this.rows,
    required this.items,
    required this.sectionCount,
    required this.selection,
    required this.cursor,
    required this.controller,
    required this.isSelected,
    required this.onTap,
    required this.onAdd,
    required this.onUntrack,
    required this.onIgnore,
    required this.onMenu,
    this.scrolls = true,
  });

  final List<AddIgnoreRow> rows;

  /// A header (section) before the first row of each section, else a row index; built by the state.
  final List<({AddIgnoreSection? header, int row})> items;
  final int Function(AddIgnoreSection) sectionCount;
  final Listenable selection;
  final int Function() cursor;
  final ScrollController controller;
  final bool Function(AddIgnoreRow) isSelected;
  final ValueChanged<int> onTap, onAdd, onUntrack, onIgnore;

  /// False while the wheel steps through the list: it must not scroll on its own then.
  final bool scrolls;

  /// A right click on a row, with where it happened.
  final void Function(int index, Offset at) onMenu;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: controller,
      physics: scrolls ? null : const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      itemExtentBuilder: (at, _) => items[at].header == null ? addIgnoreRowHeight : addIgnoreHeaderHeight,
      itemBuilder: (context, at) {
        final item = items[at];
        if (item.header != null) return SectionHeader(item.header!, sectionCount(item.header!));
        final i = item.row;
        final row = rows[i];
        return _RowHighlight(
          selection: selection,
          lit: () => (cursor: cursor() == i, selected: isSelected(row)),
          builder: (lit) => AddIgnoreRowTile(
            row: row,
            cursor: lit.cursor,
            selected: lit.selected,
            onTap: () => onTap(i),
            onAdd: () => onAdd(i),
            onUntrack: () => onUntrack(i),
            onIgnore: () => onIgnore(i),
            onMenu: (at) => onMenu(i, at),
          ),
        );
      },
    );
  }
}

typedef _Lit = ({bool cursor, bool selected});

/// One row's highlight: it listens to the selection notice and rebuilds its row only when the
/// cursor or the highlight came to it or left it. A move then rebuilds two rows, not every row on
/// screen with its buttons and tooltips (TASK-251).
class _RowHighlight extends StatefulWidget {
  const _RowHighlight({required this.selection, required this.lit, required this.builder});

  final Listenable selection;
  final _Lit Function() lit;
  final Widget Function(_Lit lit) builder;

  @override
  State<_RowHighlight> createState() => _RowHighlightState();
}

class _RowHighlightState extends State<_RowHighlight> {
  late _Lit _lit = widget.lit();

  @override
  void initState() {
    super.initState();
    widget.selection.addListener(_check);
  }

  @override
  void didUpdateWidget(_RowHighlight old) {
    super.didUpdateWidget(old);
    if (!identical(old.selection, widget.selection)) {
      old.selection.removeListener(_check);
      widget.selection.addListener(_check);
    }
    _lit = widget.lit();
  }

  @override
  void dispose() {
    widget.selection.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final now = widget.lit();
    if (now != _lit) setState(() => _lit = now);
  }

  @override
  Widget build(BuildContext context) => widget.builder(_lit);
}
