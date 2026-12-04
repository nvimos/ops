import 'dart:async';

import 'package:flutter/widgets.dart';

import '../backend/repo_backend.dart';
import 'merge_conflict.dart';
import '../backend/models.dart';
import '../timing/ui_timing.dart';
import 'list_pair.dart';
import 'action_queue.dart';
import 'diff_cache.dart';
import 'page_stepper.dart';
import 'prefs.dart' show RemotePick;
import 'session.dart';
import 'shown_gate.dart';
import 'status_store.dart';

/// The panes of the Changes view, in visual order: the branch switcher, CONFLICTS (files git marks
/// unmerged in this checkout; only while there are some), STAGED, CHANGES, the diff (the commit
/// message is a text field between CHANGES and the diff; Tab visits it too).
enum ChangesPane { branch, conflicts, staged, unstaged, diff }

/// State of the Changes view: working tree vs HEAD, the selected file's diff, and actions.
class ChangesState extends ChangeNotifier {
  ChangesState(this.session) {
    _gate = ShownGate(session.shownMode, const {'changes'}, _reconcileNow);
    store.addListener(_onStore);
    store.refreshed.addListener(_onRefreshed);
    session.historyChanged.addListener(_onRefs);
    session.gitChanged.addListener(_onHint);
    session.diffPrefs.addListener(notifyListeners);
    refresh();
  }

  final Session session;

  /// The repository's status and the action queue: shared with the other file modes, so this state
  /// keeps only its cursor, selection and diff.
  StatusStore get store => session.store;
  ActionQueue get actions => session.actions;
  Status? get status => store.status;
  String? selected;
  bool selectedStaged = false;

  /// The selected file's diff; null until it is loaded.
  DiffFile? get diff => _diffOf == (selected, selectedStaged) ? _diff : null;

  /// What the diff pane shows: the selected file's diff, or while that loads the one before it
  /// ([diffPending]), dimmed, so a step never blanks the pane.
  DiffFile? get shownDiff => _diff;

  /// The pane shows the previous file's diff while the selected one loads.
  bool get diffPending => _diff != null && _diffOf != (selected, selectedStaged);

  DiffFile? _diff;
  (String?, bool)? _diffOf;

  void _setDiff(DiffFile? d, String? path, bool staged) {
    _diff = d;
    _diffOf = (path, staged);
  }

  String? error; // the last refresh's error (full text); the view shows it in place of the diff

  /// The selected file of each list, STAGED (0) and CHANGES (1); null in the list the selection is
  /// not in. A cursor step inside a list notifies these and [preview], not the whole state: only the
  /// two rows whose highlight changes and the diff pane rebuild (TASK-264).
  final selectedIn = [ValueNotifier<String?>(null), ValueNotifier<String?>(null)];

  /// The diff pane's notice: a step, or a diff that came in.
  Listenable get preview => _preview;
  final _preview = _Notice();

  /// The active pane as the view last drew it: a step that changes the pane notifies the whole state.
  ChangesPane? _paneShown;

  void _publishSelection() {
    selectedIn[0].value = selectedStaged ? selected : null;
    selectedIn[1].value = selectedStaged ? null : selected;
  }

  /// An action is waiting or running.
  bool get busy => actions.busy;

  /// The current hunk of the selected file (]c / [c); -1: none, keys act on the whole file.
  int hunk = -1;
  int _gen = 0;

  /// The follow-up of the last reload (selection, selected diff); `refresh` and the actions wait
  /// for it.
  Future<void> _reconciling = Future.value();
  bool _disposed = false;

  DiffLayout get layout => session.diffPrefs.layout;

  /// The merges with conflicts; the conflict layout shows the open one.
  ConflictController get conflicts => session.conflicts;
  bool get wrap => session.diffPrefs.wrap;

