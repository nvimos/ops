import 'package:flutter/widgets.dart';

import '../backend/repo_backend.dart';
import '../backend/models.dart';
import '../timing/ui_timing.dart';
import 'list_pair.dart';
import 'merge_conflict.dart';
import 'page_stepper.dart';
import 'picker_focus.dart';
import 'session.dart';
import 'shown_gate.dart';

export 'diff_prefs.dart' show DiffLayout;
export 'list_pair.dart' show dirOf, compareTreeOrder;

/// The part of the Pull request view the list keys (j/k, gg/G, Enter) act on; Tab cycles them.
enum PrPane { files, commits, diff }

/// State of the Pull request view: two revisions, their commits and the base...head diff, or one
/// commit's diff when narrowed to it.
class PrState extends ChangeNotifier {
  PrState(this.session) {
    _gate = ShownGate(session.shownMode, const {'pullRequest'}, refresh);
    session.historyChanged.addListener(_onHistory); // branches, not working-tree writes (TASK-250)
    session.diffPrefs.addListener(notifyListeners);
    refresh();
  }

  /// Hidden, a hint only marks the mode stale; it refreshes once when shown (TASK-192).
  late final ShownGate _gate;

  void _onHistory() {
    if (!_gate.defer()) refresh();
  }

  final Session session;
  Branches? branches;
  String? base, head;

  /// Whether base / head is a remote branch (`origin/main`) and not a local one: the names alone
  /// can't say, a local branch may be called `origin/x`. Merge and rebase need both local.
  bool baseRemote = false, headRemote = false;

  /// The remotes' branches and each local branch's track, read with every refresh (the backend
  /// caches it; ops-remote-branches). Empty without remotes, or on a backend that lacks the call.
  RemoteBranches remotes = RemoteBranches.none();

  /// The ref git gets for [name]: `refs/remotes/<name>`, `refs/heads/<name>` for a local branch, and
  /// anything else (a tag, a sha, `HEAD~2`) as typed.
  String refOf(String name, {required bool remote}) {
    if (remote) return 'refs/remotes/$name';
    // the branch list gives every local branch its own name (`lstrip=2`, never git's `heads/x`)
    return branchNames.contains(name) ? 'refs/heads/$name' : name;
  }

  String? get baseRef => base == null ? null : refOf(base!, remote: baseRemote);
  String? get headRef => head == null ? null : refOf(head!, remote: headRemote);

  /// Whether [name] picked without saying which kind is a remote branch: not a local one, and listed
  /// under a remote.
  bool _looksRemote(String name) => !branchNames.contains(name) && remotes.branches.any((b) => b.full == name);

  /// Both sides are local branches (or revisions): the only case Merge and Rebase run in.
  bool get bothLocal => !baseRemote && !headRemote;

  /// Why Merge and Rebase are dimmed, naming the side that blocks; null when they may run.
  String? get integrateBlock {
    if (bothLocal) return null;
    String side(String label, String? name) => '$label $name is a remote branch';
    final why = [
      if (headRemote) side('head', head),
      if (baseRemote) side('base', base),
    ].join(' and ');
    return "$why: Ops doesn't update it";
  }

  // Fast-forward bar ---------------------------------------------------------------------------------

  /// The upstream sha a bar was closed at, per local branch: it returns when the upstream moves.
  final Map<String, String> _closedAt = {};
  final Set<String> _forwarding = {};

  /// The local sides behind their upstream with nothing of their own, bar closed or not.
  List<FastForwardOffer> get fastForwards {
    final seen = <String>{};
    return [
      for (final (name, remote) in [(base, baseRemote), (head, headRemote)])
        if (name != null && !remote && !_forwarding.contains(name) && seen.add(name))
          if (remotes.offerFor(name) case final o? when _closedAt[name] != o.sha) o,
    ];
  }

  /// The bar's close button: gone until the upstream moves.
  void closeFastForward(FastForwardOffer o) {
    _closedAt[o.branch] = o.sha;
    notifyListeners();
  }

