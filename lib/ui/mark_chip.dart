import 'package:material_ui/material_ui.dart';

import '../state/review_marks.dart';
import '../tasks/commit_marks.dart';
import 'text_width.dart';
import 'theme.dart';
import 'pointer_tooltip.dart';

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
    child: Tooltip(positionDelegate: pointerTooltipPosition, 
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
///
/// One line by default. The label is the switch: clicked, it shows every name at once, on as many
/// lines as they need (the old wrapping bar); clicked again, it goes back to one line.
class MarksHeader extends StatefulWidget {
  const MarksHeader({super.key, required this.links});

  final ReviewLinks links;

  @override
  State<MarksHeader> createState() => _MarksHeaderState();
}

class _MarksHeaderState extends State<MarksHeader> {
  bool _expanded = false;

  void _toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.links.marks,
    builder: (context, _) => widget.links.marks.all.isEmpty ? const SizedBox.shrink() : _bar(widget.links.marks.all),
  );

  Widget _bar(List<MarkRef> marks) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.border))),
    child: _expanded ? _wrapped(marks) : _oneLine(marks),
  );

  Widget _label({required bool more}) => Tooltip(positionDelegate: pointerTooltipPosition, 
    message: _expanded ? 'Show the commit names on one line' : 'Show every commit name',
    child: InkWell(
      mouseCursor: SystemMouseCursors.click,
      canRequestFocus: false, // the panes have the keys
      borderRadius: BorderRadius.circular(4),
      onTap: _toggle,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The ellipsis says the names did not fit and a click shows them all.
            Text(more ? 'Commits…' : 'Commits', style: T.small),
            const SizedBox(width: 3),
            Icon(_expanded ? Icons.expand_less : Icons.expand_more, size: 14, color: C.muted),
          ],
        ),
      ),
    ),
  );

  /// The default: one line. When every name fits, they show beside the label; when they do not,
  /// the label says so with an ellipsis and a click expands the bar.
  Widget _oneLine(List<MarkRef> marks) => LayoutBuilder(
    builder: (context, box) {
      final more = _overflows(marks, box.maxWidth);
      if (more) return Row(children: [_label(more: true)]);
      return Row(
        children: [
          _label(more: false),
          const SizedBox(width: 8),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(), // a fitting row, kept from overflowing
              child: Row(
                children: [
                  for (final m in marks)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: MarkChip(mark: m, onOpen: widget.links.onOpen),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  /// Whether the label and every name are wider than the line. The widths are measured from the
  /// same text and padding [MarkChip] draws, so the label can say "Commits…" before a row of names
  /// is cut off.
  bool _overflows(List<MarkRef> marks, double width) {
    var used = _labelWidth('Commits…') + 8;
    for (final m in marks) {
      used += _chipWidth(m.id) + 8;
    }
    return used > width;
  }

  static double _labelWidth(String text) =>
      textWidth(text, T.small) + 3 + 14 + 8; // the word, the gap, the chevron, the padding

  static double _chipWidth(String id) =>
      textWidth(id, const TextStyle(fontSize: 12, fontFamily: mono)) + 14; // padding and border

  /// Every name, wrapped as the bar always was.
  Widget _wrapped(List<MarkRef> marks) => Wrap(
    spacing: 8,
    runSpacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      _label(more: false),
      for (final m in marks) MarkChip(mark: m, onOpen: widget.links.onOpen),
    ],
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
