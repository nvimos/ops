// A due date as it shows: a short day in Linear's colours, the full date and distance on hover.

import 'package:material_ui/material_ui.dart';

import '../../tasks/deadlines.dart';
import '../theme.dart';
import '../widgets.dart';

/// Today and overdue. Lighter than [C.red], which is a fill colour and hard to read as small text.
const dueRed = Color(0xFFE5686D);

/// Within seven days.
const dueOrange = Color(0xFFF2994A);

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// `24 Jan`, with the year when it is not this one.
String shortDay(DateTime day, DateTime today) =>
    '${day.day} ${_months[day.month - 1].substring(0, 3)}${day.year == today.year ? '' : ' ${day.year}'}';

/// `24 January 2027`.
String longDay(DateTime day) => '${day.day} ${_months[day.month - 1]} ${day.year}';

/// `today`, `in 12 days`, `3 days ago`.
String dueDistance(DateTime day, DateTime today) {
  final n = daysUntil(day, today);
  if (n == 0) return 'today';
  final days = '${n.abs()} day${n.abs() == 1 ? '' : 's'}';
  return n > 0 ? 'in $days' : '$days ago';
}

String dueTip(DateTime day, DateTime today) => '${longDay(day)}, ${dueDistance(day, today)}';

/// Red for today and overdue, orange within seven days, grey later; grey too for finished work,
/// which is not late any more.
Color dueColor(DateTime day, DateTime today, {bool open = true}) {
  final n = daysUntil(day, today);
  if (!open || n > 7) return C.muted;
  return n <= 0 ? dueRed : dueOrange;
}

/// The date of a row.
class DueLabel extends StatelessWidget {
  const DueLabel(this.day, {super.key, required this.today, this.open = true});

  final DateTime day;
  final DateTime today;
  final bool open;

  /// Room for `24 Sep 2027`.
  static const width = 76.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Align(
      alignment: Alignment.centerRight,
      child: Tip(
        dueTip(day, today),
        child: Text(shortDay(day, today), style: T.tiny.copyWith(color: dueColor(day, today, open: open)), maxLines: 1),
      ),
    ),
  );
}
