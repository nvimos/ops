import 'package:material_ui/material_ui.dart';

import '../backend/repo_backend.dart';
import '../backend/models.dart';
import 'file_tree.dart';
import 'theme.dart';
import 'widgets.dart';

/// Ask what to do before switching to [branch] with [files] changed. Null: Cancel (the default
/// button, so Enter and Space cancel; so does Esc); otherwise how to take the changes along.
/// [upstream]: the checked-out [branch] moves to it instead, and the words say so.
/// [overwritten]: the untracked files a discard writes over; null when they cannot be listed.
/// [ignored]: those of them that are ignored, which a stash does not save either.
Future<CheckoutHow?> askCheckout(
  BuildContext context, {
  required String branch,
  required List<StatusFile> files,
  List<String>? overwritten = const [],
  List<String> ignored = const [],
  String? upstream,
}) => showDialog<CheckoutHow>(
  context: context,
  builder: (_) => CheckoutDialog(branch: branch, files: files, overwritten: overwritten, ignored: ignored, upstream: upstream),
);

/// The words of [CheckoutDialog] for a switch or a fast-forward.
typedef _Words = ({String title, String deed, String cancel, String stash, String discard, String stashTip, String discardTip});

/// The modal before a checkout (or a fast-forward of the checked-out branch) that would touch
/// uncommitted changes: lists the files, offers Cancel (focused), Stash and checkout, and Checkout
/// and discard (red, never the default).
class CheckoutDialog extends StatelessWidget {
  const CheckoutDialog({
    super.key,
    required this.branch,
    required this.files,
    this.overwritten = const [],
    this.ignored = const [],
    this.upstream,
  });

  final String branch;
  final List<StatusFile> files;
  final List<String>? overwritten;
  final List<String> ignored;
  final String? upstream;

  _Words get _words => upstream != null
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
      content: _Body(
        files: files,
        deed: _words.deed,
        stash: _words.stash,
        from: upstream ?? branch,
        overwritten: overwritten,
        ignored: ignored,
      ),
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
  Widget build(BuildContext context) => Tip(tip, child: child);
}

String _kind(StatusFile f) => f.index == 'A' ? 'added' : (f.worktree == 'D' || f.index == 'D' ? 'deleted' : 'modified');

class _Body extends StatelessWidget {
  const _Body({
    required this.files,
    required this.deed,
    required this.stash,
    required this.from,
    required this.overwritten,
    required this.ignored,
  });

  final List<StatusFile> files;
  final String deed, stash, from;
  final List<String>? overwritten;
  final List<String> ignored;

  /// The line above the untracked files, or null when a discard writes over none.
  String? get _untracked => switch (overwritten) {
    null => 'Could not check which untracked files a discard would overwrite (an older relay cannot).',
    [] => null,
    final u => '${u.length} untracked file${u.length == 1 ? '' : 's'} that $from has too: discarding overwrites '
        '${u.length == 1 ? 'it' : 'them'}, and a stash does not keep ${u.length == 1 ? 'it' : 'them'}'
        '${ignored.isEmpty ? '' : ' ($stash writes over the ignored ones too)'}:',
  };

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
        _FileList(lines: [for (final f in files) _FileLine(_kind(f), f.path)]),
        if (_untracked != null) ...[const SizedBox(height: 10), Text(_untracked!, style: T.body)],
        if (overwritten?.isNotEmpty ?? false)
          _FileList(lines: [for (final p in overwritten!) _FileLine('untracked', p, ignored: ignored.contains(p))]),
      ],
    ),
  );
}

class _FileList extends StatelessWidget {
  const _FileList({required this.lines});

  final List<Widget> lines;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: 160),
    child: ListView(shrinkWrap: true, children: lines),
  );
}

class _FileLine extends StatelessWidget {
  const _FileLine(this.kind, this.path, {this.ignored = false});

  final String kind, path;
  final bool ignored;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        StatusMark(kind),
        const SizedBox(width: 8),
        Expanded(child: Text(path, style: T.body, overflow: TextOverflow.ellipsis)),
        if (ignored) Text('ignored', style: T.body),
      ],
    ),
  );
}
