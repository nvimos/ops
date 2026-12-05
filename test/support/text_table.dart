/// A plain-text table for test output: [title] (when given), the header, a rule, one line per
/// row. The first column is left-aligned, the others right-aligned; a null cell prints as `-`.
/// Pure Dart, so the host-side snappy driver can print with it too.
String textTable(List<String> header, List<List<Object?>> rows, {String? title}) {
  final cells = [
    header,
    for (final r in rows) [for (final c in r) c == null ? '-' : '$c'],
  ];
  final widths = [
    for (var i = 0; i < header.length; i++)
      cells.fold(0, (w, r) => i < r.length && r[i].length > w ? r[i].length : w),
  ];
  String line(List<String> r) =>
      [for (var i = 0; i < r.length; i++) i == 0 ? r[i].padRight(widths[i]) : r[i].padLeft(widths[i])]
          .join('  ')
          .trimRight();
  return [
    ?title,
    line(header),
    line([for (final w in widths) '-' * w]),
    for (final r in cells.skip(1)) line(r),
  ].join('\n');
}
