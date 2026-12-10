import 'package:material_ui/material_ui.dart';

import '../backend/models.dart';
import '../backend/repo_backend.dart';
import '../state/merge_conflict.dart';
import '../state/overwrites.dart';
import 'confirm_dialog.dart';
import 'error_view.dart';
import 'merge_waiting_dialog.dart';
import 'rebase_guard.dart';
import 'theme.dart';
import 'widgets.dart';

/// One merge as the dialogs drive it: Merge in Pull request, Finish in the conflict view. The
/// callbacks are the state's; the flow in [mergeWithChoices] only asks and reports.
class MergeFlow {
  const MergeFlow({
    required this.base,
    required this.head,
    required this.controller,
    required this.check,
    required this.run,
    required this.rebase,
    required this.again,
    this.open,
    this.baseMoved,
  });

  /// What to do when base moved, in place of the rebase of head and a new merge (Merge into base
  /// offers the rebase of the committed merge instead).
  final Future<void> Function(BuildContext context, MergeResult r)? baseMoved;

  /// The open merge that [again] throws away, for Finish in the conflict view; null: there is none.
  final MergeConflict? open;

  final String base, head;
  final ConflictController controller;

  /// What the merge would run into in the main checkout.
  final Future<MergeCheck> Function() check;

  /// The merge itself, with the choice for my edits.
  final Future<MergeResult> Function(MergeHow how) run;

  /// Rebase head onto base, beside the checkout unless head is checked out here; the error or null.
  final Future<String?> Function() rebase;

  /// The merge once more after a rebase, from the start.
  final Future<MergeResult> Function(MergeHow how) again;
}

/// Ask, merge, report. An unsaved buffer on a merged file stops it up front (with a way to open the
/// buffer); my edits in merged files get the four choices; a base that moved meanwhile offers a
/// rebase beside the checkout and the merge again; a conflict says where the merge waits.
Future<void> mergeWithChoices(BuildContext context, MergeFlow f) async {
  final c = await f.check();
  if (!context.mounted) return;
  if (c.unsaved.isNotEmpty) return _unsaved(context, f.controller, c.unsaved.first);
  var how = MergeHow.refuse;
  if (c.files.isNotEmpty) {
    final picked = await askOverlap(context, base: f.base, files: c.files);
    if (picked == null || picked == MergeHow.refuse || !context.mounted) return;
    how = picked;
  }
  final r = await f.run(how);
  if (!context.mounted) return;
  if (r.baseMoved) return f.baseMoved != null ? f.baseMoved!(context, r) : _offerRebase(context, f, how);
  if (r.waiting != null) return _waiting(context, f, how, r.waiting!);
  _report(context, f.controller, r);
}

/// A merge waits already: go on with it, throw it away and start over, or leave everything.
Future<void> _waiting(BuildContext context, MergeFlow f, MergeHow how, MergeWaiting w) async {
  final choice = await askWaiting(context, base: f.base, head: f.head, waiting: w);
  if (choice == null || !context.mounted) return;
  if (choice == WaitingChoice.goOn) {
    final err = await f.controller.goOn(f.base, f.head, w);
    if (context.mounted) showActionError(context, err);
    return;
  }
  final r = await f.controller.merge(f.base, f.head, how: how, over: w);
  if (!context.mounted) return;
  // it changed while the question was open: ask about what is there now
  if (r.waiting != null) return _waiting(context, f, how, r.waiting!);
  _report(context, f.controller, r);
}

void _report(BuildContext context, ConflictController controller, MergeResult r) {
  if (r.error != null) return showActionError(context, r.error);
  if (r.conflict != null) return showConflictNote(context, controller, r.conflict!);
  if (r.note != null) _note(context, r.note!);
}

Future<void> _unsaved(BuildContext context, ConflictController controller, UnsavedBuffer u) async {
  final open = await confirm(
    context,
    title: 'Unsaved changes in ${u.path}',
    text: '${u.path} (buffer ${u.buf}) has unsaved changes, and the merge changes it.\n'
        'Save or drop them, then merge again. Nothing was merged.',
    okLabel: 'Open in a new tab',
    okTip: 'Show buffer ${u.buf} in a new tab of Neovim',
  );
  if (!open || !context.mounted) return;
  final err = await controller.openBuffer(u.buf);
  if (context.mounted) showActionError(context, err);
}

/// What the rebase question says about the open merge it throws away: [work] are the files holding
/// resolutions or edits (null: cannot be told, then [conflicted] names them).
String droppedText(List<String>? work, List<String> conflicted) => switch (work) {
  null => '\n\nThe open merge is thrown away. Ops cannot tell what was done in it (it was started by an older '
      'relay or version): every resolution and edit is lost. It conflicted in:\n${conflicted.join('\n')}',
  [] => '',
  _ => '\n\nThe open merge is thrown away, and your resolutions and edits in these files are lost:\n${work.join('\n')}',
};