  /// The tracked files with uncommitted changes a fast-forward of [branch] would overwrite: none
  /// unless [branch] is checked out. Reads the status afresh (this mode may not have shown it yet).
  Future<List<StatusFile>> fastForwardBlockers(String branch) async {
    if (session.repo?.head != branch) return const [];
    final store = session.store;
    await store.refresh();
    return [for (final f in store.status?.files ?? const <StatusFile>[]) if (!f.untracked) f];
  }

  /// Move [branch] to its upstream. The bar goes at once; a failure or a cancel brings it back.
  /// Returns the error text, or null. [how] is for uncommitted changes when [branch] is checked
  /// out; without it, for the checked-out branch [ask] is shown the changed files (maybe none) and
  /// answers how (null: cancel, nothing moves). Neither: the backend refuses with a message.
  Future<String?> fastForward(
    String branch, {
    CheckoutHow? how,
    Future<({CheckoutHow? how})?> Function(List<StatusFile> files)? ask,
  }) async {
    _forwarding.add(branch);
    notifyListeners();
    if (how == null && ask != null && session.repo?.head == branch) {
      final answer = await ask(await fastForwardBlockers(branch));
      if (answer == null) {
        _forwarding.remove(branch);
        notifyListeners();
        return null;
      }
      how = answer.how;
    }
    String? note;
    final err = await session.run((b) async => note = await b.fastForward(branch, how: how));
    if (note != null) session.notices.show(note!, failure: false);
    _forwarding.remove(branch);
    await refresh();
    return err;
  }

  static Future<RemoteBranches> _remotesOf(RepoBackend b) async {
    try {
      return await b.remoteBranches();
    } catch (_) {
      return RemoteBranches.none(); // RelayLacks, or a backend without the call
    }
  }
  List<Commit> commits = [];
  PrDiff? diff;
  String? selected; // path of the selected file
  bool loading = false;

  /// The files a merge of head into base would conflict on: shown as their own group, kept out of
  /// the file tree. Empty when the merge is clean or the check fails.
  List<String> conflictFiles = const [];

  /// Why the conflict check failed (no such branch, a git error), or null: the group shows it, and
  /// the lists stay as they are.
  String? conflictError;

  Future<List<String>> _conflictsIfMerged(RepoBackend b, String base, String head) async {
    try {
      conflictError = null;
      return await b.mergePreflight(base, head);
    } catch (e) {
      conflictError = '$e';
      return const [];
    }
  }
  String? error;

  /// The commit the file tree and diff are narrowed to; null: the full base..head range.
  Commit? narrowed;

  // View choices, for this session only (layout and wrap are shared with Changes).
  DiffLayout get layout => session.diffPrefs.layout;
  bool get wrap => session.diffPrefs.wrap;

  /// FILES CHANGED (0) over COMMITS (1); files have the room at start.
  final lists = ListPair();
  Set<String> collapsedDirs = {};

  /// Where the keys act: the active pane, the commit under the cursor, the current hunk of the
  /// selected file (-1: none yet).
  PrPane pane = PrPane.files;
  int commitCursor = 0;
  int hunk = -1;

  /// The revision pickers' focus, so keys can jump to them.
  final baseFocus = PickerFocusNode(debugLabel: 'base picker');
  final headFocus = PickerFocusNode(debugLabel: 'head picker');
  /// Shift+P: opens the head picker's list of branches.
  final openHead = ValueNotifier<int>(0);

  int _gen = 0;
  String? _root;
  bool _disposed = false;

  /// The selected file for the file rows' highlight, and the diff pane's notice. A step inside the
  /// files list notifies these, not the whole state: only the two rows whose highlight changes and
  /// the diff pane rebuild (TASK-266; Changes has done the same since TASK-264).
  final selection = ValueNotifier<String?>(null);
  Listenable get preview => _preview;
  final _preview = _PrNotice();

  /// The active pane as the view last drew it: a step that changes the pane notifies the whole state.
  PrPane? _paneShown;

  @override
  void notifyListeners() {
    if (_disposed) return;
    _paneShown = pane;
    selection.value = selected;
    super.notifyListeners();
  }