  void toggleLayout() => session.diffPrefs.toggleLayout();
  void cycleLayout() => session.diffPrefs.cycleLayout(conflict: conflicts.current != null);
  void setLayout(DiffLayout l) => session.diffPrefs.setLayout(l);
  void toggleWrap() => session.diffPrefs.toggleWrap();
  bool get hunkHeaders => session.diffPrefs.hunkHeaders;
  void toggleHunkHeaders() => session.diffPrefs.toggleHunkHeaders();

  /// STAGED (0) over CHANGES (1), as in the Pull request view; CHANGES have the room at start.
  final lists = ListPair(dominant: 1);

  /// The folded folders of each list.
  final collapsedDirs = [<String>{}, <String>{}];

  @override
  void notifyListeners() {
    if (_disposed) return;
    _paneShown = _pane;
    _publishSelection();
    super.notifyListeners();
  }

  /// The store changed; while an action is pending the diffs it touches are not known: all go.
  void _onStore() {
    if (store.pending > 0) _cache.clear();
    notifyListeners();
  }

  /// The local branches, for the branch switcher.
  Branches? get branches => store.branches;
  List<String> get branchNames => branches?.list.map((x) => x.name).toList() ?? [];

  /// The files a checkout would overwrite: those with uncommitted changes to tracked files
  /// (untracked files stay).
  List<StatusFile> get wipedByCheckout => [
    for (final f in status?.files ?? const <StatusFile>[])
      if (!f.untracked) f,
  ]..sort((a, b) => compareTreeOrder(a.path, b.path));

  /// Both lists are in the order the tree shows them, so the keys walk the rows top to bottom.
  ///
  /// Sorted once per status: the store replaces [Status] on every change and never edits one, so
  /// its identity is the cache key. One arrow key reads these through `pane`, `panes`, `moveCursor`
  /// and the trees; each read used to filter and sort every file again.
  List<StatusFile> get staged {
    _sortLists();
    return _staged!;
  }

  List<StatusFile> get unstaged {
    _sortLists();
    return _unstaged!;
  }

  /// The files git marks unmerged in this checkout (a merge or rebase run elsewhere stopped on
  /// conflicts): their own group above STAGED, out of CHANGES; stage, unstage and discard skip them.
  List<StatusFile> get conflicted {
    _sortLists();
    return _conflicted!;
  }

  List<StatusFile>? _staged, _unstaged, _conflicted;
  Status? _listsOf;

  void _sortLists() {
    final s = status;
    if (_staged != null && identical(s, _listsOf)) return;
    _listsOf = s;
    _staged = _inTreeOrder(s?.files.where((f) => f.staged && !f.conflicted));
    _unstaged = _inTreeOrder(s?.files.where((f) => (f.unstaged || f.untracked) && !f.conflicted));
    _conflicted = _inTreeOrder(s?.files.where((f) => f.conflicted));
  }

  /// Whether [path] is in the CONFLICTS group: the actions leave it alone.
  bool isConflicted(String? path) => path != null && conflicted.any((f) => f.path == path);

  /// The files of the unstaged side as the selection sees them: CONFLICTS, then CHANGES.
  List<StatusFile> get _unstagedSide => [...conflicted, ...unstaged];

  static List<StatusFile> _inTreeOrder(Iterable<StatusFile>? files) =>
      (files?.toList() ?? [])..sort((a, b) => compareTreeOrder(a.path, b.path));

  List<StatusFile> files(int list) => list == 0 ? staged : unstaged;

  // Lists ----------------------------------------------------------------------------------------

  void toggleList(int i) => _lists(() => lists.toggleCollapsed(i));
  void makeDominant(int i) => _lists(() => lists.toggleDominant(i));
  void toggleDir(int list, String dir) => _lists(() {
    final c = collapsedDirs[list];
    c.contains(dir) ? c.remove(dir) : c.add(dir);
  });

  /// The header button: collapse every folder but the selected file's; when any is folded, expand all.
  void toggleAllDirs(int list) => _lists(() {
    final c = collapsedDirs[list];
    final folded = c.isNotEmpty;
    c.clear();
    if (!folded) c.addAll(foldAll(files(list).map((f) => f.path), keep: selected));
  });

