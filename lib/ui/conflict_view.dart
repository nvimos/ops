import 'package:material_ui/material_ui.dart';

import '../backend/models.dart';
import '../local/merge_tools.dart';
import '../local/tool_finder.dart';
import '../state/merge_conflict.dart';
import 'confirm_dialog.dart';
import 'error_view.dart';
import 'merge_dialogs.dart';
import 'merge/merge_panes.dart';
import 'merge_steps.dart';
import 'theme.dart';
import 'widgets.dart';

/// The conflict layout, in Changes and Pull request alike: the open merge's files on the left, the
/// hunks of the open file on the right, each hunk with a button per side. Without an open merge it
/// says so. It checks again when it opens (a conflict that is gone turns the merge into a plain one).
class ConflictPane extends StatefulWidget {
  const ConflictPane({super.key, required this.controller});

  final ConflictController controller;

  @override
  State<ConflictPane> createState() => _ConflictPaneState();
}

class _ConflictPaneState extends State<ConflictPane> {
  /// Kept: the pane is gone once the merge was made plain, and the note still has to show.
  late ScaffoldMessengerState _messenger;

  @override
  void initState() {
    super.initState();
    _recheck();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.of(context);
  }

  /// Run the pre-flight again; a note (no conflicts any more) or an error shows as a snackbar. A
  /// merge that holds work is asked about first.
  Future<void> _recheck() async {
    final controller = widget.controller;
    if (controller.current == null) return;
    var r = await controller.recheck();
    final gone = r.gone;
    if (gone != null) {
      if (!mounted || !await _askCleanly(context, gone)) return controller.keepMerge();
      r = await controller.mergeCleanly(gone);
    }
    if (r.error != null) {
      if (mounted) showActionError(context, r.error);
    } else if (r.note != null && _messenger.mounted) {
      if (mounted) logNote(context, r.note!);
      _note(_messenger, r.note!);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller.current;
        if (c == null) return const Center(child: Text('No merge with conflicts is open.'));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ConflictBar(controller: widget.controller, conflict: c),
            if (widget.controller.abortError case final err?)
              _AbortErrorBar(controller: widget.controller, message: err),
            Expanded(
              child: Row(
                children: [
                  SizedBox(width: 260, child: _ConflictFiles(controller: widget.controller, conflict: c)),
                  const VerticalDivider(width: 1),
                  Expanded(child: _MergeToolsFor(controller: widget.controller, conflict: c)),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Show the outcome of a conflict action: nothing on success, else a short snackbar with its details.
Future<void> _run(BuildContext context, Future<String?> Function() action) async {
  final err = await action();
  if (context.mounted) showActionError(context, err);
}

/// Abort and let the view's error bar carry a failure; no duplicate snackbar.
Future<void> _abort(ConflictController controller) => controller.abort();

/// An abort that could not remove the worktree: the error stays here with retry and leave it,
/// and the merge view stays usable behind it.
class _AbortErrorBar extends StatelessWidget {
  const _AbortErrorBar({required this.controller, required this.message});

  final ConflictController controller;
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    color: C.red.withValues(alpha: 0.08),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: Row(
      children: [
        Icon(Icons.error_outline, size: 15, color: C.red),
        const SizedBox(width: 8),
        Expanded(child: Text(shortError(message), style: T.body)),
        const SizedBox(width: 8),
        SmallButton('retry', onPressed: () => _abort(controller)),
        const SizedBox(width: 6),
        SmallButton('leave it', onPressed: controller.dismissAbortError),
      ],
    ),
  );
}

/// Finish the open merge with the same questions as Merge (lib/ui/merge_dialogs.dart). When base
/// moved meanwhile, the rebase is followed by a fresh merge: this worktree is thrown away first.
Future<void> finishMerge(BuildContext context, ConflictController controller, MergeConflict c) => mergeWithChoices(
  context,
  MergeFlow(
    base: c.base,
    head: c.head,
    controller: controller,
    check: () => controller.check(c.base, c.head, c.path),
    run: (how) => controller.finish(how: how),
    rebase: () => controller.rebaseBeside(c.base, c.head),
    again: (how) async {
      await controller.abort();
      return controller.merge(c.base, c.head, how: how);
    },
    open: c,
  ),
);

/// The conflicts are gone, but the open merge holds work: merge cleanly, or keep it (Cancel).
Future<bool> _askCleanly(BuildContext context, GoneConflicts gone) {
  final c = gone.merge;
  final lost = switch (gone.work) {
    null => 'Ops cannot tell what was done in the open merge (it was started by an older relay or version). '
        'It conflicted in:\n${c.files.join('\n')}',
    final work => 'The open merge holds your resolutions and edits in:\n${work.join('\n')}',
  };
  return confirm(
    context,
    title: 'The conflicts are gone',
    text: '${c.head} now merges into ${c.base} without conflicts.\n$lost\n\n'
        'Merging cleanly throws the open merge away. Cancel keeps it as it is, in ${c.path}.',
    okLabel: 'Merge cleanly',
    okTip: 'Merge ${c.head} into ${c.base}, then delete the open merge with what was done in it',
    danger: true,
    keep: true,
  );
}

void _note(ScaffoldMessengerState messenger, String text) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));

class _ConflictBar extends StatelessWidget {
  const _ConflictBar({required this.controller, required this.conflict});

  final ConflictController controller;
  final MergeConflict conflict;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(child: Text(_title())),
          ...conflict.backing
              ? _backButtons(context)
              : conflict.committed
              ? _committedButtons(context)
              : _openButtons(context),
          const SizedBox(width: 8),
          if (!conflict.backing) _OwnTooltip(
            message: conflict.committed
                ? 'Throw the merge away with its folder and branch; ${conflict.base} is not touched'
                : 'Throw the merge away; ${conflict.base} is not touched',
            child: SmallButton('abort', icon: Icons.close, onPressed: () => _abort(controller)),
          ),
        ],
      ),
    );
  }

  String _title() {
    final c = conflict;
    final left = c.unresolved.length;
    if (c.backing) {
      return 'Back into ${c.head}: a commit conflicts, '
          '${left == 0 ? 'all files resolved, Continue' : '$left file${left == 1 ? '' : 's'} left'}';
    }
    if (c.committed) {
      final on = c.branch.isEmpty ? 'on no branch' : 'on ${c.branch}';
      final top = c.onTop == 0 ? '' : ', ${c.onTop} commit${c.onTop == 1 ? '' : 's'} on top';
      return 'Merge of ${c.head} committed $on$top: test it in ${c.path}, then merge it into ${c.base}';
    }
    return 'Merge ${c.head} into ${c.base}: ${left == 0 ? 'all files resolved' : '$left file${left == 1 ? '' : 's'} left'}';
  }

  /// Resolving: Commit keeps the merge for testing, Finish puts it into base at once.
  List<Widget> _openButtons(BuildContext context) {
    final done = conflict.unresolved.isEmpty;
    return [
      _OwnTooltip(
        message: 'Commit the merge on merge/${conflict.head} and keep its folder for testing; '
            '${conflict.base} does not move',
        child: SmallButton('commit', icon: Icons.save_outlined, onPressed: done ? () => commitMerge(context, controller) : null),
      ),
      const SizedBox(width: 8),
      _OwnTooltip(
        message: 'Commit the merge and put it on ${conflict.base} at once',
        child: SmallButton('finish', icon: Icons.check, primary: true, onPressed: done ? () => finishMerge(context, controller, conflict) : null),
      ),
    ];
  }

  /// Back into head stopped on a commit: Continue once its files are added, or stop.
  List<Widget> _backButtons(BuildContext context) => [
    _OwnTooltip(
      message: 'Go on with the next commit once these files are added',
      child: SmallButton(
        'continue',
        icon: Icons.play_arrow,
        primary: true,
        onPressed: conflict.unresolved.isEmpty ? () => continueBack(context, controller) : null,
      ),
    ),
    const SizedBox(width: 8),
    _OwnTooltip(
      message: 'Stop: ${conflict.head} is not touched, the merge waits as it was committed',
      child: SmallButton('stop', icon: Icons.stop, onPressed: () => _run(context, controller.backAbort)),
    ),
  ];

  List<Widget> _committedButtons(BuildContext context) => [
    _OwnTooltip(
      message: 'Put the merge and the commits on top of it into ${conflict.head}; you pick how',
      child: SmallButton('back into ${conflict.head}', icon: Icons.undo, onPressed: () => backIntoHead(context, controller, conflict)),
    ),
    const SizedBox(width: 8),
    _OwnTooltip(
      message: 'Move ${conflict.base} to the tested merge and the commits on top of it; the folder and the branch go',
      child: SmallButton(
        'merge into ${conflict.base}',
        icon: Icons.call_merge,
        primary: true,
        onPressed: () => mergeIntoBase(context, controller, conflict),
      ),
    ),
  ];
}

