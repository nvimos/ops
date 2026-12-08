import 'dart:async';
import 'package:material_ui/material_ui.dart';

import '../backend/models.dart';
import '../state/pr.dart';
import '../state/review_marks.dart';
import '../state/session.dart';
import '../tasks/commit_marks.dart';
import '../tasks/model.dart';
import '../tasks/workspace.dart';
import '../backend/repo_backend.dart' show CheckoutHow;
import 'branch_picker.dart';
import 'changes/checkout_guard.dart';
import 'conflict_view.dart';
import 'dates.dart';
import 'diff_view.dart';
import 'error_view.dart';
import 'fast_forward_bar.dart';
import 'file_tree.dart';
import 'list_pair_view.dart';
import 'mark_chip.dart';
import 'merge_dialogs.dart';
import 'resizable_pane.dart';
import 'page_step.dart';
import 'rebase_guard.dart';
import 'reveal.dart';
import 'tasks/review_panel.dart';
import 'theme.dart';
import 'view_bar.dart';
import 'wheel_mode.dart';
import 'widgets.dart';
import 'pointer_tooltip.dart';

/// Two revisions as a pull request: pickers, changed files and commits on the left, the diff on
/// the right, like GitHub's "Files changed" tab.
///
/// Page: owns the event handlers; [PrState] does the work, the parts below only show it.
class PrView extends StatefulWidget {
  const PrView({
    super.key,
    this.state,
    this.reviewing,
    this.workspace,
    this.onStopReview,
    this.onOpenTask,
    this.onOpenChange,
    this.paneFocus,
  });

  /// Shared state (the Tasks mode opens a review for a branch); created here when null.
  final PrState? state;

  /// The task being reviewed (from the Tasks mode), and the workspace it lives in.
  final Task? reviewing;
  final Workspace? workspace;
  final VoidCallback? onStopReview;
  final void Function(String id)? onOpenTask;

  /// Opens the proposal in a folder (`openspec/changes/<id>`).
  final void Function(String dir)? onOpenChange;

  /// Shell focus for the list panes; Escape from a closed head/base picker lands here.
  final FocusNode? paneFocus;

  @override
  State<PrView> createState() => _PrViewState();
}

class _PrViewState extends State<PrView> {
  PrState? _own;
  PrState get _pr => widget.state ?? _own!;

  /// The tasks and proposals the commits name; made again for another state or workspace.
  ReviewMarks? _marks;
  ReviewLinks get _links => (marks: _marks!, onOpen: _openMark);

  void _followMarks() {
    if (_marks?.pr == _pr && _marks?.workspace == widget.workspace) return;
    _marks?.dispose();
    _marks = ReviewMarks(_pr, widget.workspace);
  }

