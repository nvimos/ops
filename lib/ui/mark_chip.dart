import 'package:material_ui/material_ui.dart';

import '../state/review_marks.dart';
import '../tasks/commit_marks.dart';
import 'theme.dart';

/// The review's marks, and what a click on one of them does.
typedef ReviewLinks = ({ReviewMarks marks, ValueChanged<MarkRef> onOpen});

/// A task or proposal id a commit names: a button that opens it, or, when this repository has no
/// such task or proposal, plain text. A long id is cut short. [small]: in a commit row.
class MarkChip extends StatelessWidget {
  const MarkChip({super.key, required this.mark, required this.onOpen, this.small = false});

  final MarkRef mark;
  final ValueChanged<MarkRef> onOpen;
  final bool small;

  @override
  Widget build(BuildContext context) => mark.target == null ? _text(C.muted) : _button();

  Widget _button() => Semantics(
    container: true, // its own node: the tooltip must not merge with the row's
    button: true,
    child: Tooltip(
      message: mark.kind == MarkKind.task ? 'Open this task' : 'Open this proposal',
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        canRequestFocus: false, // the panes have the keys
        borderRadius: BorderRadius.circular(4),
        onTap: () => onOpen(mark),
        child: SelectionContainer.disabled(
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: small ? 3 : 6, vertical: small ? 0 : 2),
            decoration: BoxDecoration(
              border: Border.all(color: C.border),
              borderRadius: BorderRadius.circular(4),
            ),
            child: _text(C.accent),
          ),
        ),
      ),
    ),
  );

  Widget _text(Color color) => Text(
    mark.id,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(fontSize: small ? 10 : 12, fontFamily: mono, color: color),
  );
}

/// Above the panes of a review: every task and proposal its commits name; nothing without one.
class MarksHeader extends StatelessWidget {
  const MarksHeader({super.key, required this.links});

  final ReviewLinks links;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: links.marks,
    builder: (context, _) => links.marks.all.isEmpty ? const SizedBox.shrink() : _bar(links.marks.all),
  );

  Widget _bar(List<MarkRef> marks) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.border))),
    child: Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text('Commits name', style: T.small),
        for (final m in marks) MarkChip(mark: m, onOpen: links.onOpen),
      ],
    ),
  );
}

/// At the end of a commit's row: the ids that commit carries, sharing at most [maxWidth].
class CommitMarkChips extends StatelessWidget {
  const CommitMarkChips({super.key, required this.sha, required this.links});

  final String sha;
  final ReviewLinks links;

  static const maxWidth = 130.0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: links.marks,
    builder: (context, _) => _chips(links.marks.of(sha)),
  );

  Widget _chips(List<MarkRef> marks) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: maxWidth),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final m in marks)
          Flexible(
            child: Padding(
              padding: const EdgeInsets.only(left: 4),
              child: MarkChip(mark: m, onOpen: links.onOpen, small: true),
            ),
          ),
      ],
    ),
  );
}