class _ConflictFiles extends StatelessWidget {
  const _ConflictFiles({required this.controller, required this.conflict});

  final ConflictController controller;
  final MergeConflict conflict;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      itemCount: conflict.files.length,
      itemBuilder: (context, i) {
        final file = conflict.files[i];
        final resolved = !conflict.unresolved.contains(file);
        return _FileRow(
          name: file,
          selected: conflict.file == file,
          resolved: resolved,
          onOpen: () => _run(context, () => controller.openFile(file)),
          onAdd: resolved ? null : () => _run(context, () => controller.addFile(file)),
          onNvim: () => _run(context, () => openInNvimQt('${conflict.path}/$file')),
        );
      },
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({
    required this.name,
    required this.selected,
    required this.resolved,
    required this.onOpen,
    required this.onAdd,
    required this.onNvim,
  });

  final String name;
  final bool selected, resolved;
  final VoidCallback onOpen;
  final VoidCallback? onAdd;
  final VoidCallback onNvim;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: selected ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.12) : null,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          Icon(resolved ? Icons.check_circle : Icons.warning_amber, size: 14),
          const SizedBox(width: 6),
          Expanded(
            child: InkWell(
              onTap: onOpen,
              child: Text(name, overflow: TextOverflow.ellipsis),
            ),
          ),
          _OwnTooltip(
            message: 'Open in nvim-qt',
            child: SmallButton('nvim', onPressed: onNvim),
          ),
          if (onAdd != null) ...[
            const SizedBox(width: 4),
            _OwnTooltip(
              message: 'Mark resolved (add); refused while the file has conflict markers',
              child: SmallButton('add', onPressed: onAdd),
            ),
          ],
        ],
      ),
    );
  }
}