  void _openMark(MarkRef m) {
    final target = m.target;
    if (target == null) return;
    m.kind == MarkKind.task ? widget.onOpenTask?.call(target) : widget.onOpenChange?.call(target);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.state == null) _own ??= PrState(SessionScope.read(context));
    _followMarks();
  }

  @override
  void didUpdateWidget(PrView old) {
    super.didUpdateWidget(old);
    if (widget.state == null) _own ??= PrState(SessionScope.read(context));
    _followMarks();
  }

  @override
  void dispose() {
    _marks?.dispose();
    _own?.dispose();
    super.dispose();
  }

  void _report(String? err) {
    if (mounted) showActionError(context, err);
  }

  /// The bar's button: for the checked-out branch, the guard of a switch asks first when something
  /// would be lost (Cancel leaves everything); another branch just moves.
  Future<void> _fastForward(FastForwardOffer o) async =>
      _report(await _pr.fastForward(o.branch, ask: (files) => _askFastForward(o, files)));

  Future<({CheckoutHow? how})?> _askFastForward(FastForwardOffer o, List<StatusFile> files) async => mounted
      ? guardCheckout(context, _pr.session, o.branch, upstream: o.upstream, files: files, report: _report)
      : null;

  Future<void> _jump(int line, bool isOld) async => _report(await _pr.openInNeovim(line, isOld: isOld));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _pr,
      builder: (context, _) {
        final t = widget.reviewing;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (t != null) _ReviewBanner(task: t, onOpenTask: widget.onOpenTask, onDone: widget.onStopReview),
            ViewBar(
              layout: _pr.layout,
              mergeOpen: _pr.conflicts.current != null,
              onLayout: _pr.setLayout,
              showTags: _pr.showTags,
              onTags: _pr.toggleTags,
            ),
            for (final o in _pr.fastForwards)
              FastForwardBar(
                key: ValueKey('ff-${o.branch}'),
                branch: o.branch,
                upstream: o.upstream,
                behind: o.behind,
                onFastForward: () => _fastForward(o),
                onClose: () => _pr.closeFastForward(o),
              ),
            MarksHeader(links: _links),
            Expanded(child: _columns(t)),
          ],
        );
      },
    );
  }

  static const _minSidebar = 280.0, _maxSidebar = 360.0; // the least a pane may be dragged to, 120%

  /// The narrowest sidebar that shows every file, folder, commit and picker value in full.
  double _autoWidth() {
    final p = _pr;
    final key = (p.diff, p.commits, p.base, p.head, p.collapsedDirs.join('\n'));
    if (key != _widthOf) {
      _widthOf = key;
      _width = _measureWidth();
    }
    return _width;
  }

  /// What [_autoWidth] was worked out for: it measures every row's text, so it runs only when the
  /// diff, the commits, the pickers or the folded folders change, not on a step.
  Object? _widthOf;
  double _width = _minSidebar;

  double _measureWidth() {
    final files = [
      for (final f in _pr.diff?.files ?? const <DiffFile>[])
        TreeFile(path: f.path, status: f.status, additions: f.additions, deletions: f.deletions),
    ];
    final adds = files.fold<int>(0, (n, f) => n + f.additions);
    final dels = files.fold<int>(0, (n, f) => n + f.deletions);
    final pickers = [
      for (final n in [_pr.base, _pr.head]) 24 + 50 + textWidth(n ?? '', T.body),
    ];
    return paneWidth(
      [
        ...fileTreeWidths(files, _pr.collapsedDirs),
        ...commitWidths(_pr.commits),
        headerWidth('FILES CHANGED', '${files.length}', extra: '+$adds −$dels', actions: 2),
        headerWidth('COMMITS', '${_pr.commits.length}', actions: 1),
        ...pickers,
      ],
      least: _minSidebar,
      most: _maxSidebar,
    );
  }

  Widget _columns(Task? t) => Row(
    children: [
      ResizablePane(
        autoWidth: _autoWidth(),
        minWidth: _minSidebar,
        child: _Sidebar(pr: _pr, links: _links, paneFocus: widget.paneFocus),
      ),
      // The diff pane listens to a step on its own; the rest of the view stays.
      Expanded(
        child: ListenableBuilder(
          listenable: _pr.preview,
          builder: (context, _) => _PrMain(pr: _pr, onLine: _pr.session.hasEditor ? _jump : null),
        ),
      ),
      if (t != null && widget.workspace != null) ...[
        const VerticalDivider(width: 1),
        SizedBox(
          width: 300,
          child: ReviewPanel(ws: widget.workspace!, taskId: t.id, onOpenTask: widget.onOpenTask, onError: _report),
        ),
      ],
    ],
  );
}

// Organisms ---------------------------------------------------------------------------------------

/// The diff of the selected file, or what to do first.
class _PrMain extends StatelessWidget {
  const _PrMain({required this.pr, this.onLine});

  final PrState pr;
  final OnDiffLine? onLine;