  /// zR / zM: every folder of both lists.
  void expandAllDirs() => _lists(() {
    for (final c in collapsedDirs) {
      c.clear();
    }
  });
  void collapseAllDirs() => _lists(() {
    for (final i in [0, 1]) {
      collapsedDirs[i]
        ..clear()
        ..addAll(foldAll(files(i).map((f) => f.path), keep: selected));
    }
  });

  void _lists(void Function() change) {
    change();
    notifyListeners();
  }

  /// Reload the status (the store's) and follow it.
  Future<void> refresh() => UiTiming.instance.time('changes.refresh', () async {
    _remotesStale = true;
    _cache.clear();
    await store.refresh();
    await _reconciling;
  });

  /// Hidden, a new status only marks the mode stale: the selected file's diff and the remotes are
  /// read once when it is shown (TASK-192). The status itself stays live in the shared store.
  late final ShownGate _gate;

  void _onRefreshed() {
    if (!_gate.defer()) _reconcileNow();
  }

  void _reconcileNow() {
    if (_disposed) return;
    _reconciling = _reconcile();
    unawaited(_reconciling.then((_) => _fill()));
    // The remotes and tracks change with refs, not with files: a status refresh for a file write
    // reads them only when a ref hint came since, or the repository is another one.
    if (_remotesStale || _remotesRoot != session.repo?.root) unawaited(loadRemotes());
  }

  /// A ref moved (a commit, a fetch, a switch): the next status refresh reads the remotes again.
  void _onRefs() => _remotesStale = true;

  // The diff cache (TASK-264) ----------------------------------------------------------------------

  final _cache = DiffCache();
  int _cacheEpoch = -1;

  /// The cache, emptied first when the backend is another one than it was filled from.
  DiffCache get _diffs {
    if (_cacheEpoch != session.epoch) {
      _cacheEpoch = session.epoch;
      _cache
        ..clear()
        ..batches = true;
    }
    return _cache;
  }

  /// A git hint: an edit in the work tree drops those files' diffs; the index or a ref moving, or a
  /// hint that names no files (Neovim's), drops them all.
  void _onHint() {
    final h = session.gitHint;
    final paths = h['paths'];
    final refs = h['refs'];
    final narrow = paths is List && paths.isNotEmpty && h['index'] != true && (refs == null || refs == false);
    narrow ? _cache.drop(paths.map(str)) : _cache.clear();
  }

  /// Whether a step to [path] on the side [staged] would draw at once, from the cache.
  @visibleForTesting
  bool debugCached(String path, {required bool staged}) => _diffs.get(path, staged) != null;

  /// Whether the status calls [path] untracked on the side [staged]; null when it is not listed.
  bool? _untracked(String path, bool staged) {
    if (staged) return false;
    for (final f in unstaged) {
      if (f.path == path) return f.untracked;
    }
    return isConflicted(path) ? false : null;
  }

  bool _filling = false, _fillAgain = false;

  /// Reads each side's batch (one `git diff` for all its tracked files) when the cache has none for
  /// what is on disk now. One at a time; a call while one runs makes it go round once more.
  Future<void> _fill() async {
    if (_filling) {
      _fillAgain = true;
      return;
    }
    _filling = true;
    try {
      do {
        _fillAgain = false;
        for (final side in [false, true]) {
          final b = session.backend, c = _diffs;
          if (b == null || _disposed || !c.batches) return;
          if (c.filled(side)) continue;
          final since = c.gen;
          final tracked = side ? staged.isNotEmpty : unstaged.any((f) => !f.untracked);
          if (!tracked) {
            c.fill(side, const [], since: since);
            continue;
          }
          final files = await UiTiming.instance.time('changes.diffAll', () => b.diffAll(staged: side));
          if (files == null) {
            c.batches = false;
            return;
          }
          c.fill(side, files, since: since, skip: {for (final f in conflicted) f.path});
        }
      } while (_fillAgain && !_disposed);
    } catch (_) {
      // A failed batch only costs speed: the files load one by one.
    } finally {
      _filling = false;
    }
  }

