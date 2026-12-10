import 'package:material_ui/material_ui.dart';

import '../../backend/models.dart';
import '../../state/history.dart';
import '../theme.dart';
import '../widgets.dart';
import 'graph_list.dart';

/// The worktrees of this repository as a table: the branch each has checked out as a pill, as the
/// graph draws it (a detached HEAD is a muted pill with its hash), and the folder. The main checkout
/// first, then the others by branch. Loading, an error, or the table.
class WorktreesView extends StatelessWidget {
  const WorktreesView({super.key, required this.state});

  final HistoryState state;

  @override
  Widget build(BuildContext context) {
    final error = state.worktreeError;
    if (error != null) return _Error(message: error, onRetry: () => state.loadUnmerged(force: true));
    final list = sortedWorktrees(state.worktreeList);
    if (list.isEmpty) {
      return state.unmergedLoading || state.loading ? const Center(child: Spinner()) : const Empty('No worktrees');
    }
    return Column(
      children: [
        const _Heading(),
        const Divider(height: 1, color: C.border),
        Expanded(
          child: ListView.separated(
            itemCount: list.length,
            separatorBuilder: (_, _) => const Divider(height: 1, color: C.border),
            itemBuilder: (context, i) => _Row(worktree: list[i], base: state.lanesMap?.base),
          ),
        ),
      ],
    );
  }
}

/// The main checkout first, then the linked worktrees by branch name, those without a branch last.
List<Worktree> sortedWorktrees(List<Worktree> list) {
  final sorted = [...list];
  int rank(Worktree w) => w.isMain ? 0 : (w.branch == null ? 2 : 1);
  sorted.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : (a.branch ?? a.path).toLowerCase().compareTo((b.branch ?? b.path).toLowerCase());
  });
  return sorted;
}

/// Two columns, the pills narrower than the paths: the same split in the heading and in every row.
const _leftFlex = 2, _rightFlex = 5;
const _rowPadding = EdgeInsets.symmetric(horizontal: 12, vertical: 6);

class _Heading extends StatelessWidget {
  const _Heading();

  @override
  Widget build(BuildContext context) => Padding(
    padding: _rowPadding,
    child: Row(
      children: [
        Expanded(flex: _leftFlex, child: Text('BRANCH', style: T.small)),
        Expanded(flex: _rightFlex, child: Text('PATH', style: T.small)),
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.worktree, required this.base});

  final Worktree worktree;

  /// The default branch, which takes the accent as in the graph.
  final String? base;

  String get _tip {
    final w = worktree;
    final what = w.branch == null ? 'detached at ${w.head}' : 'branch ${w.branch}';
    return '${w.isMain ? 'The main checkout' : 'A linked worktree'}: $what\n${w.path}';
  }

  @override
  Widget build(BuildContext context) {
    final w = worktree;
    return Padding(
      padding: _rowPadding,
      child: Row(
        children: [
          Expanded(
            flex: _leftFlex,
            child: Align(alignment: Alignment.centerLeft, child: _pill()),
          ),
          Expanded(
            flex: _rightFlex,
            child: SelectableText(w.path, style: T.code.copyWith(fontSize: 11.5, color: C.muted), maxLines: 1),
          ),
        ],
      ),
    );
  }

  Widget _pill() {
    final w = worktree;
    final branch = w.branch;
    if (branch == null) return LabelPill('detached ${w.head}', color: C.muted, note: _tip);
    return LabelPill(branch, color: branch == base ? C.accent : branchColor(branch), note: _tip);
  }
}

class _Error extends StatelessWidget {
  const _Error({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, style: T.small, textAlign: TextAlign.center),
          const SizedBox(height: 10),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}