  @override
  Widget build(BuildContext context) {
    final f = pr.selectedFile;
    if (pr.layout == DiffLayout.conflict) return ConflictPane(controller: pr.conflicts);
    if (pr.error != null) return ErrorPane(pr.error!, onRetry: pr.refresh);
    if (pr.base == pr.head) return const Empty('Pick two different revisions.');
    if (pr.diff == null) return Empty(pr.loading ? 'Loading…' : 'No diff.');
    if (pr.diff!.files.isEmpty) return const Empty('No changes between these revisions.');
    if (f == null) return const Empty('Pick a file.');
    return Listener(
      onPointerDown: (_) => pr.clickPane(PrPane.diff),
      child: _diff(f),
    );
  }

  Widget _diff(DiffFile f) {
    return DiffView(
      file: f,
      sideBySide: pr.layout == DiffLayout.sideBySide,
      wrap: pr.wrap,
      hunkHeaders: pr.hunkHeaders,
      hunk: pr.hunk,
      scroll: pr.diffScroll,
      onLine: onLine,
      headerActions: [
        IconToggle(icon: Icons.tag, tip: 'Hunk headers (zh)', on: pr.hunkHeaders, onTap: pr.toggleHunkHeaders),
        IconToggle(icon: Icons.wrap_text, tip: 'Line wrapping (zw)', on: pr.wrap, onTap: pr.toggleWrap),
      ],
    );
  }
}

/// Across the top while reviewing a task's branch: the task and "Done reviewing".
class _ReviewBanner extends StatelessWidget {
  const _ReviewBanner({required this.task, required this.onOpenTask, required this.onDone});

  final Task task;
  final void Function(String id)? onOpenTask;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) => Container(
    color: C.surface2,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    child: Row(
      children: [
        const Icon(Icons.task_alt, size: 15, color: C.accent),
        const SizedBox(width: 8),
        InkWell(
          onTap: onOpenTask == null ? null : () => onOpenTask!(task.id),
          child: Text(task.id, style: const TextStyle(fontSize: 12, fontFamily: mono, color: C.accent)),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(task.title, style: T.body, overflow: TextOverflow.ellipsis)),
        SmallButton('Done reviewing', onPressed: onDone),
      ],
    ),
  );
}

/// The left pane: pickers on top, then the files and commits lists.
class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.pr, required this.links, this.paneFocus});

  final PrState pr;
  final ReviewLinks links;
  final FocusNode? paneFocus;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PrPickers(pr: pr, paneFocus: paneFocus),
      const Divider(height: 1),
      Expanded(child: _Lists(pr: pr, links: links)),
    ],
  );
}

/// The line between the pickers: Swap in the label column, between the "base" and "head" labels,
/// and the merge actions in line with the fields (more can follow).
class ActionsLine extends StatelessWidget {
  const ActionsLine({super.key, required this.pr});

  final PrState pr;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: BranchPicker.labelWidth,
        child: Center(
          child: IconButton(
            tooltip: 'Swap (gs)',
            iconSize: 16,
            visualDensity: VisualDensity.compact,
            onPressed: pr.swap,
            icon: const Icon(Icons.swap_vert, color: C.muted),
          ),
        ),
      ),
      Tip(
        pr.integrateBlock ?? 'Merge head into base: a merge commit on base, local only',
        child: SmallButton('merge', icon: Icons.merge, onPressed: pr.canMerge ? () => mergeBranches(context, pr) : null),
      ),
      const SizedBox(width: 8),
      Tip(
        pr.integrateBlock ?? 'Rebase head onto base: head\'s commits replayed on top of base, local only',
        child: SmallButton('rebase', icon: Icons.low_priority, onPressed: pr.canRebase ? () => rebaseBranch(context, pr) : null),
      ),
    ],
  );
}

/// Rebase head onto base, asked only when it would take ignored files (a conflict is undone);
/// say what happened.
Future<void> rebaseBranch(BuildContext context, PrState pr) async {
  final (base, head) = (pr.base!, pr.head!);
  if (!await guardRebase(context, pr.session.backend, base, head) || !context.mounted) return;
  final r = await pr.rebase();
  if (!context.mounted) return;
  if (r.error != null) return showActionError(context, r.error!);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(r.upToDate ? '$head is already on top of $base' : 'Rebased $head onto $base'),
        duration: const Duration(seconds: 3),
      ),
    );
}