  /// How many files on each side of the cursor are loaded ahead of it.
  static const prefetchReach = 3;

  int _prefetchGen = 0, _lastIndex = -1;

  /// Loads the files around the cursor that the cache lacks, nearest first and the way the cursor
  /// went first, one at a time: what the next steps show is there before them. A step starts
  /// it over from the new place; what was loaded is kept. Tracked files wait for their batch.
  Future<void> _prefetch() async {
    final gen = ++_prefetchGen;
    await Future<void>.delayed(Duration.zero);
    final order = _order, i = order.indexWhere((e) => e.$1 == selected && e.$2 == selectedStaged);
    if (i < 0) return;
    final dir = i < _lastIndex ? -1 : 1;
    _lastIndex = i;
    for (var k = 1; k <= prefetchReach; k++) {
      for (final at in [i + dir * k, i - dir * k]) {
        if (gen != _prefetchGen || _disposed) return;
        if (at < 0 || at >= order.length) continue;
        final (path, staged) = order[at];
        final b = session.backend, c = _diffs, untracked = _untracked(path, staged);
        if (b == null || c.get(path, staged) != null || isConflicted(path)) continue;
        if (untracked != true && c.batches) continue;
        final since = c.gen;
        try {
          c.put(path, staged, await b.diffFile(path, staged: staged, untracked: untracked), since: since);
        } catch (_) {
          return;
        }
      }
    }
  }

  bool _remotesStale = true;
  String? _remotesRoot;

  /// A new status arrived: keep the selection when its file still has changes on that side, else
  /// pick another, and load the selected file's diff. An answer for a file or side that is no
  /// longer selected is dropped: a click changes those without bumping [_gen].
  Future<void> _reconcile() async {
    final b = session.backend;
    if (b == null || _disposed) return;
    final gen = ++_gen;
    if (store.error != null) {
      error = store.error;
      notifyListeners();
      return;
    }
    // Set once the request is chosen, so a failure after the await can use the same check.
    String? path;
    var requestedStaged = false;
    try {
      _handOverRoom();
      // Keep the selection if the file still has changes on that side; else pick another.
      final side = selectedStaged ? staged : _unstagedSide;
      if (selected == null || !side.any((f) => f.path == selected)) {
        final other = selectedStaged ? _unstagedSide : staged;
        if (selected != null && other.any((f) => f.path == selected)) {
          selectedStaged = !selectedStaged;
        } else if (unstaged.isNotEmpty) {
          selected = unstaged.first.path;
          selectedStaged = false;
        } else if (staged.isNotEmpty) {
          selected = staged.first.path;
          selectedStaged = true;
        } else if (conflicted.isNotEmpty) {
          selected = conflicted.first.path;
          selectedStaged = false;
        } else {
          selected = null;
        }
      }
      // Captured before the await, not read again as what was requested. select() moves the
      // file and the side without starting a new refresh.
      path = selected;
      requestedStaged = selectedStaged;
      final since = _diffs.gen;
      final fetched = path == null
          ? null
          : await b.diffFile(path, staged: requestedStaged, untracked: _untracked(path, requestedStaged));
      if (path != null) _diffs.put(path, requestedStaged, fetched, since: since);
      if (!_stillSelected(gen, path, requestedStaged)) return;
      _setDiff(fetched, path, requestedStaged);
      error = null;
    } catch (e) {
      if (!_stillSelected(gen, path, requestedStaged)) return;
      error = '$e';
    }
    notifyListeners();
  }

