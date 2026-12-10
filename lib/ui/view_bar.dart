import 'package:material_ui/material_ui.dart';

import '../state/diff_prefs.dart';
import 'theme.dart';
import 'pointer_tooltip.dart';

/// The bar above the panes of Pull request and Changes: one button for each way to show the diff,
/// Unified, Split (side by side) and Merge. Z steps through them; v toggles Unified and Split. Merge
/// is for a merge with conflicts: without one its button is dimmed and does nothing.
///
/// A mode with sub views (History: the graph and the unmerged map) puts their buttons in [views],
/// in front of the diff buttons and apart from them; [diffShown] false dims Unified and Split while
/// the shown sub view has no diff.
class ViewBar extends StatelessWidget {
  const ViewBar({
    super.key,
    required this.layout,
    required this.mergeOpen,
    required this.onLayout,
    this.showTags = false,
    this.onTags,
    this.views = const [],
    this.diffShown = true,
  });

  final DiffLayout layout;

  /// The mode's sub view buttons ([ViewButton]s), first in the bar.
  final List<Widget> views;
  final bool diffShown;

  /// Pull request only: whether its pickers list tags, and the Tags button's tap; null: no button.
  final bool showTags;
  final VoidCallback? onTags;

  /// A merge with conflicts is open, so the Merge view has something to show.
  final bool mergeOpen;
  final ValueChanged<DiffLayout> onLayout;

  @override
  Widget build(BuildContext context) => Container(
    height: 34,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: const BoxDecoration(
      color: C.surface,
      border: Border(bottom: BorderSide(color: C.border)),
    ),
    child: Row(
      children: [
        ..._views(),
        Flexible(
          child: ViewButton(
            icon: Icons.subject,
            label: 'Unified',
            tip: 'Unified diff (v toggles with Split, Z steps through the views)',
            selected: layout == DiffLayout.unified,
            enabled: diffShown,
            onTap: () => onLayout(DiffLayout.unified),
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: ViewButton(
            icon: Icons.compare,
            label: 'Split',
            tip: 'Side by side: old and new next to each other (v, Z)',
            selected: layout == DiffLayout.sideBySide,
            enabled: diffShown,
            onTap: () => onLayout(DiffLayout.sideBySide),
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: ViewButton(
            icon: Icons.call_merge,
            label: 'Merge',
            tip: mergeOpen || layout == DiffLayout.conflict
                ? 'The merge with its conflicts (Z)'
                : 'Merge: only while a merge has conflicts',
            selected: layout == DiffLayout.conflict,
            enabled: mergeOpen || layout == DiffLayout.conflict,
            onTap: () => onLayout(DiffLayout.conflict),
          ),
        ),
        if (onTags != null) ..._tagsToggle(onTags!),
      ],
    ),
  );

  /// The sub views, each beside the next, then a divider before the diff buttons.
  List<Widget> _views() => [
    for (final v in views) ...[Flexible(child: v), const SizedBox(width: 4)],
    if (views.isNotEmpty) ...const [
      SizedBox(width: 4),
      SizedBox(height: 18, child: VerticalDivider(width: 1)),
      SizedBox(width: 8),
    ],
  ];

  /// Apart from the views: it is a switch of its own, not a fourth way to show the diff.
  List<Widget> _tagsToggle(VoidCallback onTap) => [
    const SizedBox(width: 8),
    const SizedBox(height: 18, child: VerticalDivider(width: 1)),
    const SizedBox(width: 8),
    Flexible(
      child: ViewButton(
        icon: Icons.sell_outlined,
        label: 'Tags',
        tip: showTags ? 'Leave the tags out of the base and head lists' : 'List the tags in the base and head pickers too',
        selected: showTags,
        onTap: onTap,
      ),
    ),
  ];
}

/// One view in the bar: icon and label, lit while [selected], the label part of the tap target.
class ViewButton extends StatelessWidget {
  const ViewButton({
    super.key,
    required this.icon,
    required this.label,
    required this.tip,
    required this.selected,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String label, tip;
  final bool selected, enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = !enabled ? C.faint : (selected ? C.text : C.muted);
    // Its own semantics node: a dimmed button has no tap, and its tooltip would merge with the
    // next one's, leaving a bubble without a parent.
    return Semantics(container: true, child: _tooltip(color));
  }

  Widget _tooltip(Color color) {
    return Tooltip(positionDelegate: pointerTooltipPosition,
      message: tip,
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: enabled ? onTap : null,
        mouseCursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? C.surface2 : null,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: selected ? C.accent : Colors.transparent),
          ),
          // With room for the icon and next to no text, the label and its gap go: icon only, and
          // the icon itself shrinks when even that does not fit (seven buttons in the narrowest bar).
          child: LayoutBuilder(
            builder: (context, box) => box.maxWidth < 15 + 6 + 20
                ? FittedBox(child: Icon(icon, size: 15, color: color))
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 15, color: color),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          style: T.small.copyWith(color: color),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