  DiffFile? get selectedFile => diff?.files.where((f) => f.path == selected).firstOrNull;
  List<String> get branchNames => branches?.list.map((x) => x.name).toList() ?? [];

  /// The pickers list the tags too; off at the start.
  bool showTags = false;

  /// The tag names while [showTags] is on, newest first; else empty.
  List<String> tags = const [];

  /// The view bar's Tags button: the button changes at once, the tags follow from the backend.
  Future<void> toggleTags() async {
    showTags = !showTags;
    if (!showTags) tags = const [];
    notifyListeners();
    final b = session.backend;
    if (!showTags || b == null) return;
    final found = await _tagsOf(b);
    if (!showTags) return;
    tags = found;
    notifyListeners();
  }

  /// A hint, like [merged]: a backend without the call (an older relay) gives none.
  static Future<List<String>> _tagsOf(RepoBackend b) async {
    try {
      return await b.tags();
    } catch (_) {
      return const [];
    }
  }

  /// What a picker lists: the branches, then the tags, but what is picked on the other side.
  List<String> _namesWithout(String? other) => [...branchNames, ...tags].where((n) => n != other).toList();

  /// What the base picker lists: all but the pick for head (the same on both sides is an empty diff).
  List<String> get baseNames => _namesWithout(head);

  /// The branches already merged into base; the head picker strikes them through. A hint: a backend
  /// without the call (an older relay) gives none.
  Set<String> merged = const {};

  static Future<Set<String>> _mergedInto(RepoBackend b, String base) async {
    try {
      return await b.merged(base);
    } catch (_) {
      return const {};
    }
  }

  /// What the head picker lists: all but the pick for base.
  List<String> get headNames => _namesWithout(base);

  /// Reload branches, then commits and diff for the picked pair (keeps the selection).
  /// [base] and [head] may be any revision git accepts; only unknown branch names are replaced.
  Future<void> refresh() => UiTiming.instance.time('pr.refresh', _refresh);

  Future<void> _refresh() async {
    final b = session.backend;
    if (b == null) return;
    final gen = ++_gen;
    // Another repo (the Active Directory moved): start over with its default branches.
    final root = session.repo?.root;
    if (root != _root) {
      _root = root;
      base = head = selected = null;
      baseRemote = headRemote = false;
      _closedAt.clear();
      narrowed = null;
      collapsedDirs = {};
    }
    loading = true;
    notifyListeners();
    try {
      final remotesRead = _remotesOf(b); // beside the branches: one round trip less on the relay
      final br = await b.branches();
      if (gen != _gen) return;
      branches = br;
      final rb = await remotesRead;
      if (gen != _gen) return;
      remotes = rb;
      if (showTags) {
        final found = await _tagsOf(b);
        if (gen != _gen) return;
        if (showTags) tags = found;
      }
      final names = br.list.map((x) => x.name).toList();
      // Base: the checked-out branch; main or master only when HEAD is detached.
      if (base == null || base!.isEmpty) {
        final cur = br.current;
        base = cur != null && names.contains(cur)
            ? cur
            : (names.contains('main') ? 'main' : (names.contains('master') ? 'master' : cur));
      }
      if (head == null || head!.isEmpty) {
        final others = br.list.where((x) => x.name != base).toList()..sort((a, b) => b.date.compareTo(a.date));
        head = others.isNotEmpty ? others.first.name : base;
      }
      if (base != null && head != null && base != head) {
        final n = narrowed;
        final results = await Future.wait([
          b.log(baseRef!, headRef!),
          n == null ? b.diff(baseRef!, headRef!) : b.diff('${n.sha}~1', n.sha),
        ]);
        if (gen != _gen) return;
        commits = results[0] as List<Commit>;
        diff = results[1] as PrDiff;
        if (n != null && !commits.any((c) => c.sha == n.sha)) {
          narrowed = null;
          diff = await b.diff(baseRef!, headRef!);
          if (gen != _gen) return;
        }
      } else {
        commits = [];
        diff = null;
        narrowed = null;
      }
      merged = base == null ? const {} : await _mergedInto(b, baseRef!);
      if (gen != _gen) return;
      // The files that would conflict if head were merged into base (read only; a failure is shown
      // in the group, the lists stay). Only for two local branches: nothing is merged otherwise.
      conflictError = null;
      conflictFiles = base != null && head != null && base != head && narrowed == null && bothLocal
          ? await _conflictsIfMerged(b, base!, head!)
          : const [];
      if (gen != _gen) return;
      if (selected == null || selectedFile == null) {
        selected = diff?.files.firstOrNull?.path;
      }
      error = null;
    } catch (e) {
      if (gen != _gen) return;
      error = '$e';
    } finally {
      if (gen == _gen) {
        loading = false;
        notifyListeners();
      }
    }
  }