  /// The diff just fetched may be stored. A missing selection is unchanged from before: the
  /// generation counter is the only gate, and the pane is cleared. A requested file is kept only
  /// while that path and side are still the ones on screen.
  bool _stillSelected(int gen, String? path, bool requestedStaged) {
    if (gen != _gen) return false;
    if (path == null) return true;
    return path == selected && requestedStaged == selectedStaged;
  }

  /// Select a file: a diff the cache has shows at once; else the previous one stays, dimmed, until
  /// this one is loaded. A step inside a list notifies [selectedIn] and [preview] only; one that
  /// changes the side, the active pane, a CONFLICTS row or a folded folder notifies the whole state.
  void select(String path, {required bool staged}) {
    final wide = staged != selectedStaged || _pane != _paneShown || isConflicted(path) || isConflicted(selected);
    if (path != selected || staged != selectedStaged) hunk = -1;
    selected = path;
    selectedStaged = staged;
    final unfolded = collapsedDirs[staged ? 0 : 1].remove(dirOf(path));    final resting = !_sinceSelect.isRunning || _sinceSelect.elapsed >= diffDelay;
    _sinceSelect
      ..reset()
      ..start();
    final hit = _diffs.get(path, staged);
    if (hit != null) {
      _diffTimer?.cancel();
      _diffGen++; // a load still running for the file before is not shown
      _setDiff(hit, path, staged);
      if (store.error == null) error = null;
      UiTiming.instance.record('changes.diff.hit', Duration.zero);
    } else {
      _loadDiffSoon(now: resting);
    }
    if (wide || unfolded) {
      notifyListeners();
    } else {
      _publishSelection();
      _preview.notify();
    }
    unawaited(_prefetch());
  }

  /// How long the selection must rest before a diff the cache lacks is fetched: holding an arrow
  /// key walks through many files, and only the one it stops on needs a request. A step after a
  /// rest loads at once.
  static const diffDelay = Duration(milliseconds: 120);

  Timer? _diffTimer;
  int _diffGen = 0;
  final _sinceSelect = Stopwatch();

  void _loadDiffSoon({bool now = false}) {
    _diffTimer?.cancel();
    if (now) {
      unawaited(UiTiming.instance.time('changes.diff', _loadDiff));
    } else {
      _diffTimer = Timer(diffDelay, () => UiTiming.instance.time('changes.diff', _loadDiff));
    }
  }

  /// Fetches the diff of the selected file only (not the status again); a result for a file that is
  /// no longer selected is kept in the cache but not shown.
  Future<void> _loadDiff() async {
    final b = session.backend, path = selected;
    if (b == null || path == null || _disposed) return;
    final staged = selectedStaged, gen = ++_diffGen, since = _diffs.gen;
    try {
      final d = await b.diffFile(path, staged: staged, untracked: _untracked(path, staged));
      _diffs.put(path, staged, d, since: since);
      if (gen != _diffGen || _disposed) return;
      _setDiff(d, path, staged);
      error = null;
    } catch (e) {
      if (gen != _diffGen || _disposed) return;
      error = '$e';
    }
    _preview.notify();
  }

  /// Files in list order: the conflicts, staged, then the rest, each with its side.
  List<(String, bool)> get _order => [
    for (final f in conflicted) (f.path, false),
    for (final f in staged) (f.path, true),
    for (final f in unstaged) (f.path, false),
  ];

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

  /// The part of the Changes view the up / down keys act on; Left / Right and Tab switch.
  ChangesPane _pane = ChangesPane.staged;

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

  /// Stage or unstage the current hunk, or the whole file when no hunk is current.
  Future<String?> toggleCurrent() {
    final h = currentHunk, path = selected;
    if (path == null || isConflicted(path)) return Future.value(null);
    return h != null ? toggleHunk(h) : moveFile(path, staged: selectedStaged);
  }

  /// `s` / `u`: only when the selection is on the side it moves from.
  Future<String?> stageCurrent() => selectedStaged ? Future.value(null) : toggleCurrent();
  Future<String?> unstageCurrent() => selectedStaged ? toggleCurrent() : Future.value(null);

