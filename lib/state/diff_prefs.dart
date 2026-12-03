import 'package:flutter/widgets.dart';

import 'prefs.dart';

/// Unified or side-by-side diff, or the conflict view of a merge in progress (the third layout).
enum DiffLayout { unified, sideBySide, conflict }

/// How diffs are shown, the same in Pull request and Changes. The layout is for this session only;
/// wrapping and the hunk headers are kept in [Prefs] (the app's state file) between runs.
class DiffPrefs extends ChangeNotifier {
  DiffPrefs(this._prefs)
    : wrap = _prefs.flag('diffWrap', fallback: true),
      hunkHeaders = _prefs.flag('hunkHeaders', fallback: true);

  final Prefs _prefs;

  DiffLayout layout = DiffLayout.unified;

  /// Long lines wrap; off: they stay on one line.
  bool wrap;

  /// The header above each hunk (lines, counts, section); off: the code runs on without a gap.
  bool hunkHeaders;

  void toggleHunkHeaders() {
    hunkHeaders = !hunkHeaders;
    _prefs.setFlag('hunkHeaders', hunkHeaders);
    notifyListeners();
  }

  void toggleLayout() => setLayout(layout == DiffLayout.unified ? DiffLayout.sideBySide : DiffLayout.unified);

  /// The next view: unified, side by side, then the merge view while a merge with conflicts is open
  /// ([conflict]), then unified again.
  void cycleLayout({required bool conflict}) => setLayout(switch (layout) {
    DiffLayout.unified => DiffLayout.sideBySide,
    DiffLayout.sideBySide => conflict ? DiffLayout.conflict : DiffLayout.unified,
    DiffLayout.conflict => DiffLayout.unified,
  });

  void setLayout(DiffLayout l) {
    layout = l;
    notifyListeners();
  }

  void toggleWrap() {
    wrap = !wrap;
    _prefs.setFlag('diffWrap', wrap);
    notifyListeners();
  }
}

/// The scroll position of a diff, which Up / Down move DiffScroll.step lines at a time.
class DiffScroll extends ScrollController {
  /// A rough height of a diff line; wrapped lines are taller, so this is a step, not a count.
  static const lineHeight = 18.0;

  /// Lines one Up / Down press scrolls.
  static const step = 3;

  /// Lines one Shift+Up / Shift+Down press scrolls.
  static const bigStep = 10;

  /// Scroll [lines] down (up for a negative number), stopping at the ends.
  void byLines(int lines) {
    if (!hasClients) return;
    final p = position;
    jumpTo((p.pixels + lines * lineHeight).clamp(p.minScrollExtent, p.maxScrollExtent));
  }

  /// Page Down ([dir] 1) / Page Up (-1): the view less one line, so the line that was last on
  /// screen is first (TASK-254); at least one line, stopping at the ends.
  void page(int dir) {
    if (!hasClients) return;
    final p = position;
    final step = p.viewportDimension - lineHeight < lineHeight ? lineHeight : p.viewportDimension - lineHeight;
    jumpTo((p.pixels + dir * step).clamp(p.minScrollExtent, p.maxScrollExtent));
  }
}
