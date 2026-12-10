import 'package:material_ui/material_ui.dart';

import '../../backend/repo_backend.dart';
import '../../state/history.dart';
import '../../state/merge_conflict.dart';
import '../confirm_dialog.dart';
import '../error_view.dart';
import '../merge_dialogs.dart';

/// Detach HEAD in the worktree that holds [branch] (its branch is then free to be merged into or
/// checked out elsewhere; its files and changes stay), then load the lanes again. A worktree with
/// uncommitted work asks first: that work is on no branch (a cleanup that removes worktrees would
/// take it, TASK-299), and what cannot be read is asked about too. An error is shown.
Future<void> detachLane(BuildContext context, HistoryState state, LaneBranch branch) async {
  final path = state.worktrees[branch.name];
  final backend = state.session.backend;
  if (path == null || backend == null) return;
  try {
    List<String>? work;
    try {
      work = worktreeWork(await backend.worktreeChanges(path));
    } catch (_) {
      work = null; // cannot be told (an older relay): ask
    }
    if (work == null || work.isNotEmpty) {
      if (!context.mounted) return;
      final shown = work == null ? '' : '\n\n${work.take(8).join('\n')}${work.length > 8 ? '\n… and ${work.length - 8} more' : ''}';
      final go = await confirm(
        context,
        title: 'Detach $path?',
        text: work == null
            ? 'Whether $path has uncommitted work could not be read.\n'
                'Detaching keeps the files, but any work there belongs to no branch.'
            : '$path has ${work.length} changed file${work.length == 1 ? '' : 's'} that are not committed.\n'
                'Detaching keeps them, but they will belong to no branch (${branch.name} is freed): '
                'a cleanup of worktrees could remove them.$shown',
        okLabel: 'Detach anyway',
        okTip: 'Detach HEAD in $path; ${branch.name} is free to be merged into',
      );
      if (!go || !context.mounted) return;
    }
    await backend.detachWorktree(path);
  } catch (e) {
    if (context.mounted) showActionError(context, '$e');
  }
  await state.loadUnmerged(force: true);
}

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
