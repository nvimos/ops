import 'package:material_ui/material_ui.dart';

import '../../state/history.dart';
import '../theme.dart';
import '../widgets.dart';

/// "30 days ▾": the label steps to the next wider range (from the full history back to 30 days),
/// the ▾ opens a menu with all of them.
class RangeSplitButton extends StatelessWidget {
  const RangeSplitButton({super.key, required this.range, required this.onStep, required this.onPick});

  final HistoryRange range;
  final VoidCallback onStep;
  final ValueChanged<HistoryRange> onPick;

  Future<void> _menu(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final at = box.localToGlobal(Offset(0, box.size.height));
    final picked = await showMenu<HistoryRange>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      items: [
        for (final r in HistoryRange.values)
          PopupMenuItem(
            value: r,
            mouseCursor: SystemMouseCursors.click,
            child: Text(r.label, style: r == range ? T.body.copyWith(color: C.accent) : T.body),
          ),
      ],
    );
    if (picked != null) onPick(picked);
  }

  @override
  Widget build(BuildContext context) => Container(
    height: 26,
    decoration: BoxDecoration(
      border: Border.all(color: C.border),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: _part(
            tooltip: 'Show ${range.next.label} (t)',
            onTap: onStep,
            child: Text(
              range.label,
              style: T.small.copyWith(color: C.text),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        Container(width: 1, color: C.border),
        Builder(
          builder: (context) => _part(
            tooltip: 'Pick a range',
            onTap: () => _menu(context),
            child: const Icon(Icons.arrow_drop_down, size: 16, color: C.muted),
          ),
        ),
      ],
    ),
  );

  Widget _part({required String tooltip, required VoidCallback onTap, required Widget child}) => Semantics(
    container: true,
    child: Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 7), child: Center(widthFactor: 1, child: child)),
        ),
      ),
    ),
  );
}

/// The graph's header content: the title gets what the actions leave, so in a narrow pane the title
/// is cut short first, then the range label. Layout only: a drag of the divider rebuilds nothing.
class HistoryHeaderBar extends StatelessWidget {
  const HistoryHeaderBar({super.key, required this.title, required this.actions});

  final String title;

  /// A row as wide as it needs to be; its [Flexible] children give way when there is less room.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => CustomMultiChildLayout(
    delegate: _HeaderLayout(),
    children: [
      LayoutId(id: _HeaderPart.title, child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      LayoutId(id: _HeaderPart.actions, child: Row(mainAxisSize: MainAxisSize.min, children: actions)),
    ],
  );
}

enum _HeaderPart { title, actions }

class _HeaderLayout extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    final actions = layoutChild(_HeaderPart.actions, BoxConstraints.loose(size));
    final left = size.width - actions.width;
    final title = layoutChild(_HeaderPart.title, BoxConstraints.loose(Size(left, size.height)));
    positionChild(_HeaderPart.title, Offset(0, (size.height - title.height) / 2));
    positionChild(_HeaderPart.actions, Offset(left, (size.height - actions.height) / 2));
  }

  @override
  bool shouldRelayout(_HeaderLayout oldDelegate) => false;
}

/// Shows or hides the commit detail; with room for one side only it goes to the detail. Listens to
/// what decides that, so neither the header nor the graph is rebuilt for it.
class DetailToggle extends StatelessWidget {
  const DetailToggle({super.key, required this.state});

  final HistoryState state;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([state.panes.detailOn, state.panes.fit, state.pane]),
    builder: (context, _) => ToggleAction(
      icon: Icons.vertical_split_outlined,
      on: state.detailShown,
      tooltip: state.detailShown ? 'Hide the commit detail' : 'Show the commit detail (Right)',
      onPressed: state.toggleDetail,
    ),
  );
}

/// The columns menu: each column with a check mark; a click shows or hides it and the menu stays
/// open. The last one showing is checked and dimmed. [onClose] takes the keys back.
class ColumnsButton extends StatelessWidget {
  const ColumnsButton({super.key, required this.columns, required this.onClose});

