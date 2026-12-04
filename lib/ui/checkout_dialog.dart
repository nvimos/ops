import 'package:material_ui/material_ui.dart';

import '../backend/repo_backend.dart';
import '../backend/models.dart';
import 'file_tree.dart';
import 'theme.dart';
import 'widgets.dart';
import 'pointer_tooltip.dart';

/// Ask what to do before switching to [branch] with [files] changed. Null: Cancel (the default
/// button, so Enter and Space cancel; so does Esc); otherwise how to take the changes along.
/// [fastForward]: the checked-out [branch] moves to its upstream instead, and the words say so.
Future<CheckoutHow?> askCheckout(
  BuildContext context, {
  required String branch,
  required List<StatusFile> files,
  bool fastForward = false,
}) => showDialog<CheckoutHow>(
  context: context,
  builder: (_) => CheckoutDialog(branch: branch, files: files, fastForward: fastForward),
);

/// The words of [CheckoutDialog] for a switch or a fast-forward.
typedef _Words = ({String title, String deed, String cancel, String stash, String discard, String stashTip, String discardTip});

/// The modal before a checkout (or a fast-forward of the checked-out branch) that would touch
/// uncommitted changes: lists the files, offers Cancel (focused), Stash and checkout, and Checkout
/// and discard (red, never the default).
class CheckoutDialog extends StatelessWidget {
  const CheckoutDialog({super.key, required this.branch, required this.files, this.fastForward = false});

  final String branch;
  final List<StatusFile> files;
  final bool fastForward;

  _Words get _words => fastForward
      ? (
          title: 'Fast-forward $branch?',
          deed: 'the fast-forward',
          cancel: 'Leave $branch where it is; nothing changes (Esc)',
          stash: 'Stash and fast-forward',
          discard: 'Fast-forward and discard',
          stashTip: 'Put the changes in a stash, then fast-forward; they stay in the stash',
          discardTip: 'Throw the changes away, then fast-forward; there is no undo',
        )
      : (
          title: 'Switch to $branch?',
          deed: 'the checkout',
          cancel: 'Stay on this branch; nothing changes (Esc)',
          stash: 'Stash and checkout',
          discard: 'Checkout and discard',
          stashTip: 'Put the changes in a stash, then switch; they stay in the stash',
          discardTip: 'Throw the changes away, then switch; there is no undo',
        );

  @override
  Widget build(BuildContext context) => SelectionArea(
    child: AlertDialog(
      backgroundColor: C.surface,
      title: Text(_words.title, style: T.title),
      content: _Body(files: files, deed: _words.deed),
      actions: [
        SelectionContainer.disabled(
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              _DialogButton(
                tip: _words.cancel,
                child: SmallButton('Cancel', autofocus: true, onPressed: () => Navigator.pop(context)),
              ),
              _DialogButton(
                tip: _words.stashTip,
                child: SmallButton(_words.stash, onPressed: () => Navigator.pop(context, CheckoutHow.stash)),
              ),
              _DialogButton(
                tip: _words.discardTip,
                child: SmallButton(_words.discard, danger: true, onPressed: () => Navigator.pop(context, CheckoutHow.force)),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// A button with its tooltip, in a semantics node of its own: the buttons of one row would
/// otherwise share one (see CLAUDE.md, tooltip semantics).
class _DialogButton extends StatelessWidget {
  const _DialogButton({required this.tip, required this.child});

  final String tip;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(container: true, child: Tooltip(positionDelegate: pointerTooltipPosition, message: tip, child: child));
}

class _Body extends StatelessWidget {
  const _Body({required this.files, required this.deed});

  final List<StatusFile> files;
  final String deed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 420,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${files.length} file${files.length == 1 ? ' has' : 's have'} uncommitted changes that $deed would overwrite:',
          style: T.body,
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240),
          child: ListView(shrinkWrap: true, children: [for (final f in files) _FileLine(f)]),
        ),
      ],
    ),
  );
}

class _FileLine extends StatelessWidget {
  const _FileLine(this.file);

  final StatusFile file;

  @override
  Widget build(BuildContext context) {
    final kind = file.index == 'A' ? 'added' : (file.worktree == 'D' || file.index == 'D' ? 'deleted' : 'modified');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          StatusMark(kind),
          const SizedBox(width: 8),
          Expanded(child: Text(file.path, style: T.body, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }
}