/// Merge head into base (lib/ui/merge_dialogs.dart): asks first when the merge changes files I am
/// editing or that have unsaved buffers, offers a rebase beside the checkout when base moved
/// meanwhile, says what happened.
Future<void> mergeBranches(BuildContext context, PrState pr) => mergeWithChoices(
  context,
  MergeFlow(
    base: pr.base!,
    head: pr.head!,
    controller: pr.conflicts,
    check: pr.mergeCheck,
    run: (how) => pr.merge(how: how),
    rebase: pr.rebaseBeside,
    again: (how) => pr.merge(how: how),
  ),
);

class PrPickers extends StatelessWidget {
  const PrPickers({super.key, required this.pr, this.paneFocus});

  final PrState pr;

  /// Escape from a closed picker lands here (shell list focus), not the unlabeled modal scope.
  final FocusNode? paneFocus;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BranchPicker(
          label: 'base',
          value: pr.base,
          names: pr.baseNames,
          tags: pr.tags.toSet(),
          focus: pr.baseFocus,
          next: pr.headFocus,
          leave: paneFocus,
          onPick: pr.pickBase,
          onPickAt: (rev, remote) => pr.pickBase(rev, remote: remote),
          valueRemote: pr.baseRemote,
          loadRemotes: remoteLoaderOf(pr.session),
          fetchRemotes: remoteFetcherOf(pr.session),
        ),
        ActionsLine(pr: pr),
        BranchPicker(
          label: 'head',
          value: pr.head,
          names: pr.headNames,
          merged: pr.merged,
          tags: pr.tags.toSet(),
          focus: pr.headFocus,
          next: paneFocus,
          leave: paneFocus,
          onPick: pr.pickHead,
          onPickAt: (rev, remote) => pr.pickHead(rev, remote: remote),
          valueRemote: pr.headRemote,
          openList: pr.openHead,
          loadRemotes: remoteLoaderOf(pr.session),
          fetchRemotes: remoteFetcherOf(pr.session),
        ),
      ],
    ),
  );
}

/// Row heights the left pane works with.
const _fileRow = 26.0, _commitRow = 24.0;

/// How tall FILES CHANGED and COMMITS want to be, for [pairHeights].
List<ListSize> leftPaneSizes(PrState pr) {
  final files = pr.diff?.files ?? const <DiffFile>[];
  final rows = treeRows([for (final f in files) TreeFile(path: f.path, status: f.status)], pr.collapsedDirs);
  return [(rows: rows.length, row: _fileRow, pad: 8), (rows: pr.commits.length, row: _commitRow, pad: 0)];
}

/// FILES CHANGED above COMMITS, each foldable, one of them with the most room.
class _Lists extends StatelessWidget {
  const _Lists({required this.pr, required this.links});

  final PrState pr;
  final ReviewLinks links;

  @override
  Widget build(BuildContext context) => ListPairColumn(
    pair: pr.lists,
    sizes: leftPaneSizes(pr),
    banner: pr.narrowed == null ? null : _NarrowBanner(commit: pr.narrowed!, onAll: pr.showAllCommits),
    headers: [_FilesHeader(pr: pr), _CommitsHeader(pr: pr)],
    lists: [_Files(pr: pr), _CommitList(pr: pr, links: links)],
  );
}

class _FilesHeader extends StatelessWidget {
  const _FilesHeader({required this.pr});

  final PrState pr;

