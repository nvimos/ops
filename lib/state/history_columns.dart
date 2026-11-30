import 'package:flutter/foundation.dart';

import 'prefs.dart';

/// The columns of a commit's row in the History graph, in the order they stand. Saved by name.
enum HistoryColumn {
  lanes('Lanes'),
  labels('Labels'),
  subject('Subject'),
  author('Author'),
  date('Date'),
  hash('Hash');

  const HistoryColumn(this.label);

  final String label;
}

/// The columns the user wants to see, for all repositories; at least one. [value] is replaced, never
/// edited. Which of them fit the pane is the row layout's matter and never changes this choice.
///
/// Kept in [Prefs] as the hidden ones, so a column added later shows.
class HistoryColumns extends ValueNotifier<Set<HistoryColumn>> {
  HistoryColumns(this._prefs) : super(_load(_prefs));

  static const hiddenKey = 'historyHiddenColumns';

  final Prefs _prefs;

  /// Names that are no column (any more) are dropped; a set that hides every column is forgotten,
  /// in the file too.
  static Set<HistoryColumn> _load(Prefs prefs) {
    final hidden = prefs.strings(hiddenKey).toSet();
    final shown = {for (final c in HistoryColumn.values) if (!hidden.contains(c.name)) c};
    if (shown.isNotEmpty) return shown;
    prefs.setStrings(hiddenKey, const []);
    return HistoryColumn.values.toSet();
  }

  /// [c] is the only one showing, so it stays.
  bool isLast(HistoryColumn c) => value.length == 1 && value.contains(c);

  void toggle(HistoryColumn c) {
    if (isLast(c)) return;
    final next = {for (final x in HistoryColumn.values) if (value.contains(x) != (x == c)) x};
    _prefs.setStrings(hiddenKey, [for (final x in HistoryColumn.values) if (!next.contains(x)) x.name]);
    value = next;
  }

  /// What the grouped view shows of [shown]: the lanes don't count there, and most rows have no
  /// labels, so when nothing else is on, the subject stands in. The choice itself stays as it is.
  static Set<HistoryColumn> grouped(Set<HistoryColumn> shown) {
    final rest = shown.difference(const {HistoryColumn.lanes});
    return rest.every((c) => c == HistoryColumn.labels) ? {...rest, HistoryColumn.subject} : rest;
  }
}