  final HistoryColumns columns;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: ValueListenableBuilder(
      valueListenable: columns,
      builder: (context, shown, _) => MenuAnchor(
        onClose: onClose,
        menuChildren: [for (final c in HistoryColumn.values) _item(c, shown.contains(c))],
        builder: (context, menu, _) => Semantics(
          container: true,
          child: IconAction(
            icon: Icons.view_column_outlined,
            tooltip: 'Pick the columns of the graph',
            onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          ),
        ),
      ),
    ),
  );

  Widget _item(HistoryColumn c, bool on) {
    final last = columns.isLast(c);
    final what = c.label.toLowerCase();
    return Semantics(
      container: true,
      child: Tooltip(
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

/// A two-state icon button: lit while [on].
class ToggleAction extends StatelessWidget {
  const ToggleAction({super.key, required this.icon, required this.on, required this.tooltip, required this.onPressed});

  final IconData icon;
  final bool on;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    toggled: on,
    child: IconAction(icon: icon, tooltip: tooltip, onPressed: onPressed, color: on ? C.accent : C.muted),
  );
}

/// The filters: text over subjects, authors and hashes; a path; the stack shown alone.
class HistoryFilterBar extends StatelessWidget {
  const HistoryFilterBar({
    super.key,
    required this.query,
    required this.path,
    required this.queryFocus,
    required this.pathFocus,
    required this.stackRoot,
    required this.onQuery,
    required this.onPath,
    required this.onClearStack,
    required this.onDone,
  });

  final TextEditingController query, path;
  final FocusNode queryFocus, pathFocus;
  final String? stackRoot;
  final ValueChanged<String> onQuery, onPath;
  final VoidCallback onClearStack, onDone;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.border))),
    child: Row(
      children: [
        Expanded(flex: 3, child: _field(query, queryFocus, Icons.search, 'Message, author or hash (/)', onQuery, live: true)),
        const SizedBox(width: 8),
        Expanded(flex: 2, child: _field(path, pathFocus, Icons.folder_outlined, 'Path (p)', onPath, live: false)),
        if (stackRoot != null) ...[
          const SizedBox(width: 8),
          Flexible(flex: 2, child: StackChip(root: stackRoot!, onClear: onClearStack)),
        ],
      ],
    ),
  );

  /// [live]: filters on every letter; else on Enter (a path asks git) and when cleared.
  Widget _field(
    TextEditingController c,
    FocusNode f,
    IconData icon,
    String hint,
    ValueChanged<String> onChanged, {
    required bool live,
  }) => ClearOnAltX(
    controller: c,
    onCleared: onChanged,
    child: TextField(
      controller: c,
      focusNode: f,
      style: T.body,
      decoration: InputDecoration(
        isDense: true,
        prefixIcon: Icon(icon, size: 15, color: C.muted),
        prefixIconConstraints: const BoxConstraints(minWidth: 28),
        suffixIcon: ClearButton(controller: c, onCleared: onChanged),
        suffixIconConstraints: ClearButton.constraints,
        hintText: hint,
      ),
      onChanged: live ? onChanged : _clearedOnly(onChanged),
      onSubmitted: (v) {
        onChanged(v);
        onDone();
      },
    ),
  );

  static ValueChanged<String> _clearedOnly(ValueChanged<String> f) => (v) {
    if (v.isEmpty) f(v);
  };
}

/// "only stack PR-a ×": the stack filter, with its way back.
class StackChip extends StatelessWidget {
  const StackChip({super.key, required this.root, required this.onClear});

  final String root;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(child: Pill('only stack $root', color: C.accent, maxLines: 1)),
      Semantics(
        container: true,
        child: IconAction(icon: Icons.close, tooltip: 'Show every stack again (f)', onPressed: onClear),
      ),
    ],
  );
}