  @override
  Widget build(BuildContext context) {
    final files = pr.diff?.files ?? const <DiffFile>[];
    final adds = files.fold<int>(0, (n, f) => n + f.additions);
    final dels = files.fold<int>(0, (n, f) => n + f.deletions);
    final folded = pr.collapsedDirs.isNotEmpty;
    return SectionTitle(
      title: 'FILES CHANGED',
      active: pr.pane == PrPane.files,
      count: '${files.length}',
      extra: files.isEmpty ? null : '+$adds −$dels',
      collapsed: pr.filesCollapsed,
      onTap: pr.toggleFiles,
      actions: [
        FoldAllButton(folded: folded, onTap: pr.toggleAllDirs),
        DominantButton(what: 'files', on: pr.lists.dominant == 0, onTap: pr.makeFilesDominant),
      ],
    );
  }
}

class _CommitsHeader extends StatelessWidget {
  const _CommitsHeader({required this.pr});

  final PrState pr;

  @override
  Widget build(BuildContext context) => SectionTitle(
    title: 'COMMITS',
    active: pr.pane == PrPane.commits,
    count: '${pr.commits.length}',
    loading: pr.loading,
    collapsed: pr.commitsCollapsed,
    onTap: pr.toggleCommits,
    actions: [DominantButton(what: 'commits', on: pr.lists.dominant == 1, onTap: pr.makeCommitsDominant)],
  );
}

class _Files extends StatelessWidget {
  const _Files({required this.pr});

  final PrState pr;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (pr.conflictFiles.isNotEmpty) _ConflictGroup(files: pr.conflictFiles),
      if (pr.conflictError case final err?) ConflictCheckFailed(error: err),
      Expanded(child: _tree()),
    ],
  );

  /// The files that would merge cleanly: the conflicted ones are in their own group.
  Widget _tree() => FileTree(
    files: _treeFiles(pr),
    selected: pr.selected,
    selection: pr.selection,
    onSelect: (path) {
      pr.clickPane(PrPane.files);
      pr.select(path);
    },
    collapsed: pr.collapsedDirs,
    onToggleDir: pr.toggleDir,
    onStep: pr.stepFile,
    wheelStep: pr.session.wheelStep,
    selectBottom: pr.selectBottomOfFiles,
    pager: pr.filesPager,
  );
}

/// The tree's files for the state's diff, the same list while the diff and the conflicts are: the
/// tree builds its rows again only for a new list, not on a step.
List<TreeFile> _treeFiles(PrState pr) {
  final cached = _treeCache[pr];
  if (cached != null && identical(cached.diff, pr.diff) && identical(cached.conflicts, pr.conflictFiles)) {
    return cached.files;
  }
  final files = [
    for (final f in pr.diff?.files ?? const <DiffFile>[])
      if (!pr.conflictFiles.contains(f.path))
        TreeFile(path: f.path, status: f.status, additions: f.additions, deletions: f.deletions),
  ];
  _treeCache[pr] = (diff: pr.diff, conflicts: pr.conflictFiles, files: files);
  return files;
}

final _treeCache = Expando<({PrDiff? diff, List<String> conflicts, List<TreeFile> files})>();

/// The files that would conflict when merged. Not selectable: the merge opens them in the conflict view.
/// Where the Conflicts group goes when the check failed: its short text, Details for the full one.
class ConflictCheckFailed extends StatelessWidget {
  const ConflictCheckFailed({super.key, required this.error});

  final String error;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
    child: Row(
      children: [
        const Icon(Icons.error_outline, size: 13, color: C.red),
        const SizedBox(width: 6),
        Expanded(
          child: Text('Conflict check failed: ${shortError(error)}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
        ),
        Tooltip(positionDelegate: pointerTooltipPosition, 
          message: 'Show the full error of the conflict check',
          child: SmallButton('details', onPressed: () => showErrorDetails(context, error)),
        ),
      ],
    ),
  );
}

class _ConflictGroup extends StatelessWidget {
  const _ConflictGroup({required this.files});