  /// Pick a side. [baseRemote] / [headRemote] say a remote branch was meant; left out, a name that is
  /// no local branch but is listed under a remote counts as remote.
  void pick({String? base, String? head, bool? baseRemote, bool? headRemote}) {
    if (base != null) {
      this.base = base.trim();
      this.baseRemote = baseRemote ?? _looksRemote(this.base!);
    }
    if (head != null) {
      this.head = head.trim();
      this.headRemote = headRemote ?? _looksRemote(this.head!);
    }
    selected = null;
    narrowed = null;
    refresh();
  }

  void swap() => pick(base: head, head: base, baseRemote: headRemote, headRemote: baseRemote);

  /// Whether there is something to merge: both sides are picked, local, and they differ.
  bool get canMerge =>
      bothLocal && base != null && head != null && base != head && (diff?.files.isNotEmpty ?? false);

  /// The merges with conflicts; the conflict layout shows the open one.
  ConflictController get conflicts => session.conflicts;

  /// Merge head into base, through the session's conflict controller (a pre-flight first; with
  /// conflicts the conflict layout opens). Refreshes the lists afterwards.
  /// [how] says what happens to my edits in the files the merge changes (see [mergeCheck]).
  Future<MergeResult> merge({MergeHow how = MergeHow.refuse}) async {
    final (b, h) = (base, head);
    if (b == null || h == null) return const MergeResult(error: 'pick a base and a head first');
    final r = await session.conflicts.merge(b, h, how: how);
    await refresh();
    return r;
  }

  /// What the merge of head into base would run into in the main checkout: asked before Merge.
  Future<MergeCheck> mergeCheck() async {
    final (b, h) = (base, head);
    if (b == null || h == null) return const MergeCheck();
    return session.conflicts.check(b, h);
  }

  /// Rebase head onto base beside the checkout (base moved during a merge); the error text or null.
  Future<String?> rebaseBeside() async {
    final (b, h) = (base, head);
    if (b == null || h == null) return 'pick a base and a head first';
    final err = await session.conflicts.rebaseBeside(b, h);
    await refresh();
    return err;
  }

  /// Whether head can be put on top of base: both sides are picked and they differ.
  bool get canRebase => bothLocal && base != null && head != null && base != head;

  /// Rebase head onto base (the backend checks head out when it is not the current branch).
  /// [error] is the error text or null; [upToDate] says head already had all of base.
  Future<({String? error, bool upToDate})> rebase() async {
    final (b, h) = (base, head);
    if (b == null || h == null) return (error: 'pick a base and a head first', upToDate: false);
    var result = '';
    final err = await session.run((x) async => result = await x.rebase(b, h));
    await refresh();
    return (error: err, upToDate: result == RepoBackend.upToDate);
  }

  void pickBase(String rev, {bool? remote}) => pick(base: rev, baseRemote: remote);
  void pickHead(String rev, {bool? remote}) => pick(head: rev, headRemote: remote);
  void showAllCommits() => narrow(null);
  void makeFilesDominant() => _lists(() => lists.toggleDominant(0));
  void makeCommitsDominant() => _lists(() => lists.toggleDominant(1));
  void toggleFiles() => _lists(() => lists.toggleCollapsed(0));
  void toggleCommits() => _lists(() => lists.toggleCollapsed(1));
  bool get filesCollapsed => lists.collapsed[0];
  bool get commitsCollapsed => lists.collapsed[1];

  void _lists(void Function() change) {
    change();
    if (!_panes.contains(pane)) pane = PrPane.diff;
    notifyListeners();
  }

