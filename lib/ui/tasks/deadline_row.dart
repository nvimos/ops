import 'package:material_ui/material_ui.dart';

import '../../tasks/deadlines.dart';
import '../theme.dart';
import '../widgets.dart';
import 'due_label.dart';
import 'rich.dart';

/// A row of the Deadlines view: what kind it is, its id, title and date.
class DeadlineRow extends StatelessWidget {
  const DeadlineRow(this.d, this.today, {super.key});

  final Deadline d;
  final DateTime today;

  /// The icon with its gap, and the id's cell (a proposal's id is a slug, longer than a task's).
  static const double iconWidth = 25, idWidth = 110;

  static (IconData, String) _kind(DueKind k) => switch (k) {
    DueKind.task => (Icons.task_alt, 'Task'),
    DueKind.proposal => (Icons.description_outlined, 'Proposal'),
    DueKind.milestone => (Icons.flag_outlined, 'Milestone'),
  };

  @override
  Widget build(BuildContext context) {
    final (icon, kind) = _kind(d.kind);
    return Row(
      children: [
        SizedBox(
          width: iconWidth,
          child: Align(alignment: Alignment.centerLeft, child: Tip(kind, child: Icon(icon, size: 15, color: C.muted))),
        ),
        SizedBox(width: idWidth, child: _id()),
        Expanded(child: RichLine(d.title, maxLines: 1)),
        const SizedBox(width: 10),
        DueLabel(d.day, today: today),
      ],
    );
  }

  Widget _id() => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Text(d.id, style: const TextStyle(fontSize: 12, fontFamily: mono, color: C.faint), maxLines: 1, overflow: TextOverflow.ellipsis),
  );
}
