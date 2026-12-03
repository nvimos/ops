import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'widgets.dart';

/// The bar that says a branch is behind its upstream and offers the fast-forward: "main is 3 behind
/// origin/main", a Fast-forward button and a close button. Dumb: it takes the values and emits
/// [onFastForward] and [onClose]; the view decides when to show it and what the buttons do.
class FastForwardBar extends StatelessWidget {
  const FastForwardBar({
    super.key,
    required this.branch,
    required this.upstream,
    required this.behind,
    required this.onFastForward,
    required this.onClose,
  });

  final String branch, upstream;
  final int behind;
  final VoidCallback onFastForward, onClose;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: const BoxDecoration(
      color: C.surface2,
      border: Border(bottom: BorderSide(color: C.border)),
    ),
    child: Row(
      children: [
        const Icon(Icons.arrow_downward, size: 15, color: C.accent),
        const SizedBox(width: 8),
        Expanded(child: Text('$branch is $behind behind $upstream', style: T.body, overflow: TextOverflow.ellipsis)),
        const SizedBox(width: 8),
        Tip('Move $branch forward to $upstream, no merge commit', child: SmallButton('Fast-forward', onPressed: onFastForward)),
        const SizedBox(width: 4),
        Semantics(
          container: true,
          child: IconAction(icon: Icons.close, tooltip: 'Hide this bar', onPressed: onClose),
        ),
      ],
    ),
  );
}