  void select(String path) {
    if (path != selected) hunk = -1;
    selected = path;
    final unfolded = _expandTo(path);
    if (unfolded || pane != _paneShown) {
      notifyListeners();
    } else {
      selection.value = path;
      _preview.notify();
    }
  }

  /// A click in [p] (a file, a commit, the diff): that pane is the active one, as it is after a key
  /// that goes there. Not for a folded or empty pane.
  void clickPane(PrPane p) {
    if (!_panes.contains(p) || pane == p) return;
    pane = p;
    notifyListeners();
  }

  /// A click on commit [i]: the commits pane is active, the cursor is on it, and the diff narrows to it.
  void clickCommit(int i) {
    commitCursor = i;
    pane = PrPane.commits;
    narrow(commits[i]);
  }

  // Keys -------------------------------------------------------------------------------------------

  List<PrPane> get _panes => [
    if (!filesCollapsed) PrPane.files,
    if (!commitsCollapsed && commits.isNotEmpty) PrPane.commits,
    PrPane.diff,
  ];

  /// Tab / Shift+Tab: the base picker, the head picker, then the panes. Returns the picker to
  /// focus, or null when a pane takes the keys.
  FocusNode? nextPane(int delta) {
    final panes = _panes;
    final i = panes.indexOf(pane);
    final at = baseFocus.hasFocus ? 0 : (headFocus.hasFocus ? 1 : 2 + (i < 0 ? 0 : i));
    final to = (at + delta) % (panes.length + 2);
    if (to < 2) return to == 0 ? baseFocus : headFocus;
    pane = panes[to - 2];
    notifyListeners();
    return null;
  }

  /// The diff's scroll position: Up / Down in the diff pane scroll it, DiffScroll.step lines per press.
  final diffScroll = DiffScroll();

  /// The list pane the diff was entered from, for Left.
  PrPane _lastList = PrPane.files;

  /// Right: from a list to the diff. Left: from the diff back to the list it came from.
  void movePane(int delta) {
    final ps = _panes;
    if (pane != PrPane.diff) _lastList = pane;
    if (delta > 0) {
      pane = PrPane.diff;
    } else if (pane == PrPane.diff) {
      pane = ps.contains(_lastList) ? _lastList : ps.first;
    }
    notifyListeners();
  }

  /// j/k, arrows, gg/G, Ctrl+D/U: move in the active pane (the diff scrolls by lines).
  /// [big] (Shift): the diff scrolls [DiffScroll.bigStep] lines instead of [DiffScroll.step].
  /// One step past the end of a list goes to the pane visually next to it: past the last file to
  /// COMMITS, past the first commit to FILES, past the first file to the head picker, which is
  /// returned for the caller to focus.
  FocusNode? moveCursor(int delta, {bool big = false}) {
    switch (pane) {
      case PrPane.files:
        final files = treeOrder(diff?.files.map((f) => f.path) ?? const []);
        if (delta == 1 && files.isNotEmpty && selected == files.last) return _enter(PrPane.commits);
        if (delta == -1 && files.isNotEmpty && selected == files.first) return headFocus;
        selectNext(delta);
      case PrPane.commits:
        if (commits.isEmpty) return null;
        if (delta == -1 && commitCursor == 0) return _enter(PrPane.files);
        commitCursor = (commitCursor + delta).clamp(0, commits.length - 1);
        notifyListeners();
      case PrPane.diff:
        diffScroll.byLines(delta * (big ? DiffScroll.bigStep : DiffScroll.step));
    }
    return null;
  }

  /// Tab / Shift+Tab leave the cycle of the Pull request stops (base, head, panes) in [delta]'s
  /// direction: the mode rail is the stop before the first and after the last.
  bool leavesCycle(int delta) {
    final panes = _panes;
    final i = panes.indexOf(pane);
    final at = baseFocus.hasFocus ? 0 : (headFocus.hasFocus ? 1 : 2 + (i < 0 ? 0 : i));
    final to = at + delta;
    return to < 0 || to >= panes.length + 2;
  }

