import 'package:material_ui/material_ui.dart';

import '../state/session.dart';
import 'mode_rail.dart' show Mode;
import 'theme.dart';
import 'pointer_tooltip.dart';

/// The strip across the top of the mode area, right of the rail: the Active Directory and the
/// current branch. One widget for every mode that works on the repository ([modes]); it listens to
/// the session itself, so a branch switch rebuilds only this strip.
class ActiveDirHeader extends StatelessWidget {
  const ActiveDirHeader({super.key});

  /// The modes that show it: the ones about the repository's files and history.
  static const modes = {Mode.pullRequest, Mode.changes, Mode.addIgnore, Mode.history, Mode.log};

  static const height = 30.0;

  /// The branch to show: the one a checkout is going to, with "…" until the repository reports it
  /// as the head; else the head. Detached: the remote branch a detach in the app went to
  /// ([detachedAt]), else the short sha the repository reports ([detached]).
  static String? branchLabel(String? head, String? switchingTo, {String? detachedAt, String? detached}) =>
      switchingTo != null && switchingTo != head
      ? '$switchingTo…'
      : detachedAt != null
      ? 'detached at $detachedAt'
      : head ?? (detached != null ? 'detached at $detached' : null);

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([s.switchingTo, s.detachedAt]),
      builder: (context, _) => _strip(s),
    );
  }

  Widget _strip(Session s) {
    final repo = s.repo;
    final dir = repo?.cwd ?? '';
    final head = branchLabel(repo?.head, s.switchingTo.value, detachedAt: s.detachedAt.value, detached: repo?.detached);
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        color: C.surface,
        border: Border(bottom: BorderSide(color: C.border)),
      ),
      child: Row(
        children: [
          if (dir.isNotEmpty) _HeaderItem(icon: Icons.folder_outlined, iconColor: C.folder, text: dir, tip: 'Active Directory'),
          if (head != null) _HeaderItem(icon: Icons.call_split, iconColor: C.muted, text: head, tip: 'Current branch'),
        ],
      ),
    );
  }
}

class _HeaderItem extends StatelessWidget {
  const _HeaderItem({required this.icon, required this.iconColor, required this.text, required this.tip});

  final IconData icon;
  final Color iconColor;
  final String text, tip;

  static final _style = T.small.copyWith(color: C.text);

  @override
  Widget build(BuildContext context) => Flexible(
    child: Padding(
      padding: const EdgeInsets.only(right: 20),
      child: Semantics(
        container: true, // its own node, so the tooltip's bubble keeps its parent
        child: Tooltip(positionDelegate: pointerTooltipPosition, 
          message: tip,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: iconColor),
              const SizedBox(width: 6),
              Flexible(child: Text(text, style: _style, overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
      ),
    ),
  );
}