/// The merge view with the outside tools the finder found: Meld's button only when Meld is
/// there, tier 2 only when Mergiraf is.
class _MergeToolsFor extends StatelessWidget {
  const _MergeToolsFor({required this.controller, required this.conflict});

  final ConflictController controller;
  final MergeConflict conflict;

  static final _tools = MergeTools(ToolFinder.instance);

  @override
  Widget build(BuildContext context) => FutureBuilder<(String?, String?)>(
    future: _found(),
    builder: (context, found) {
      final (meld, mergiraf) = found.data ?? (null, null);
      return _ConflictHunks(
        controller: controller,
        conflict: conflict,
        onOpenInMeld: meld == null ? null : (file) => _openInMeld(context, file),
        structural: mergiraf == null ? null : (file, sides) => _tools.structural(conflict.path, file, sides),
      );
    },
  );

  static Future<(String?, String?)> _found() async =>
      (await ToolFinder.instance.find(Tool.meld), await ToolFinder.instance.find(Tool.mergiraf));

  Future<void> _openInMeld(BuildContext context, String file) async {
    MergeSides? sides;
    var err = await controller.run((x) async => sides = await x.mergeSides(conflict.path, file));
    if (sides != null) err = await _tools.openInMeld(conflict.path, file, sides!);
    if (context.mounted) showActionError(context, err);
  }
}

/// The open file in the merge view (lib/ui/merge/): three panes, a fresh state per file.
class _ConflictHunks extends StatelessWidget {
  const _ConflictHunks({required this.controller, required this.conflict, this.onOpenInMeld, this.structural});

  final ConflictController controller;
  final MergeConflict conflict;

  /// Open the file in Meld (the tool finder decides whether there is one); null: no button.
  final void Function(String file)? onOpenInMeld;

  /// Tier 2 for a file (Mergiraf); null: none.
  final Future<String?> Function(String file, MergeSides sides)? structural;

  @override
  Widget build(BuildContext context) {
    final file = conflict.file;
    if (file == null) return const Center(child: Text('Pick a file'));
    return MergePanes(
      key: ValueKey('${conflict.path}|$file|${conflict.backing}'),
      controller: controller,
      conflict: conflict,
      file: file,
      onOpenInMeld: onOpenInMeld == null ? null : () => onOpenInMeld!(file),
      structural: structural == null ? null : (sides) => structural!(file, sides),
    );
  }
}

/// A tooltip with a semantics node of its own: these rows hold several, and merged into one node
/// only the first keeps its bubble in the tree (see CLAUDE.md, tooltip semantics).
class _OwnTooltip extends StatelessWidget {
  const _OwnTooltip({required this.message, required this.child});

  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context) => Tip(message, child: child);
}
