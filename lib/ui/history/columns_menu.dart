import 'package:material_ui/material_ui.dart';

import '../../state/history.dart';
import '../widgets.dart';
import '../pointer_tooltip.dart';

/// Builds what a [ColumnsMenu] opens from, with the columns shown now.
typedef ColumnsMenuBuilder = Widget Function(BuildContext context, MenuController menu, Set<HistoryColumn> shown);

/// The columns menu: each column with a check mark; a click shows or hides it and the menu stays
/// open. The last one showing is checked and dimmed. [builder] makes what opens it (the button,
/// the heading row), in a semantics node of its own; [onClose] takes the keys back.
class ColumnsMenu extends StatelessWidget {
  const ColumnsMenu({super.key, required this.columns, required this.onClose, required this.builder});

  final HistoryColumns columns;
  final VoidCallback onClose;
  final ColumnsMenuBuilder builder;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: ValueListenableBuilder(
      valueListenable: columns,
      builder: (context, shown, _) => MenuAnchor(
        onClose: onClose,
        menuChildren: [for (final c in HistoryColumn.values) _item(c, shown.contains(c))],
        builder: (context, menu, _) => builder(context, menu, shown),
      ),
    ),
  );

  Widget _item(HistoryColumn c, bool on) {
    final last = columns.isLast(c);
    final what = c.label.toLowerCase();
    return Semantics(
      container: true,
      child: Tooltip(positionDelegate: pointerTooltipPosition, 
        message: last ? 'The last column stays' : (on ? 'Hide the $what' : 'Show the $what'),
        child: CheckboxMenuButton(
          value: on,
          closeOnActivate: false,
          style: const ButtonStyle(mouseCursor: WidgetStateMouseCursor.clickable),
          onChanged: last ? null : (_) => columns.toggle(c),
          child: Text(c.label),
        ),
      ),
    );
  }
}

/// The header's button for the [ColumnsMenu], which opens below it.
class ColumnsButton extends StatelessWidget {
  const ColumnsButton({super.key, required this.columns, required this.onClose});

  final HistoryColumns columns;
  final VoidCallback onClose;

  void _toggle(MenuController menu) => menu.isOpen ? menu.close() : menu.open();

  @override
  Widget build(BuildContext context) => ColumnsMenu(
    columns: columns,
    onClose: onClose,
    builder: (context, menu, _) => Semantics(
      container: true,
      child: IconAction(
        icon: Icons.view_column_outlined,
        tooltip: 'Pick the columns of the graph',
        onPressed: () => _toggle(menu),
      ),
    ),
  );
}
