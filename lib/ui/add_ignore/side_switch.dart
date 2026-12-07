import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../state/preview.dart';
import '../preview_pane.dart';
import '../side_pane.dart';
import '../theme.dart';
import '../widgets.dart';
import '../pointer_tooltip.dart';

/// The preview while the next file loads: what it showed stays, dimmed and not clickable, so the
/// pane is never blank between two files. Only this listens to [pending]; the pane is the same
/// [child] instance either way.
class StalePreview extends StatelessWidget {
  const StalePreview({super.key, required this.pending, required this.child});

  final ValueListenable<bool> pending;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: pending,
    child: child,
    builder: (context, stale, child) => IgnorePointer(
      ignoring: stale,
      child: Opacity(opacity: stale ? 0.45 : 1, child: child),
    ),
  );
}

/// The visible switch above the side pane: the ignore panes or the preview, remembered, and the
/// close button. The same views as `p` and `v`.
class AddIgnoreSideSwitch extends StatelessWidget {
  const AddIgnoreSideSwitch({
    super.key,
    required this.view,
    required this.preview,
    required this.ignoreFocus,
    required this.previewFocus,
    required this.onPick,
    required this.onRender,
    required this.onHide,
  });

  final SideView view;

  /// The preview's state while it is the view shown.
  final PreviewState? preview;

  /// The two switch buttons' places in the mode's Tab cycle.
  final FocusNode ignoreFocus, previewFocus;
  final ValueChanged<SideView> onPick;
  final ValueChanged<bool> onRender;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) => Container(
    height: 34,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    decoration: const BoxDecoration(
      color: C.surface2,
      border: Border(bottom: BorderSide(color: C.border)),
    ),
    child: Row(
      children: [
        Expanded(child: _tabs()),
        IconAction(icon: Icons.close, tooltip: 'Hide the pane (p or v)', onPressed: onHide),
      ],
    ),
  );

  /// The two buttons; a narrow pane cuts their labels short. The Preview button gets more room: its
  /// label is the longer one.
  Widget _tabs() => Row(
    children: [
      Flexible(
        flex: 4,
        child: _SideTab(
          label: 'Ignore rules',
          icon: Icons.rule,
          chosen: view == SideView.ignore,
          tip: 'The .gitignore files and their lines (p)',
          focusNode: ignoreFocus,
          onTap: () => onPick(SideView.ignore),
        ),
      ),
      const SizedBox(width: 6),
      Flexible(
        flex: 5,
        // its own semantics node, as the tab beside it (see _SideTab)
        child: Semantics(
          container: true,
          child: PreviewButton(
            state: preview,
            focusNode: previewFocus,
            onShow: () => onPick(SideView.preview),
            onRender: onRender,
          ),
        ),
      ),
    ],
  );
}

class _SideTab extends StatelessWidget {
  const _SideTab({
    required this.label,
    required this.icon,
    required this.chosen,
    required this.tip,
    required this.focusNode,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool chosen;
  final String tip;
  final FocusNode focusNode;
  final VoidCallback onTap;

  /// Its own semantics node: the two tabs' tooltips would merge into one parent node, which keeps
  /// only the first tooltip's overlay link, and the other bubble would be an orphan node the Windows
  /// accessibility bridge rejects (see `test/support/tooltip_semantics.dart`).
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Tooltip(positionDelegate: pointerTooltipPosition, 
      message: tip,
      child: SmallButton(label, icon: icon, primary: chosen, onPressed: onTap, focusNode: focusNode),
    ),
  );
}
