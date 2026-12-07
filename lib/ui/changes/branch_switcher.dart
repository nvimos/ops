import 'package:material_ui/material_ui.dart';

import '../../backend/models.dart';
import '../../state/branch_picker.dart' show PickMode;
import '../../state/picker_focus.dart';
import '../../state/session.dart';
import '../branch_picker.dart';
import '../theme.dart';

/// The branch switcher at the top of Changes: the current branch in a picker that lists the local
/// branches (the same field as the base and head of Pull request, but it only takes listed
/// branches, and a pick checks the branch out).
class BranchSwitcher extends StatelessWidget {
  const BranchSwitcher({
    super.key,
    required this.branch,
    required this.names,
    required this.focus,
    required this.next,
    required this.onPick,
    required this.session,
    required this.onPickRemote,
    this.openList,
  });

  final String branch;
  final List<String> names;
  final PickerFocusNode focus;
  final FocusNode next;
  final ValueChanged<String> onPick;
  final Session session;

  /// A remote branch was picked (TASK-260 checks it out).
  final ValueChanged<RemoteBranch> onPickRemote;
  final Listenable? openList;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.border))),
    child: BranchPicker(
      value: branch,
      names: names,
      focus: focus,
      next: next,
      onPick: onPick,
      mode: PickMode.act,
      fold: true,
      openList: openList,
      loadRemotes: remoteLoaderOf(session),
      fetchRemotes: remoteFetcherOf(session),
      onPickRemote: onPickRemote,
    ),
  );
}
