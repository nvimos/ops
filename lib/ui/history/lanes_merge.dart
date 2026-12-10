import 'package:material_ui/material_ui.dart';

import '../../backend/repo_backend.dart';
import '../../state/history.dart';
import '../../state/merge_conflict.dart';
import '../merge_dialogs.dart';

/// Merge [branch] into the branch it is stacked on (the base for one off the base), the way Merge
/// does in the Pull request mode: the same checks and questions ([mergeWithChoices]: an unsaved
/// buffer on a merged file, my edits in the files it changes, a base that moved, a merge that waits,
/// a conflict). Afterwards the history and the lanes are loaded again, where the branch is gone.
Future<void> mergeLane(BuildContext context, HistoryState state, LaneBranch branch) async {
  final base = branch.parentName;
  if (base == null) return;
  final head = branch.name;
  final x = state.session.conflicts;
  Future<MergeResult> run(MergeHow how) => x.merge(base, head, how: how);
  await mergeWithChoices(
    context,
    MergeFlow(
      base: base,
      head: head,
      controller: x,
      check: () => x.check(base, head),
      run: run,
      rebase: () => x.rebaseBeside(base, head),
      again: run,
    ),
  );
  await state.refresh();
}
