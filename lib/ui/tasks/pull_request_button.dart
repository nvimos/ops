import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets.dart';
import '../pointer_tooltip.dart';

/// Opens the review of a task's or proposal's branch. One branch: at once; several: a menu of
/// them, in the order given. The caller leaves the button out when there is none.
class PullRequestButton extends StatelessWidget {
  const PullRequestButton({super.key, required this.branches, required this.onPick});

  final List<String> branches;
  final ValueChanged<String> onPick;

  Future<void> _press(BuildContext context) async {
    if (branches.length == 1) return onPick(branches.single);
    final box = context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(Offset(0, box.size.height));
    final picked = await showMenu<String>(
      context: context,
      color: C.surface2,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      items: [
        for (final b in branches)
          PopupMenuItem(
            value: b,
            height: 32,
            mouseCursor: SystemMouseCursors.click,
            child: Text(b, style: T.body, overflow: TextOverflow.ellipsis),
          ),
      ],
    );
    if (picked != null) onPick(picked);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Tooltip(positionDelegate: pointerTooltipPosition, 
      message: branches.length == 1
          ? 'Review ${branches.single} in Pull request'
          : 'Pick one of ${branches.length} branches to review in Pull request',
      child: SmallButton('Pull request', icon: Icons.call_split, onPressed: () => _press(context)),
    ),
  );
}