  /// The last stop of the cycle (the diff), for Shift+Tab from the rail.
  void goLastPane() {
    pane = _panes.last;
    notifyListeners();
  }

  /// Ctrl+Up / Ctrl+Down: the pane visually above or below, counting the two pickers (base, head,
  /// FILES CHANGED, COMMITS). Returns what gets the keyboard: a picker, or [shell] for a pane.
  /// Nothing is above the base picker or below the commits (the focus stays); the diff is alone in
  /// its column.
  FocusNode vertical(int dir, FocusNode shell) {
    final lists = _panes.where((p) => p != PrPane.diff).toList();
    final stay = baseFocus.hasFocus ? baseFocus : (headFocus.hasFocus ? headFocus : shell);
    final inPicker = baseFocus.hasFocus || headFocus.hasFocus;
    if (pane == PrPane.diff && !inPicker) return stay;
    final at = baseFocus.hasFocus ? 0 : (headFocus.hasFocus ? 1 : 2 + lists.indexOf(pane));
    final to = at + dir;
    if (to < 0 || to >= lists.length + 2) return stay;
    if (to < 2) return to == 0 ? baseFocus : headFocus;
    final target = lists[to - 2];
    if (target == PrPane.files && dir < 0) {
      _enter(PrPane.files); // coming up from COMMITS: the lowest visible file
    } else {
      pane = target;
      notifyListeners();
    }
    return shell;
  }

  /// Shift+[ and Shift+]: three items up or down in the active list; in the diff, a normal scroll.
  /// They stay inside the list (no hop to the neighbouring pane).
  void jump(int dir) => moveCursor(pane == PrPane.diff ? dir : dir * listJump);

  /// Items one Shift+[ / Shift+] moves in a list.
  static const listJump = 3;

  /// Bumps when the keyboard comes up into FILES CHANGED from COMMITS: the file tree selects the
  /// lowest visible file then.
  final selectBottomOfFiles = ValueNotifier<int>(0);

  /// Page Up / Page Down of FILES CHANGED and COMMITS, done by their lists (TASK-254).
  final filesPager = PageStepper(), commitsPager = PageStepper();

  /// Page Up / Page Down ([dir] -1 / 1): the active list a page less one row, its cursor with it;
  /// the diff a view less one line.
  void page(int dir) {
    switch (pane) {
      case PrPane.files:
        filesPager.page(dir);
      case PrPane.commits:
        commitsPager.page(dir);
      case PrPane.diff:
        diffScroll.page(dir);
    }
  }

  /// Make [p] the active pane when it can be reached (it is not folded or empty).
  FocusNode? _enter(PrPane p) {
    if (_panes.contains(p)) {
      pane = p;
      if (p == PrPane.files) selectBottomOfFiles.value++;
      notifyListeners();
    }
    return null;
  }

  /// ]c / [c: the next or previous hunk of the selected file.
  void moveHunk(int delta) {
    final n = selectedFile?.hunks.length ?? 0;
    if (n == 0) return;
    hunk = hunk < 0 ? (delta > 0 ? 0 : n - 1) : (hunk + delta).clamp(0, n - 1);
    notifyListeners();
  }

  /// Enter: on a commit, narrow to it; on a file, go to its diff.
  void enter() {
    if (pane == PrPane.commits && commits.isNotEmpty) return narrow(commits[commitCursor.clamp(0, commits.length - 1)]);
    if (pane == PrPane.files) {
      pane = PrPane.diff;
      notifyListeners();
    }
  }

  /// zc / zo: fold or unfold the selected file's folder.
  void foldSelected({required bool fold}) {
    final d = dirOf(selected ?? '');
    if (d.isEmpty) return;
    fold ? collapsedDirs.add(d) : collapsedDirs.remove(d);
    notifyListeners();
  }

