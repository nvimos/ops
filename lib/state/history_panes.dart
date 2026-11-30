import 'package:flutter/foundation.dart';

import 'prefs.dart';

/// How the graph and the commit detail share the History mode's width.
enum HistoryFit {
  /// Room for [historySideMin] a side: the divider drags.
  free,

  /// Too narrow for that: both sides at 5 : 6, the divider stays put.
  fixed,

  /// Too narrow for both: one side at a time.
  single;

  static HistoryFit of(double room) {
    final both = room - historyDividerWidth;
    if (both >= 2 * historySideMin) return free;
    return both * historyGraphShare >= historySplitMin ? fixed : single;
  }
}

/// The least a drag leaves of either side.
const double historySideMin = 280;

/// Below this for the smaller side of the 5 : 6 split, one side shows at a time.
const double historySplitMin = 200;

/// The graph's share until the divider is dragged (5 : 6).
const double historyGraphShare = 5 / 11;

/// The divider with its hit area.
const double historyDividerWidth = 7;

/// The layout of the History mode: the detail's dragged width and whether it is shown (both kept in
/// [Prefs], for all repositories), and how the two sides fit the width they have now. Each is a
/// notifier of its own, so a drag lays the two sides out and rebuilds neither.
class HistoryPanes {
  HistoryPanes(this._prefs)
    : width = ValueNotifier(_prefs.number(widthKey)?.toDouble()),
      detailOn = ValueNotifier(_prefs.flag(detailKey, fallback: true));

  static const widthKey = 'historyDetailWidth';
  static const detailKey = 'historyDetail';

  final Prefs _prefs;

  /// The detail's width as dragged, null for 5 : 6. A drag may take it past a limit: only what is
  /// shown ([detailWidth]) is clamped, so the divider picks the pointer up again on the way back.
  final ValueNotifier<double?> width;

  /// The choice to show the detail; a view that has room for one side only keeps it for later.
  final ValueNotifier<bool> detailOn;

  /// How the sides fit; the view sets it after the layout that found it.
  final fit = ValueNotifier(HistoryFit.free);

  bool get single => fit.value == HistoryFit.single;

  /// The detail's width in [room] with both sides shown.
  double detailWidth(double room) {
    final both = room - historyDividerWidth;
    final w = width.value;
    if (w == null || HistoryFit.of(room) != HistoryFit.free) return both * (1 - historyGraphShare);
    return w.clamp(historySideMin, both - historySideMin);
  }

  /// The end of a drag: keep the width the divider stands at, not the pointer's.
  void saveWidth(double room) {
    if (width.value == null) return;
    width.value = detailWidth(room);
    _prefs.setNumber(widthKey, width.value!.round());
  }

  void resetWidth() {
    width.value = null;
    _prefs.setText(widthKey, null);
  }

  void setDetailOn(bool on) {
    if (detailOn.value == on) return;
    detailOn.value = on;
    _prefs.setFlag(detailKey, on);
  }

  void dispose() {
    width.dispose();
    detailOn.dispose();
    fit.dispose();
  }
}
