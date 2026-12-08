import 'dart:async';

import 'package:flutter/widgets.dart';

import '../backend/repo_backend.dart';
import 'merge_conflict.dart';
import '../backend/models.dart';
import '../local/local_backend.dart';
import '../timing/ui_timing.dart';
import 'list_pair.dart';
import 'action_queue.dart';
import 'diff_cache.dart';
import 'discard_target.dart';
import 'page_stepper.dart';
import 'prefs.dart' show RemotePick;
import 'session.dart';
import 'shown_gate.dart';
import 'status_store.dart';

export 'discard_target.dart';

part 'changes_diffs.dart';
part 'changes_panes.dart';
part 'changes_actions.dart';
part 'changes_remotes.dart';

/// The panes of the Changes view, in visual order: the branch switcher, CONFLICTS (files git marks
/// unmerged in this checkout; only while there are some), STAGED, CHANGES, the diff (the commit
/// message is a text field between CHANGES and the diff; Tab visits it too).
enum ChangesPane { branch, conflicts, staged, unstaged, diff }

/// Fields and list helpers shared by the Changes mixins.
class _ChangesFields extends ChangeNotifier {
  _ChangesFields(this.session);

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

  /// The part of the Changes view the up / down keys act on; Left / Right and Tab switch.
  ChangesPane _pane = ChangesPane.staged;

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

  /// Diff cache storage; cleared on refresh and when the store is mid-action.
  final _cache = DiffCache();
  int _cacheEpoch = -1;

  bool _remotesStale = true;
  String? _remotesRoot;

  @override
  void notifyListeners() {
    if (_disposed) return;
    _paneShown = _pane;
    _publishSelection();
    super.notifyListeners();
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

  /// A ref moved (a commit, a fetch, a switch): the next status refresh reads the remotes again.
  void _onRefs() => _remotesStale = true;

  /// Files in list order: the conflicts, staged, then the rest, each with its side.
  List<(String, bool)> get _order => [
    for (final f in conflicted) (f.path, false),
    for (final f in staged) (f.path, true),
    for (final f in unstaged) (f.path, false),
  ];

  /// STAGED has nothing to show: the room it had ("most room") goes to CHANGES, which unfolds.
  void _handOverRoom() {
    if (staged.isNotEmpty || lists.dominant != 0) return;
    lists.dominant = 1;
    lists.collapsed[1] = false;
  }
}

/// State of the Changes view: working tree vs HEAD, the selected file's diff, and actions.
class ChangesState extends _ChangesFields
    with _ChangesDiffs, _ChangesPanes, _ChangesActions, _ChangesRemotes {
  ChangesState(super.session) {
    _gate = ShownGate(session.shownMode, const {'changes'}, _reconcileNow);
    store.addListener(_onStore);
    store.refreshed.addListener(_onRefreshed);
    session.historyChanged.addListener(_onRefs);
    session.gitChanged.addListener(_onHint);
    session.diffPrefs.addListener(notifyListeners);
    refresh();
  }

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