Future<void> _offerRebase(BuildContext context, MergeFlow f, MergeHow how) async {
  final open = f.open;
  final work = open == null ? const <String>[] : await f.controller.work(open.path);
  final inPlace = await f.controller.rebaseInPlace(f.base, f.head);
  if (!context.mounted) return;
  if (inPlace != null) {
    if (rebaseRefusal(inPlace) case final refusal?) return showActionError(context, refusal);
  }
  final where = inPlace == null
      ? 'The rebase happens beside your checkout: your folder and the branch you are on stay as they are.'
      : '${f.head} is checked out here, so the rebase happens in your folder.';
  final taken = inPlace == null ? '' : rebaseOverwriteText(inPlace);
  final ok = await confirm(
    context,
    title: 'Rebase ${f.head} onto ${f.base}, then merge?',
    text: '${f.base} moved while the merge ran, so nothing was saved.\n'
        '$where'
        '${taken.isEmpty ? '' : '\n\n$taken'}'
        '${droppedText(work, open?.files ?? const [])}',
    okLabel: 'Rebase and merge',
    okTip: 'Rebase ${f.head} onto ${f.base}, then merge it',
    danger: taken.isNotEmpty || work == null || work.isNotEmpty,
    keep: true,
  );
  if (!ok || !context.mounted) return;
  var changed = open == null ? null : await f.controller.unshownWork(open.path, work);
  final now = await f.controller.rebaseInPlace(f.base, f.head);
  if (now != null) changed ??= unshownRebase(inPlace ?? const Overwrites([]), now);
  if (!context.mounted) return;
  if (changed != null) return showActionError(context, 'Not rebased: $changed.');
  final err = await f.rebase();
  if (!context.mounted) return;
  if (err != null) return showActionError(context, err);
  final r = await f.again(how);
  if (!context.mounted) return;
  if (r.waiting != null) return _waiting(context, f, how, r.waiting!);
  if (r.error == null && r.conflict == null) return _note(context, 'Rebased ${f.head} onto ${f.base}; ${r.note}');
  _report(context, f.controller, r);
}

/// A short note at the bottom (a merge's outcome).
void showMergeNote(BuildContext context, String text) => _note(context, text);

void _note(BuildContext context, String text) {
  logNote(context, text);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 4)));
}

/// The merge stopped on a conflict: which files, where it waits, and the two ways on (the conflict
/// view is open already): open the first file in a new editor window, or throw the merge away.
void showConflictNote(BuildContext context, ConflictController controller, MergeConflict c) {
  final messenger = ScaffoldMessenger.of(context);
  Future<void> act(Future<String?> Function() action) async {
    messenger.hideCurrentSnackBar();
    final err = await action();
    if (context.mounted) showActionError(context, err);
  }

  logNote(context, conflictNote(c)); // a conflict is a place to work, not a failure
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 10),
        content: ConflictNote(
          text: conflictNote(c),
          onOpen: () => act(() => openInNvimQt('${c.path}/${c.files.first}')),
          onThrowAway: () => act(controller.abort),
        ),
      ),
    );
}

/// The conflict note's content: the text and its two buttons.
class ConflictNote extends StatelessWidget {
  const ConflictNote({super.key, required this.text, required this.onOpen, required this.onThrowAway});

  final String text;
  final VoidCallback onOpen, onThrowAway;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(text)),
      const SizedBox(width: 12),
      Tip(
        'Open the first conflicted file of the merge worktree in a new editor window',
        child: SmallButton('open', icon: Icons.open_in_new, onPressed: onOpen),
      ),
      const SizedBox(width: 8),
      Tip(
        'Throw the merge away: the worktree goes, base is not touched',
        child: SmallButton('throw away', icon: Icons.delete_outline, onPressed: onThrowAway),
      ),
    ],
  );
}

/// Ask what happens to my uncommitted edits in the files a merge changes: the files, and the four
/// ways on. Null or [MergeHow.refuse]: nothing happens.
Future<MergeHow?> askOverlap(BuildContext context, {required String base, required List<String> files}) =>
    showDialog<MergeHow>(context: context, builder: (_) => MergeOverlapDialog(base: base, files: files));

/// The choices for my edits in merged files. Stash, apply, pop is the default (it has the keys).
class MergeOverlapDialog extends StatelessWidget {
  const MergeOverlapDialog({super.key, required this.base, required this.files});

  final String base;
  final List<String> files;

  static const choices = [
    (MergeHow.stash, 'Stash, apply, pop', 'Stash my edits, bring the folder forward, put them back on top '
        '(a clash leaves conflict markers and keeps the stash)'),
    (MergeHow.discard, 'Discard my edits', 'Throw my edits in these files away, then bring the folder forward'),
    (MergeHow.behind, 'Move base only', 'Move the branch; the folder stays where it is until my edits are done'),
    (MergeHow.refuse, 'Refuse', 'Do nothing; nothing is merged'),
  ];

  @override
  Widget build(BuildContext context) => SelectionArea(
    child: AlertDialog(
      backgroundColor: C.surface,
      title: Text('The merge changes files you are editing', style: T.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$base is checked out here, and these files have uncommitted edits:', style: T.body),
          const SizedBox(height: 8),
          for (final f in files) Text(f, style: T.code),
          const SizedBox(height: 8),
          Text('Your other edits are left alone in every case.', style: T.body),
        ],
      ),
      actions: [SelectionContainer.disabled(child: _ChoiceButtons(choices: choices))],
    ),
  );
}

class _ChoiceButtons extends StatelessWidget {
  const _ChoiceButtons({required this.choices});

  final List<(MergeHow, String, String)> choices;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.end,
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (how, label, tip) in choices)
        Tip(
          tip,
          child: SmallButton(
            label,
            primary: how == MergeHow.stash,
            danger: how == MergeHow.discard,
            autofocus: how == MergeHow.stash,
            onPressed: () => Navigator.pop(context, how),
          ),
        ),
    ],
  );
}