  /// The line `o` opens: the current hunk's first changed line, else the first hunk's, else 1.
  int get currentLine => (currentHunk ?? diff?.hunks.firstOrNull)?.firstChangedLine ?? 1;

  /// Run an action, then refresh; timed as `changes.<name>`. [optimistic] changes what the view
  /// shows before git answers; the refresh after the action keeps it or puts it back. Returns the
  /// error text, or null.
  /// [predict] moves the rows of the shared status, [optimistic] what this view shows around them.
  Future<String?> act(
    String name,
    Future<void> Function(RepoBackend b) action, {
    Prediction? predict,
    void Function()? optimistic,
  }) async {
    final r = await actions.run(
      name,
      action,
      area: 'changes',
      predict: predict,
      optimistic: optimistic,
      settled: () => _reconciling,
    );
    return r.error;
  }

  Future<String?> commit(String message) => act('commit', (b) => b.commit(message));

  /// Stage every file of the unstaged side, or unstage every staged one.
  Future<String?> moveAll({required bool staged}) => _moveSet(staged ? this.staged : unstaged, staged: staged, name: 'All');

  /// Stage (or unstage) the files that sit directly in [dir] of the unstaged (staged) side: the
  /// files the tree shows under that folder row.
  Future<String?> moveDir(String dir, {required bool staged}) {
    final files = [
      for (final f in staged ? this.staged : unstaged)
        if (f.path.substring(0, f.path.lastIndexOf('/') + 1) == '$dir/') f,
    ];
    return _moveSet(files, staged: staged, name: 'Dir');
  }

  Future<String?> _moveSet(Iterable<StatusFile> files, {required bool staged, required String name}) {
    final paths = {for (final f in files) f.path};
    final next = _neighbour(paths, staged: staged);
    return act(
      staged ? 'unstage$name' : 'stage$name',
      (b) async {
        for (final p in paths) {
          staged ? await b.unstage(p) : await b.stage(p);
        }
      },
      predict: (files) => _moved(files, paths, toStaged: !staged),
      optimistic: () => _followMove(paths, toStaged: !staged, next: next),
    );
  }

  /// Stage an unstaged file, or unstage a staged one. The file moves to the other list at once.
  Future<String?> moveFile(String path, {required bool staged}) async {
    if (isConflicted(path)) return null;
    final next = _neighbour({path}, staged: staged);
    return act(
      staged ? 'unstage' : 'stage',
      (b) => staged ? b.unstage(path) : b.stage(path),
      predict: (files) => _moved(files, {path}, toStaged: !staged),
      optimistic: () => _followMove({path}, toStaged: !staged, next: next),
    );
  }

  /// Before [paths] leave the list on side [staged]: the file the selection goes to when it is one
  /// of them — the next file that stays, in the order shown, else the nearest one above. Null: the
  /// selection is not among them, or nothing stays in that list.
  String? _neighbour(Set<String> paths, {required bool staged}) {
    if (selected == null || selectedStaged != staged || !paths.contains(selected)) return null;
    final files = staged ? this.staged : unstaged;
    final i = files.indexWhere((f) => f.path == selected);
    if (i < 0) return null;
    for (final f in files.skip(i + 1)) {
      if (!paths.contains(f.path)) return f.path;
    }
    for (final f in files.take(i).toList().reversed) {
      if (!paths.contains(f.path)) return f.path;
    }
    return null;
  }

  /// What git status will most likely say after staging or unstaging [paths] as whole files.
  static List<StatusFile> _moved(List<StatusFile> files, Set<String> paths, {required bool toStaged}) => [
    for (final f in files) paths.contains(f.path) ? f.moved(toStaged: toStaged) : f,
  ];