  final List<String> files;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Conflicts (${files.length})', style: const TextStyle(fontSize: 11)),
        for (final f in files)
          Tooltip(positionDelegate: pointerTooltipPosition, 
            message: 'Would conflict when merged; Merge opens it in the conflict view',
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber, size: 13),
                  const SizedBox(width: 6),
                  Expanded(child: Text(f, overflow: TextOverflow.ellipsis)),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class _CommitList extends StatefulWidget {
  const _CommitList({required this.pr, required this.links});

  final PrState pr;
  final ReviewLinks links;

  @override
  State<_CommitList> createState() => _CommitListState();
}

class _CommitListState extends State<_CommitList> {
  final _scroll = ScrollController();
  final _cursorKey = GlobalKey();
  int _cursor = 0;

  @override
  void initState() {
    super.initState();
    widget.pr.commitsPager.attach(_page);
  }

  @override
  void didUpdateWidget(_CommitList old) {
    super.didUpdateWidget(old);
    if (widget.pr != old.pr) {
      old.pr.commitsPager.detach(_page);
      widget.pr.commitsPager.attach(_page);
    }
  }

  @override
  void dispose() {
    widget.pr.commitsPager.detach(_page);
    _scroll.dispose();
    super.dispose();
  }

  /// Page Up / Page Down: a page less one commit, the cursor the same number of rows (TASK-254).
  void _page(int dir) {
    if (!mounted) return;
    final n = pageList(_scroll, dir, builtRowExtent(_scroll) ?? 24);
    widget.pr.stepCommit(dir * n);
  }

  @override
  Widget build(BuildContext context) {
    final pr = widget.pr;
    if (pr.commitCursor != _cursor) {
      _cursor = pr.commitCursor;
      revealIndex(_scroll, _cursorKey, _cursor);
    }
    return SelectionArea(
      child: WheelMode(onStep: pr.stepCommit, step: pr.session.wheelStep, builder: (context, steps) => _rows(steps)),
    );
  }

  Widget _rows(bool steps) {
    final pr = widget.pr;
    return ListView.builder(
      controller: _scroll,
      physics: steps ? const NeverScrollableScrollPhysics() : null,
      itemCount: pr.commits.length,
      itemBuilder: (context, i) {
        final c = pr.commits[i];
        final cursor = pr.pane == PrPane.commits && i == pr.commitCursor;
        return CommitRow(
          key: i == pr.commitCursor ? _cursorKey : null,
          commit: c,
          selected: cursor || c.sha == pr.narrowed?.sha,
          onTap: () => pr.clickCommit(i),
          marks: CommitMarkChips(sha: c.sha, links: widget.links),
        );
      },
    );
  }
}

// Molecules ---------------------------------------------------------------------------------------

/// "Showing one commit" above the files, with the way back to the full range.
class _NarrowBanner extends StatelessWidget {
  const _NarrowBanner({required this.commit, required this.onAll});

  final Commit commit;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) => Container(
    height: sectionHeader,
    color: C.surface2,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Row(
      children: [
        const Icon(Icons.filter_alt_outlined, size: 14, color: C.accent),
        const SizedBox(width: 6),
        Text(commit.short, style: const TextStyle(fontSize: 11, fontFamily: mono, color: C.accent)),
        const SizedBox(width: 6),
        Expanded(child: Text(commit.subject, style: T.tiny, overflow: TextOverflow.ellipsis)),
        TextButton(onPressed: onAll, child: const Text('All commits', style: TextStyle(fontSize: 11))),
      ],
    ),
  );
}

/// Short sha and subject, then the ids the commit names; the tooltip adds author and age.
class CommitRow extends StatelessWidget {
  const CommitRow({super.key, required this.commit, required this.selected, required this.onTap, this.marks});

  final Widget? marks;
  final Commit commit;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(positionDelegate: pointerTooltipPosition, 
    message: '${commit.short}  ${commit.author}  ${ago(commit.date)}',
    child: HoverRow(
      selected: selected,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          Text(commit.short, style: const TextStyle(fontSize: 11, fontFamily: mono, color: C.faint)),
          const SizedBox(width: 8),
          Expanded(child: Text(commit.subject, style: T.small, overflow: TextOverflow.ellipsis, maxLines: 1)),
          ?marks,
        ],
      ),
    ),
  );
}
