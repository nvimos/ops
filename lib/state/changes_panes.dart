part of 'changes.dart';

/// Pane motion, Tab cycle, cursor and hunk steps.
mixin _ChangesPanes on _ChangesDiffs {
  /// The files of a list pane, and the side its selection is on; null for the other panes.
  (List<StatusFile>, bool)? _listOf(ChangesPane p) => switch (p) {
    ChangesPane.conflicts => (conflicted, false),
    ChangesPane.staged => (staged, true),
    ChangesPane.unstaged => (unstaged, false),
    ChangesPane.diff || ChangesPane.branch => null,
  };

  /// Bump the "select the lowest visible file" signal of a list with a file tree (STAGED, CHANGES).
  void _selectBottom(ChangesPane p) {
    if (p == ChangesPane.staged) selectBottom[0].value++;
    if (p == ChangesPane.unstaged) selectBottom[1].value++;
  }


  /// The active pane; one that has no files (or is folded) hands over to the first reachable one.
  ChangesPane get pane => panes.contains(_pane) ? _pane : panes.firstWhere((p) => p != ChangesPane.branch);

  /// The panes the keys can reach, in visual order: empty and folded lists are left out.
  List<ChangesPane> get panes => [
    ChangesPane.branch,
    if (conflicted.isNotEmpty) ChangesPane.conflicts,
    if (staged.isNotEmpty && !lists.collapsed[0]) ChangesPane.staged,
    if (unstaged.isNotEmpty && !lists.collapsed[1]) ChangesPane.unstaged,
    ChangesPane.diff,
  ];

  /// The diff's scroll position: Up / Down in the diff pane scroll it, DiffScroll.step lines per press.
  final diffScroll = DiffScroll();

  /// Per list (STAGED, CHANGES): bumps when the keyboard comes up into it from below; its file
  /// tree selects the lowest visible file then.
  final selectBottom = [ValueNotifier<int>(0), ValueNotifier<int>(0)];

  /// Per list (STAGED, CHANGES): Page Up / Page Down, done by its file tree (TASK-254).
  final pagers = [PageStepper(), PageStepper()];

  /// Page Up / Page Down ([dir] -1 / 1): the active list a page less one row, the selection with
  /// it; the diff a view less one line. The branch switcher and CONFLICTS have none.
  void page(int dir) {
    switch (pane) {
      case ChangesPane.staged:
        pagers[0].page(dir);
      case ChangesPane.unstaged:
        pagers[1].page(dir);
      case ChangesPane.diff:
        diffScroll.page(dir);
      default:
    }
  }

  /// The list pane the diff was entered from, for Left.
  ChangesPane _lastList = ChangesPane.staged;

  /// Right: from a list to the diff. Left: from the diff back to the list it came from.
  void movePane(int delta) {
    final ps = panes;
    if (pane != ChangesPane.diff && pane != ChangesPane.branch) _lastList = pane;
    if (delta > 0) return goTo(ChangesPane.diff);
    if (pane == ChangesPane.diff) goTo(ps.contains(_lastList) ? _lastList : ps.firstWhere((p) => p != ChangesPane.branch));
  }

  /// The stops of the Tab cycle, in visual order; null is the commit message.
  List<ChangesPane?> get _tabSlots => [...panes.where((p) => p != ChangesPane.diff), null, ChangesPane.diff];

  /// The left column above the commit message: the branch switcher and the reachable lists.
  List<ChangesPane> get _column => panes.where((p) => p != ChangesPane.diff).toList();

  /// Tab / Shift+Tab leave the cycle (branch switcher, STAGED, CHANGES, commit message, diff) in
  /// [delta]'s direction: the mode rail is the stop before the first and after the last.
  bool tabLeaves({required bool fromMessage, required int delta}) {
    final slots = _tabSlots;
    final at = fromMessage ? slots.indexOf(null) : slots.indexOf(pane);
    final to = at + delta;
    return to < 0 || to >= slots.length;
  }

  /// Ctrl+Up / Ctrl+Down: the pane visually above or below (branch switcher, STAGED, CHANGES,
  /// commit message). Returns true when the commit message should get the keyboard. The diff is
  /// alone in its column.
  bool vertical({required int dir, required bool fromMessage}) {
    final lists = _column;
    if (!fromMessage && !lists.contains(pane)) return false;
    final at = fromMessage ? lists.length : lists.indexOf(pane);
    final to = at + dir;
    if (to < 0 || to > lists.length) return fromMessage;
    if (to == lists.length) return true;
    goTo(lists[to]);
    if (dir < 0) _selectBottom(lists[to]);
    return false;
  }

  /// The keyboard left the branch switcher (a pick, Esc, a click elsewhere): the first list is
  /// the active pane again, or the diff when there is none.
  void leaveBranch() {
    if (pane != ChangesPane.branch) return;
    final lists = _column.where((p) => p != ChangesPane.branch);
    goTo(lists.isEmpty ? ChangesPane.diff : lists.first);
  }

  /// Tab / Shift+Tab: the pane after (before) [pane] in the cycle of [panes] plus the commit
  /// message; null when the message is next. [fromMessage]: the message has the keyboard.
  ChangesPane? tabFrom({required bool fromMessage, required int delta}) {
    final slots = _tabSlots;
    final at = fromMessage ? slots.indexOf(null) : slots.indexOf(pane);
    final to = slots[(at + delta) % slots.length];
    if (to != null) goTo(to);
    if (to != null && fromMessage && delta < 0) _selectBottom(to); // up from the message: the lowest visible
    return to;
  }

  /// Make [p] the active pane; a list pane selects its first (with [last]: last) file unless one of
  /// its files is selected ([force]: select it anyway).
  void goTo(ChangesPane p, {bool last = false, bool force = false}) {
    _pane = p;
    final list = _listOf(p);
    if (list != null) {
      final (files, side) = list;
      final inside = selectedStaged == side && files.any((f) => f.path == selected);
      if (files.isNotEmpty && (force || !inside)) {
        select((last ? files.last : files.first).path, staged: side);
        return;
      }
    }
    notifyListeners();
  }

  /// A click on a file row: select it and make its list the active pane.
  void pick(String path, {required bool staged}) {
    _pane = staged ? ChangesPane.staged : (isConflicted(path) ? ChangesPane.conflicts : ChangesPane.unstaged);
    select(path, staged: staged);
  }

  /// j / k, arrows: the next or previous file within the active list; in the diff, scroll lines
  /// ([big] (Shift): [DiffScroll.bigStep] of them instead of [DiffScroll.step]). One step past the
  /// end of a list goes to the pane visually next to it: past the last staged file to CHANGES, past
  /// the first changed file to STAGED, past the first file of the top list to the branch switcher,
  /// past the last file of the last list to the commit message (then true is returned: the caller
  /// gives it the keyboard). From the branch switcher Down goes to the first list (or the message).
  bool moveCursor(int delta, {bool big = false}) {
    if (pane == ChangesPane.branch) {
      final lists = _column.where((p) => p != ChangesPane.branch);
      if (delta <= 0) return false;
      if (lists.isEmpty) return true;
      goTo(lists.first);
      return false;
    }
    if (pane == ChangesPane.diff) {
      diffScroll.byLines(delta * (big ? DiffScroll.bigStep : DiffScroll.step));
      return false;
    }
    final (files, side) = _listOf(pane)!;
    if (files.isEmpty) return false;
    final i = selectedStaged == side ? files.indexWhere((f) => f.path == selected) : -1;
    // the list panes of the column, top to bottom: past an end, the neighbouring one
    final column = _column.where((p) => p != ChangesPane.branch).toList();
    final at = column.indexOf(pane);
    if (delta == 1 && i == files.length - 1) {
      if (at + 1 < column.length) {
        goTo(column[at + 1], force: true);
        return false;
      }
      return true;
    }
    if (delta == -1 && i == 0) {
      if (at > 0) {
        goTo(column[at - 1], last: true, force: true); // without a tree on screen: the last file
        _selectBottom(column[at - 1]);
      } else {
        goTo(ChangesPane.branch);
      }
      return false;
    }
    final next = files[(i < 0 ? 0 : i + delta).clamp(0, files.length - 1)];
    if (next.path != selected || side != selectedStaged) select(next.path, staged: side);
    return false;
  }

  /// The mouse wheel stepping over a list: the next or previous file of the list on side [staged],
  /// which becomes the active pane. Stays inside the list (no hop to the neighbouring one).
  void stepFile(int delta, {required bool staged}) {
    final files = staged ? this.staged : unstaged;
    if (files.isEmpty) return;
    final i = selectedStaged == staged ? files.indexWhere((f) => f.path == selected) : -1;
    final next = files[(i < 0 ? 0 : i + delta).clamp(0, files.length - 1)];
    _pane = staged ? ChangesPane.staged : ChangesPane.unstaged;
    if (next.path != selected || staged != selectedStaged) {
      select(next.path, staged: staged);
    } else {
      notifyListeners();
    }
  }

  /// Shift+[ and Shift+]: three files up or down in the active list; in the diff, a normal scroll.
  void jump(int dir) {
    if (pane == ChangesPane.diff) {
      moveCursor(dir);
    } else {
      moveCursor(dir * 3);
    }
  }

  /// gg / G: the first or last file in list order; also the next or previous one.
  void moveSelection(int delta) {
    final order = _order;
    if (order.isEmpty) return;
    final i = order.indexWhere((e) => e.$1 == selected && e.$2 == selectedStaged);
    final next = order[(i < 0 ? 0 : i + delta).clamp(0, order.length - 1)];
    if (next.$1 != selected || next.$2 != selectedStaged) select(next.$1, staged: next.$2);
  }

  /// ]c / [c: the next or previous hunk of the selected file.
  void moveHunk(int delta) {
    final n = diff?.hunks.length ?? 0;
    if (n == 0) return;
    hunk = hunk < 0 ? (delta > 0 ? 0 : n - 1) : (hunk + delta).clamp(0, n - 1);
    notifyListeners();
  }

  Hunk? get currentHunk {
    final hs = diff?.hunks ?? const <Hunk>[];
    return hunk >= 0 && hunk < hs.length ? hs[hunk] : null;
  }
}