  /// The selected file moved: the selection stays in its list on [next] (from [_neighbour]) and
  /// loads that file's diff; with no [next] (the list is empty now) it follows its file to the
  /// other list.
  void _followMove(Set<String> paths, {required bool toStaged, String? next}) {
    if (next != null) {
      select(next, staged: !toStaged);
    } else if (selected != null && paths.contains(selected)) {
      selectedStaged = toStaged;
    }
    _handOverRoom();
  }

  /// STAGED has nothing to show: the room it had ("most room") goes to CHANGES, which unfolds.
  void _handOverRoom() {
    if (staged.isNotEmpty || lists.dominant != 0) return;
    lists.dominant = 1;
    lists.collapsed[1] = false;
  }

  /// Switch to [branch]; [how] says what to do with uncommitted changes (null: git refuses when
  /// they are in the way). Returns the error text, or null.
  /// The header shows [branch] with "…" from the call until the repository reports it as the head.
  Future<String?> switchBranch(String branch, {CheckoutHow? how}) =>
      _switchTo(branch, (b) => b.checkout(branch, how: how));

  Future<String?> _switchTo(String branch, Future<void> Function(RepoBackend b) action) async {
    session.switchingTo.value = branch;
    final err = await act('checkout', action);
    if (err != null) {
      if (session.switchingTo.value == branch) session.switchingTo.value = null; // the old head is right
    } else {
      session.detachedAt.value = null;
      session.switchDone(branch);
    }
    return err;
  }

  // Remote branches ------------------------------------------------------------------------------

  /// The remotes' branches and the local branches' tracks, read after each status refresh (the
  /// backend caches them); none on a relay without them.
  RemoteBranches remotes = RemoteBranches.none();

  /// Branch → the sha of its upstream when its fast-forward bar was closed.
  final _closedBar = <String, String>{};

  Future<void> loadRemotes() async {
    final b = session.backend;
    if (b == null || _disposed) return;
    _remotesStale = false;
    _remotesRoot = session.repo?.root;
    final before = fastForwardOffer;
    try {
      remotes = await b.remoteBranches();
    } on Object {
      remotes = RemoteBranches.none(); // a relay without it, or no remote: nothing remote shows
    }
    if (!_disposed && before != fastForwardOffer) notifyListeners();
  }

  /// What picking a remote branch does here ([Session.remotePick]).
  RemotePick get remotePick => session.remotePick;

  /// The way [remotePick] settles by itself, or null for Ask: the view asks then.
  RemoteChoice? get remoteChoice => switch (remotePick) {
    RemotePick.detach => const RemoteChoice.detach(),
    RemotePick.track => const RemoteChoice.track(),
    RemotePick.ask => null,
  };

  /// Why [b] cannot get a local branch (null: it can). Without [name] the branch is called like
  /// the remote one, and that name must be free locally and unambiguous across the remotes.
  String? trackClash(RemoteBranch b, {String? name}) {
    final local = (name ?? b.name).trim();
    if (local.isEmpty) return 'Give the new branch a name';
    if (branchNames.contains(local)) return 'A local branch $local already exists';
    if (name == null) {
      final twins = [for (final r in remotes.branches) if (r.name == b.name && r.remote != b.remote) r.full];
      if (twins.isNotEmpty) return '${b.name} is also on ${twins.join(', ')}: choose Ask to name the new branch';
    }
    return null;
  }

  /// Check out the commit of [b], detached; the header says `detached at origin/fix-login` at once.
  /// No switch is in flight, so [Session.switchingTo] stays clear.
  Future<String?> detachTo(RemoteBranch b, {CheckoutHow? how}) async {
    session.detachedSha = b.sha;
    session.detachedAt.value = b.full;
    final err = await act('checkout', (x) => x.checkout(b.sha, how: how));
    if (err != null && session.detachedAt.value == b.full) session.detachedAt.value = null;
    return err;
  }

  /// Make the local branch [name] (default: the remote one's) track [b] and switch to it.
  Future<String?> trackRemote(RemoteBranch b, {String? name, CheckoutHow? how}) async {
    final clash = trackClash(b, name: name);
    if (clash != null) return clash;
    final local = (name ?? b.name).trim();
    return _switchTo(local, (x) => x.checkoutTracking(b.full, local, how: how));
  }

