import 'package:material_ui/material_ui.dart';

import '../../backend/models.dart';
import '../../state/history.dart';
import '../../state/prefs.dart';
import '../../state/session.dart';
import '../error_view.dart';
import '../theme.dart';
import '../widgets.dart';
import 'graph_list.dart';

/// The worktrees of this repository as a table: the branch each has checked out as a pill, as the
/// graph draws it (a detached HEAD is a muted pill with its hash), and the folder. The main checkout
/// first, then the others by branch. The open one is marked as in Repos (accent bar, current-row background, "Active Directory"). All the text can be selected; a click on a row makes that
/// worktree the open folder (local mode), so this is where the worktree is switched. The open one
/// has the accent bar.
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
    final open = sameFolder(state.session.repo?.root ?? '');
    // A `Text` under a selection area brings the I-beam; the style's cursor replaces it, so the
    // text of a row shows the pointing hand like the row (the heading is no button, see _Heading).
    return SelectionArea(
      child: DefaultSelectionStyle(
        mouseCursor: SystemMouseCursors.click,
        child: Column(
        children: [
          const _Heading(),
          const Divider(height: 1, color: C.border),
          Expanded(
            child: ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, _) => const Divider(height: 1, color: C.border),
              itemBuilder: (context, i) => _Row(
                worktree: list[i],
                base: state.lanesMap?.base,
                active: open(list[i].path),
                onOpen: () => _open(context, list[i]),
              ),
            ),
          ),
        ],
        ),
      ),
    );
  }

  /// Make [w] the open folder. Only the local backend opens a folder in place; with Neovim the
  /// session is that Neovim's, which the Repos mode starts afresh.
  Future<void> _open(BuildContext context, Worktree w) async {
    final session = state.session;
    if (session.kind != BackendKind.local) {
      showActionError(context, 'Switching worktree needs the local backend (open ${w.path} from Repos)');
      return;
    }
    await session.openFolder(w.path);
    if (session.conn != Conn.connected && context.mounted) showActionError(context, session.error);
  }
}

/// Whether a folder is [a]: slashes, a trailing one and case (Windows) do not tell them apart.
bool Function(String) sameFolder(String a) {
  String norm(String p) => p.replaceAll(r'\', '/').replaceAll(RegExp(r'/+$'), '').toLowerCase();
  final na = norm(a);
  return (b) => na.isNotEmpty && na == norm(b);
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
const _leftFlex = 2, _rightFlex = 5, _labelWidth = 110.0;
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
        const SizedBox(width: _labelWidth),
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.worktree, required this.base, required this.active, required this.onOpen});

  final Worktree worktree;

  /// The default branch, which takes the accent as in the graph.
  final String? base;

  /// This is the folder the app has open.
  final bool active;
  final VoidCallback onOpen;

  String get _tip {
    final w = worktree;
    final what = w.branch == null ? 'detached at ${w.head}' : 'branch ${w.branch}';
    return '${w.isMain ? 'The main checkout' : 'A linked worktree'}: $what\n${w.path}';
  }

  @override
  Widget build(BuildContext context) {
    final w = worktree;
    return Tip(
      active ? 'Open now\n$_tip' : 'Click to open this worktree\n$_tip',
      child: HoverRow(
        onTap: onOpen,
        selected: active,
        selectedColor: C.current,
        bar: active ? C.accent : Colors.transparent,
        child: Row(
          children: [
            Expanded(
              flex: _leftFlex,
              child: Align(alignment: Alignment.centerLeft, child: _pill()),
            ),
            Expanded(
              flex: _rightFlex,
              child: Text(w.path, style: T.code.copyWith(fontSize: 11.5, color: C.muted), maxLines: 1),
            ),
            SizedBox(
              width: _labelWidth,
              child: Text(
                active ? 'Active Directory' : '',
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.tiny.copyWith(color: C.accent),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill() {
    final w = worktree;
    final branch = w.branch;
    if (branch == null) return Pill('detached ${w.head}', color: C.muted, maxLines: 1);
    return Pill(branch, color: branch == base ? C.accent : branchColor(branch), maxLines: 1);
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
          SelectableText(message, style: T.small, textAlign: TextAlign.center),
          const SizedBox(height: 10),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}
