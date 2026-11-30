/// How long ago [t] was: "45m", "3h", "2d".
String age(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inDays > 0) return '${d.inDays}d';
  if (d.inHours > 0) return '${d.inHours}h';
  return '${d.inMinutes}m';
}

/// "3h ago", "2d ago".
String ago(DateTime t) => '${age(t)} ago';

/// "2026-11-28 22:33", in the time zone [t] is in.
String dateAndTime(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}