  Future<String?> checkoutRemote(RemoteBranch b, RemoteChoice choice, {CheckoutHow? how}) =>
      choice.track ? trackRemote(b, name: choice.name, how: how) : detachTo(b, how: how);

  // Fast-forward bar -----------------------------------------------------------------------------

  /// The checked-out branch is behind its upstream and has nothing of its own, and the bar was not
  /// closed at this upstream commit; null otherwise.
  FastForwardOffer? get fastForwardOffer {
    final name = branches?.current;
    final o = name == null ? null : remotes.offerFor(name);
    return o == null || _closedBar[o.branch] == o.sha ? null : o;
  }

  /// Hide the bar until the upstream moves again.
  void closeFastForward() {
    final o = fastForwardOffer;
    if (o == null) return;
    _closedBar[o.branch] = o.sha;
    notifyListeners();
  }

  /// Bring the checked-out branch up to its upstream; [how] as for a switch with changes in the way.
  Future<String?> fastForward({CheckoutHow? how}) async {
    final o = fastForwardOffer;
    if (o == null) return null;
    final err = await act('fastForward', (b) => b.fastForward(o.branch, how: how));
    await loadRemotes();
    return err;
  }

  /// The actions below leave a file of the CONFLICTS group alone (null: nothing happened).
  Future<String?> discardFile(String path) async => isConflicted(path) ? null : act('discard', (b) => b.discard(path));

  /// Stage a hunk of the selected unstaged file, or unstage one of the selected staged file. Not
  /// optimistic: the other hunks' line numbers shift, only git knows them.
  Future<String?> toggleHunk(Hunk h) async {
    final path = selected!;
    if (isConflicted(path)) return null;
    return act(
      selectedStaged ? 'unstageHunk' : 'stageHunk',
      (b) => selectedStaged ? b.unstageHunk(path, h) : b.stageHunk(path, h),
    );
  }

  Future<String?> discardHunk(Hunk h) async {
    final path = selected!;
    if (isConflicted(path)) return null;
    return act('discardHunk', (b) => b.discardHunk(path, h));
  }

  /// Open the selected file in Neovim at [line] (new side only; deletions have no line there).
  Future<String?> openLine(int line, {required bool isOld}) async {
    final path = selected;
    if (isOld || path == null || !session.hasEditor) return null;
    return session.runEditor((e) => e.open(path, line));
  }

  @override
  void dispose() {
    _disposed = true;
    _gen++;
    _diffGen++;
    _diffTimer?.cancel();
    _prefetchGen++;
    store.removeListener(_onStore);
    store.refreshed.removeListener(_onRefreshed);
    session.historyChanged.removeListener(_onRefs);
    session.gitChanged.removeListener(_onHint);
    _gate.dispose();
    session.diffPrefs.removeListener(notifyListeners);
    diffScroll.dispose();
    for (final n in [...selectBottom, ...selectedIn]) {
      n.dispose();
    }
    _preview.dispose();
    super.dispose();
  }
}

/// A notice with no value: listeners read the state.
class _Notice extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// How a remote branch is checked out: detached, or as a local branch tracking it ([name]: its
/// name, null for the remote branch's own).
class RemoteChoice {
  const RemoteChoice.detach() : track = false, name = null;
  const RemoteChoice.track([this.name]) : track = true;

  final bool track;
  final String? name;
}

/// What a status row shows for [f] on its side: conflicted, untracked, added, deleted, renamed or
/// modified.
String fileKind(StatusFile f, {required bool staged}) {
  if (f.conflicted) return 'conflicted';
  if (f.untracked) return 'untracked';
  return switch (staged ? f.index : f.worktree) {
    'A' => 'added',
    'D' => 'deleted',
    'R' => 'renamed',
    _ => 'modified',
  };
}
