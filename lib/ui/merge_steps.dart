import 'package:material_ui/material_ui.dart';

import '../backend/models.dart';
import '../state/merge_conflict.dart';
import 'confirm_dialog.dart';
import 'error_view.dart';
import 'merge_dialogs.dart';
import 'theme.dart';
import 'widgets.dart';

// The steps of a resolved merge in the conflict view (OpenSpec change `ops-merge-finish-split`):
// Commit keeps it in its worktree on `merge/<head>` for testing, Merge into base moves base to it
// later. Not settled: the buttons may still change.

/// Commit the merge on `merge/<head>`; the conflict view stays open with Merge into base.
Future<void> commitMerge(BuildContext context, ConflictController controller) async {
  final r = await controller.commit();
  if (!context.mounted) return;
  if (r.error != null) return showActionError(context, r.error);
  showMergeNote(context, r.note!);
}

/// Move base to the committed merge, with the same questions as Merge. When base moved meanwhile
/// it is refused, and a rebase of the committed merge is offered; base is never merged into it.
Future<void> mergeIntoBase(BuildContext context, ConflictController controller, MergeConflict c) => mergeWithChoices(
  context,
  MergeFlow(
    base: c.base,
    head: c.head,
    controller: controller,
    check: () => controller.check(c.base, c.head, c.path),
    run: (how) => controller.mergeInto(how: how),
    rebase: () async => null,
    again: (how) => controller.mergeInto(how: how),
    open: c,
    baseMoved: (context, r) => _offerRebase(context, controller, c, r.error!),
  ),
);

/// Back into head: ask which way (each with its cost, Rebase the default), then run it.
Future<void> backIntoHead(BuildContext context, ConflictController controller, MergeConflict c) async {
  final way = await showDialog<BackWay>(context: context, builder: (_) => BackWayDialog(head: c.head, base: c.base));
  if (way == null || !context.mounted) return;
  final r = await controller.back(way);
  if (context.mounted) _report(context, r);
}

/// Go on with Back into head after the stopped commit's files are added.
Future<void> continueBack(BuildContext context, ConflictController controller) async {
  final r = await controller.backContinue();
  if (context.mounted) _report(context, r);
}

void _report(BuildContext context, MergeResult r) {
  if (!context.mounted) return;
  if (r.error != null) return showActionError(context, r.error);
  if (r.note != null) showMergeNote(context, r.note!);
}

/// The three ways of Back into head and what each costs. Cancel (Esc) changes nothing.
class BackWayDialog extends StatelessWidget {
  const BackWayDialog({super.key, required this.head, required this.base});

  final String head, base;

  List<(BackWay, String, String)> get _ways => [
    (BackWay.rebase, 'Rebase $head', "$head's own commits and your fixes are replayed onto $base, one by one; "
        'a commit that conflicts stops for you to resolve. The cleanest history: no merge commit, '
        'merging into $base later is a fast-forward. The commits get new hashes.'),
    (BackWay.fastForward, 'Fast-forward', '$head moves to the merge and your fixes as they are. Simplest, but '
        "$head's history then holds $base's work too, as if $base were merged into it."),
    (BackWay.fixes, 'Fixes only', 'Only the commits you made on top of the merge go onto $head. Its history '
        'stays its own, but the conflict resolution stays behind: the next merge conflicts again, '
        'and a fix that needs $base may not apply.'),
  ];

  @override
  Widget build(BuildContext context) => SelectionArea(
    child: AlertDialog(
      backgroundColor: C.surface,
      scrollable: true,
      title: Text('Put the merge back into $head', style: T.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (_, label, text) in _ways) ...[
            Text(label, style: T.body.copyWith(fontWeight: FontWeight.w600)),
            Text(text, style: T.body),
            const SizedBox(height: 8),
          ],
          Text('Afterwards the merge folder and its branch go; $base is not touched.', style: T.body),
        ],
      ),
      actions: [SelectionContainer.disabled(child: _WayButtons(ways: _ways))],
    ),
  );
}

class _WayButtons extends StatelessWidget {
  const _WayButtons({required this.ways});

  final List<(BackWay, String, String)> ways;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.end,
    spacing: 8,
    runSpacing: 8,
    children: [
      Tip('Nothing changes (Esc)', child: SmallButton('Cancel', onPressed: () => Navigator.pop(context))),
      for (final (way, label, _) in ways)
        Tip(
          way == BackWay.rebase ? '$label (the default)' : label,
          child: SmallButton(
            label,
            primary: way == BackWay.rebase,
            autofocus: way == BackWay.rebase,
            onPressed: () => Navigator.pop(context, way),
          ),
        ),
    ],
  );
}

/// The refusal's own words, without the prefix and the trace.
String movedReason(String error) {
  final at = error.indexOf('base moved during the merge: ');
  final text = at < 0 ? error : error.substring(at + 'base moved during the merge: '.length);
  return text.split('\n\n').first;
}

Future<void> _offerRebase(BuildContext context, ConflictController controller, MergeConflict c, String error) async {
  final what = c.branch.isEmpty ? 'the merge' : c.branch;
  final ok = await confirm(
    context,
    title: '${c.base} moved: not merged',
    text: '${movedReason(error)}\n\n'
        'Rebase makes $what again on ${c.base} as it is now, with your resolution and the commits on top '
        'of it; nothing goes into ${c.base}. Test it again, then Merge into ${c.base}.\n'
        '${c.base} is never merged into $what: that would pull in work it is not about.\n\n'
        'What can be lost:\n'
        '- only the conflicted hunks come back as you resolved them; an edit you made in the merge '
        'itself outside those hunks (a file that did not conflict, a line next to a hunk) is not '
        'carried over. Commits on top of the merge are\n'
        '- a merge started before Ops recorded resolutions has none: the conflicts come back, and the '
        'rebase is undone, $what stays as it is',
    okLabel: 'Rebase',
    okTip: 'Make $what again on the new ${c.base}; edits outside the conflicted hunks are lost',
    danger: true,
    keep: true,
  );
  if (!ok || !context.mounted) return;
  final r = await controller.rebaseCommitted();
  if (!context.mounted) return;
  if (r.error != null) return showActionError(context, r.error);
  showMergeNote(context, r.note!);
}