  /// Show a diff line in Neovim: the working tree file when head is checked out and the view
  /// shows the full range, else a read-only copy at the revision (deleted lines: the old one).
  /// Returns the error text, or null.
  Future<String?> openInNeovim(int line, {required bool isOld}) {
    final f = selectedFile;
    if (f == null || head == null || !session.hasEditor) return Future.value(null);
    final n = narrowed;
    final rev = isOld ? (n == null ? diff!.mergeBase : '${n.sha}~1') : (n?.sha ?? headRef!);
    final path = isOld ? f.oldPath : f.path;
    final live = !isOld && n == null && !headRemote && session.repo?.head == head;
    return session.runEditor((e) => live ? e.open(path, line) : e.show(rev, path, line));
  }

  /// o: the current hunk's first changed line (or the file's first hunk) in Neovim.
  Future<String?> openCurrent() {
    final hunks = selectedFile?.hunks ?? const <Hunk>[];
    if (hunks.isEmpty) return openInNeovim(1, isOld: false);
    return openInNeovim(hunks[hunk < 0 ? 0 : hunk].firstChangedLine, isOld: false);
  }

  /// Show only [c]'s changes; the same commit again (or null) returns to the full range.
  void narrow(Commit? c) {
    narrowed = c == null || c.sha == narrowed?.sha ? null : c;
    hunk = -1;
    selected = null;
    refresh();
  }

  /// The mouse wheel stepping over FILES CHANGED: the next or previous file; the pane becomes active.
  void stepFile(int delta) {
    pane = PrPane.files;
    selectNext(delta);
  }

  /// The mouse wheel stepping over COMMITS: the cursor moves one commit (the diff narrows on click or Enter).
  void stepCommit(int delta) {
    if (commits.isEmpty) return;
    pane = PrPane.commits;
    commitCursor = (commitCursor + delta).clamp(0, commits.length - 1);
    notifyListeners();
  }

  /// Next / previous file in tree order (folders sorted, files sorted inside them).
  void selectNext(int delta) {
    final files = treeOrder(diff?.files.map((f) => f.path) ?? const []);
    if (files.isEmpty) return;
    final i = files.indexOf(selected ?? '');
    select(files[(i < 0 ? 0 : i + delta).clamp(0, files.length - 1)]);
  }

  void toggleLayout() => session.diffPrefs.toggleLayout();

  void cycleLayout() => session.diffPrefs.cycleLayout(conflict: conflicts.current != null);

  void setLayout(DiffLayout l) => session.diffPrefs.setLayout(l);

  void toggleWrap() => session.diffPrefs.toggleWrap();
  bool get hunkHeaders => session.diffPrefs.hunkHeaders;
  void toggleHunkHeaders() => session.diffPrefs.toggleHunkHeaders();

  void toggleDir(String dir) {
    collapsedDirs.contains(dir) ? collapsedDirs.remove(dir) : collapsedDirs.add(dir);
    notifyListeners();
  }

  /// Collapse every folder except the selected file's; or, when any is collapsed, expand all.
  void toggleAllDirs() {
    if (collapsedDirs.isNotEmpty) {
      collapsedDirs = {};
    } else {
      collapsedDirs = foldAll(diff?.files.map((f) => f.path) ?? const [], keep: selected);
    }
    notifyListeners();
  }

  void expandAllDirs() {
    if (collapsedDirs.isNotEmpty) toggleAllDirs();
  }

  void collapseAllDirs() {
    if (collapsedDirs.isEmpty) toggleAllDirs();
  }

  /// Unfolds the folder of [path]; true when it was folded.
  bool _expandTo(String path) => collapsedDirs.remove(dirOf(path));

  @override
  void dispose() {
    _disposed = true;
    selection.dispose();
    _preview.dispose();
    _gen++;
    session.historyChanged.removeListener(_onHistory);
    _gate.dispose();
    session.diffPrefs.removeListener(notifyListeners);
    baseFocus.dispose();
    headFocus.dispose();
    openHead.dispose();
    diffScroll.dispose();
    selectBottomOfFiles.dispose();
    super.dispose();
  }
}

/// Paths in the order the file tree shows them: folders sorted, files sorted inside them.
List<String> treeOrder(Iterable<String> paths) {
  return paths.toList()..sort(compareTreeOrder);
}

/// A notice with no value: listeners read the state.
class _PrNotice extends ChangeNotifier {
  void notify() => notifyListeners();
}
