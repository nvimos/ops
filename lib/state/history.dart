import 'package:flutter/foundation.dart';

import '../query_filter.dart';

import '../backend/models.dart';
import '../backend/repo_backend.dart';
import '../timing/ui_timing.dart';
import 'history_autofetch.dart';
import 'history_columns.dart';
import 'history_graph.dart';
import 'history_panes.dart';
import 'history_lanes.dart';
import 'history_unmerged.dart';
import 'session.dart';
import 'shown_gate.dart';

export 'history_columns.dart';
export 'history_graph.dart';
export 'history_panes.dart';
export 'history_lanes.dart';
export 'history_unmerged.dart';

/// The time ranges of the History graph, narrow to wide; the label steps to the next one, and from
/// the full history back to the first.
enum HistoryRange {
  days7('7 days', '7.days.ago'),
  days30('30 days', '30.days.ago'),
  months6('6 months', '6.months.ago'),
  year1('1 year', '1.year.ago'),
  years3('3 years', '3.years.ago'),
  all('full history', '');

  const HistoryRange(this.label, this.since);

  /// Where a repo without a saved range starts.
  static const initial = days7;

  final String label;

  /// git's `--since`; empty for everything.
  final String since;

  HistoryRange get next => values[(index + 1) % values.length];

  static HistoryRange? byName(String? name) {
    for (final r in values) {
      if (r.name == name) return r;
    }
    return null;
  }
}

/// Which part of the History mode has the keys.
enum HistoryPane { list, files, diff }

/// The views of the History mode: the graph with its detail, and the full-pane ones beside it.
enum HistorySub { graph, unmerged, lanes, worktrees }

/// Commits per load; the next page comes when the list reaches its end.
const historyPage = 500;

/// At most this many older commits of the branches in the range are pulled in.
const _extraLimit = 2000;

/// The default branch of [br]: main, else master, else the current one.
String? defaultBranchOf(Branches br) {
  final names = br.list.map((b) => b.name).toSet();
  if (names.contains('main')) return 'main';
  if (names.contains('master')) return 'master';
  return br.current ?? (br.list.isEmpty ? null : br.list.first.name);
}

/// The History mode: the graph of the local branches in a time range, with filters, the grouped
/// stack view, and the detail of the selected commit. The selection, the detail, the file, the
/// pane and the merge toggle are notifiers of their own, so a move rebuilds the highlight and the
/// detail, not the list.
class HistoryState extends ChangeNotifier {
  /// [fetchEvery] and [now] are for tests: the interval of the auto-fetch and its clock.
  HistoryState(this.session, {Duration fetchEvery = autoFetchEvery, DateTime Function()? now}) {
    _gate = ShownGate(session.shownMode, const {'history'}, _onGit);
    session.historyChanged.addListener(_onHistory); // not every working-tree write (TASK-250)
    autoFetch = HistoryAutoFetch(session, isActive: () => _active, onMoved: refresh, every: fetchEvery, now: now);
  }

  final Session session;

  /// Fetches the remotes while the mode is shown (the header shows its note).
  late final HistoryAutoFetch autoFetch;

  /// Everything loaded, and what the filters leave of it (the list shows [shown]).
  HistoryGraph? graph;
  HistoryGraph? shown;
  bool loading = false;
  String? error;

  HistoryRange range = HistoryRange.initial;

  // The unmerged map ------------------------------------------------------------------------------

  /// Which view fills the pane: the graph with its detail, or one of the full-pane sub views (all
  /// but the graph read the same load, [loadUnmerged]).
  HistorySub sub = HistorySub.graph;

  /// The map of the checked-out branch and the branches not merged into it.
  bool get overview => sub == HistorySub.unmerged;

  /// The Lanes view: one column per unmerged branch, no crossing lines.
  bool get lanes => sub == HistorySub.lanes;

  /// The table of the repository's worktrees.
  bool get worktreeTable => sub == HistorySub.worktrees;

  /// A full-pane view stands in for the graph.
  bool get subView => sub != HistorySub.graph;

  /// The map's and the lanes' data, and what it is doing while it loads; null with no error before
  /// the first load.
  UnmergedMap? unmerged;
  LanesMap? lanesMap;
  bool unmergedLoading = false;
  String? unmergedError;

  /// Every worktree of the repository, the main checkout first (empty when it cannot be told), and
  /// why it could not be told.
  List<Worktree> worktreeList = const [];
  String? worktreeError;

  /// The branches checked out in a linked worktree: branch → folder.
  Map<String, String> get worktrees => {
    for (final w in worktreeList)
      if (!w.isMain && w.branch != null) w.branch!: w.path,
  };

  /// Told when the shown [sub] changes (not on every other notification), so the shell swaps the
  /// split and the sub views, and the view bar moves its highlight, without rebuilding both.
  final overviewChanged = ValueNotifier<HistorySub>(HistorySub.graph);

  int _unmergedGen = 0;

  /// More of the range is left to load, and a page is on its way.
  bool more = false;
  bool paging = false;

  // Filters --------------------------------------------------------------------------------------

  /// Text over subjects, authors and hashes; a path (only the commits that touched it); the root of
  /// the stack shown alone.
  String query = '';
  bool Function(String) _queryMatcher = (_) => true;
  String path = '';
  String? stackRoot;

  /// The grouped view: one heading per stack; its items, and the folded headings.
  bool grouped = false;
  List<GroupItem> groups = const [];
  final Set<String> _folded = {};

  // Selection and detail ---------------------------------------------------------------------------

  /// The selected row of [shown].
  final selection = ValueNotifier<int?>(null);

  /// The selected commit's detail: null while it loads.
  final detail = ValueNotifier<CommitInfo?>(null);
  final detailError = ValueNotifier<String?>(null);

  /// The selected file of the detail (its index in the files), whose diff is shown.
  final file = ValueNotifier<int?>(null);
  final pane = ValueNotifier(HistoryPane.list);

  /// The divider and the detail's show / hide choice.
  late final panes = HistoryPanes(session.prefs);

  /// The columns of the rows; a notifier of its own, so a toggle rebuilds only the visible rows.
  late final columns = HistoryColumns(session.prefs);

  /// On a merge: show what the merge itself did (the combined diff) instead of everything it
  /// brought in. Back to off on the next commit.
  final combined = ValueNotifier(false);

  final _cache = <String, CommitInfo>{};
  List<GraphCommit> _range = const [], _extra = const [];
  List<GraphCommit>? _pathCommits;
  Branches? _branches;
  Set<String> _remotes = defaultRemotes;

  /// The ref filter's refs as git gets them (empty: the default recipe), and every ref's tip.
  List<String> _revs = const [];
  Map<String, String> _tips = const {};

  /// Whether the History mode is the one shown (the shell tells); the auto-fetch runs only then.
  bool get isActive => _active;
  bool _active = false;

  /// The shell shows or hides the History mode (also the mode the app starts in).
  void active(bool value) {
    if (_active == value) return;
    _active = value;
    autoFetch.sync();
  }

  String? _root;
  int _gen = 0;
  bool _loaded = false;
  bool _disposed = false;

  // The ref filter -------------------------------------------------------------------------------

  /// Where the ticked refs are kept per repository (scoped prefs; no global value).
  static const refsKey = 'historyRefs';

  /// What is ticked for this repository: a local branch by its name, a remote one by `remote/name`.
  /// Refs that are gone for now stay in the list and draw again when they come back.
  List<String> get ticks => session.prefs.scopedStrings(refsKey, repo: session.repo?.root) ?? const [];

  /// The local branches the filter can tick.
  List<String> get branchNames => [for (final b in _branches?.list ?? const <Branch>[]) b.name];

  /// Whether a filter is set and some of its refs exist, so the graph shows them and not the default.
  bool get refsApplied => _revs.isNotEmpty;

  /// Tick [refs]; none ticked is the default recipe again.
  void setTicks(Set<String> refs) {
    final root = session.repo?.root;
    if (root == null) return;
    final list = refs.toList()..sort();
    if (listEquals(list, ticks)) return;
    list.isEmpty ? session.prefs.clearRepoValue(refsKey, root) : session.prefs.setRepoValue(refsKey, root, list);
    _range = const [];
    refresh();
  }

  void clearTicks() => setTicks(const {});

  /// The full refs of the ticked names that exist now, and every tip, from [br] and [rb]. A name of
  /// a remote branch is that branch; a local one named like it is ticked as `heads/<name>`
  /// ([BranchPickerState.tickKey]), so the two stay apart.
  void _resolveTicks(Branches br, RemoteBranches rb) {
    final tips = <String, String>{
      for (final b in br.list) 'refs/heads/${b.name}': b.sha,
      for (final b in rb.branches) b.ref: b.sha,
    };
    _tips = tips;
    String? refOf(String t) {
      if (t.startsWith('heads/') && tips.containsKey('refs/heads/${t.substring(6)}')) return 'refs/heads/${t.substring(6)}';
      if (tips.containsKey('refs/remotes/$t')) return 'refs/remotes/$t';
      if (tips.containsKey('refs/heads/$t')) return 'refs/heads/$t';
      return null;
    }

    _revs = [for (final t in ticks) ?refOf(t)];
  }

  bool get hasFilter => query.isNotEmpty || path.isNotEmpty || stackRoot != null;

  /// Load once, when the mode is first shown.
  void ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    refresh();
  }

  /// Hidden, a hint only marks the mode stale; it reloads once when shown (TASK-192).
  late final ShownGate _gate;

  void _onHistory() {
    if (_loaded && !_gate.defer()) refresh();
  }

  void _onGit() {
    if (_loaded) refresh();
  }

  String get _rangeKey => 'historyRange:${_root ?? ''}';

  Future<void> refresh() => UiTiming.instance.time('history.refresh', _refresh);

  /// Load the range: the saved one for this repo; a first visit starts at 7 days. A range with no
  /// commit widens on its own, step by step (a first visit keeps what it found).
  Future<void> _refresh() async {
    final b = session.backend;
    if (b == null) return;
    final gen = ++_gen;
    final root = session.repo?.root;
    final keep = selectedRow?.commit.sha;
    if (root != _root || graph == null) {
      _root = root;
      range = HistoryRange.byName(session.prefs.text(_rangeKey)) ?? HistoryRange.initial;
    }
    final saved = session.prefs.text(_rangeKey) != null;
    loading = true;
    if (subView) {
      unmerged = null; // reloaded after this history load, below
      lanesMap = null;
    }
    notifyListeners();
    try {
      final remotesRead = _remoteBranches(b); // beside the branches: one round trip less on the relay
      final br = await b.branches();
      final rb = await remotesRead;
      final names = rb.remotes.isEmpty ? defaultRemotes : {for (final r in rb.remotes) r.name};
      _resolveTicks(br, rb);
      var r = range;
      var page = await b.graph(limit: _range.length > historyPage ? _range.length : historyPage, since: r.since, revs: _revs);
      while (page.isEmpty && r != HistoryRange.all) {
        r = r.next;
        page = await b.graph(since: r.since, revs: _revs);
      }
      if (gen != _gen || _disposed) return;
      range = r;
      if (!saved) session.prefs.setText(_rangeKey, r.name);
      _branches = br;
      _remotes = names;
      _range = page;
      more = page.length >= historyPage;
      _extra = await _olderOfBranches(b, br, page);
      if (path.isNotEmpty) _pathCommits = await b.graph(path: path, since: range.since, revs: _revs);
      if (gen != _gen || _disposed) return;
      error = null;
      _cache.clear();
      _rebuild(keep);
    } catch (e) {
      if (gen != _gen || _disposed) return;
      final text = '$e';
      error = text.contains('graph') && text.contains('nil')
          ? 'History needs a newer relay (nvimos.git.graph): update ../nvimos-relay'
          : text;
    } finally {
      if (gen == _gen && !_disposed) {
        loading = false;
        notifyListeners();
      }
    }
    // History changed under the map: load it again while it is the pane on screen.
    if (gen == _gen && !_disposed && subView) loadUnmerged();
  }

  /// The remotes and their branches, for the graph's labels and the ref filter; none when the
  /// backend cannot tell (an older relay, or a backend that has not got the call yet).
  Future<RemoteBranches> _remoteBranches(RepoBackend b) async {
    try {
      return await b.remoteBranches();
    } catch (_) {
      return RemoteBranches.none();
    }
  }

  /// The commits of the branches with commits in [page] that are older than the range: back to
  /// where each leaves the default branch, so a band never starts out of nowhere.
  Future<List<GraphCommit>> _olderOfBranches(RepoBackend b, Branches br, List<GraphCommit> page) async {
    if (range == HistoryRange.all) return const [];
    if (_revs.isNotEmpty) return _olderOfRefs(b, br, page);
    final base = defaultBranchOf(br);
    final inRange = {for (final c in page) c.sha};
    final names = [
      for (final x in br.list)
        if (x.name != base && inRange.contains(x.sha)) x.name,
    ];
    if (base == null || names.isEmpty) return const [];
    return b.graph(limit: _extraLimit, revs: ['^$base', ...names]);
  }

  /// The filter's version of the above: the ticked refs with commits in [page], back to where each
  /// leaves the base, which is the default branch when it is ticked, else the first ticked ref.
  Future<List<GraphCommit>> _olderOfRefs(RepoBackend b, Branches br, List<GraphCommit> page) async {
    final d = defaultBranchOf(br);
    final base = _revs.firstWhere((r) => d != null && (r == 'refs/heads/$d' || r == 'refs/remotes/origin/$d'), orElse: () => _revs.first);
    final inRange = {for (final c in page) c.sha};
    final tips = [
      for (final r in _revs)
        if (r != base && inRange.contains(_tips[r])) r,
    ];
    if (tips.isEmpty) return const [];
    return b.graph(limit: _extraLimit, revs: ['^$base', ...tips]);
  }

  /// The next page of the range, when the list reached its end.
  Future<void> loadMore() async {
    final b = session.backend;
    if (b == null || !more || paging || loading) return;
    paging = true;
    notifyListeners();
    final gen = _gen;
    try {
      final page = await b.graph(skip: _range.length, since: range.since, revs: _revs);
      if (gen != _gen || _disposed) return;
      _range = [..._range, ...page];
      more = page.length >= historyPage;
      _rebuild(selectedRow?.commit.sha);
    } catch (e) {
      error = '$e';
    } finally {
      paging = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// The range from the header: kept per repo, loaded from its first page.
  void setRange(HistoryRange r) {
    range = r;
    session.prefs.setText(_rangeKey, r.name);
    _range = const [];
    refresh();
  }

  void stepRange() => setRange(range.next);

  /// Open or close the unmerged map; opening loads it afresh.
  void toggleOverview() => _toggle(HistorySub.unmerged);

  /// Back to the graph from whichever sub view is shown.
  void showGraph() {
    if (subView) _toggle(sub);
  }

  /// The next view in the order of the view bar: Graph, Unmerged, Lanes, Worktrees, Graph...
  void nextSub() {
    sub = HistorySub.values[(sub.index + 1) % HistorySub.values.length];
    _viewChanged();
  }

  /// Open or close the Lanes view (it shares the load with the map).
  void toggleLanes() => _toggle(HistorySub.lanes);

  /// Open or close the table of worktrees (the same load).
  void toggleWorktrees() => _toggle(HistorySub.worktrees);

  /// A view's own key opens it, or goes back to the graph when it is the one shown; from another
  /// sub view it goes there.
  void _toggle(HistorySub to) {
    sub = sub == to ? HistorySub.graph : to;
    _viewChanged();
  }

  void _viewChanged() {
    unmergedError = null;
    overviewChanged.value = sub;
    if (subView) loadUnmerged();
    notifyListeners();
  }

  /// Load the branches and a graph of all local branches (no revs: the backend's default recipe)
  /// and build the map from it.
  Future<void> loadUnmerged({bool force = false}) async {
    final b = session.backend;
    if (b == null || (unmergedLoading && !force)) return;
    final gen = ++_unmergedGen;
    unmergedLoading = true;
    unmergedError = null;
    notifyListeners();
    try {
      // first and on its own: an older relay lacks it, and the map and the lanes still load
      try {
        final list = await b.worktrees();
        if (gen == _unmergedGen && !_disposed) {
          worktreeList = list;
          worktreeError = null;
        }
      } catch (e) {
        if (gen == _unmergedGen && !_disposed) {
          worktreeList = const [];
          worktreeError = '$e';
        }
      }
      final br = await b.branches();
      final commits = await b.graph(limit: 4000, since: '');
      if (gen != _unmergedGen || _disposed) return;
      final graph = HistoryGraph.build(commits, br.list, current: br.current, complete: false);
      unmerged = buildUnmergedMap(br, graph);
      lanesMap = buildLanes(br, graph);
    } catch (e) {
      if (gen != _unmergedGen || _disposed) return;
      unmerged = null;
      lanesMap = null;
      unmergedError = '$e';
    } finally {
      if (gen == _unmergedGen && !_disposed) {
        unmergedLoading = false;
        notifyListeners();
      }
    }
  }

  void _rebuild(String? keep) {
    final br = _branches;
    if (br == null) return;
    graph = HistoryGraph.build(topoMerge(_range, _extra), br.list, current: br.current, complete: !more, remotes: _remotes);
    _applyFilters(keep);
  }

  /// Make [shown] from [graph] and the filters, keep the selected commit when it is still shown.
  void _applyFilters(String? keep) {
    final g = graph;
    if (g == null) return;
    if (!hasFilter) {
      shown = g;
    } else {
      final source = path.isNotEmpty ? (_pathCommits ?? const <GraphCommit>[]) : [for (final r in g.rows) r.commit];
      final stack = stackRoot == null ? null : g.stacks.where((s) => s.root == stackRoot).firstOrNull;
      final segs = stack == null ? null : {for (final s in stack.branches) s.index};
      bool keepIt(GraphCommit c) {
        if (segs != null && !segs.contains(g.owners[c.sha]) && c.sha != stack!.base) return false;
        if (query.trim().isEmpty) return true;
        // Fields joined with newlines, so a phrase (or a '.' pattern) cannot match across
        // subject, author and sha; the full sha is its own field, searched within itself.
        return _queryMatcher('${c.subject}\n${c.author}\n${c.sha}'.toLowerCase());
      }

      shown = g.only([for (final c in source) if (keepIt(c)) c]);
    }
    _regroup();
    final s = shown!;
    final at = keep == null ? null : s.bySha[keep];
    final next = at ?? (s.rows.isEmpty ? null : 0);
    final changed = next == null || s.rows[next].commit.sha != keep;
    selection.value = next;
    if (changed || detail.value == null) _loadDetail();
    notifyListeners();
  }

  void _regroup() {
    final s = shown;
    groups = grouped && s != null ? groupByStack(s, _folded) : const [];
  }

  // Filters and views ------------------------------------------------------------------------------

  void setQuery(String q) {
    if (q == query) return;
    query = q;
    _queryMatcher = compileQueryMatcher(q);
    _applyFilters(selectedRow?.commit.sha);
  }

  /// Only the commits that touched [p] (a file or a folder); '' for all again.
  Future<void> setPath(String p) async {
    final value = p.trim();
    if (value == path) return;
    path = value;
    _pathCommits = null;
    if (value.isEmpty) {
      _applyFilters(selectedRow?.commit.sha);
      return;
    }
    final b = session.backend;
    if (b == null) return;
    loading = true;
    notifyListeners();
    List<GraphCommit>? found;
    final err = await session.run((x) async => found = await x.graph(path: value, since: range.since, revs: _revs));
    if (_disposed || path != value) return;
    loading = false;
    error = err;
    _pathCommits = found ?? const [];
    _applyFilters(selectedRow?.commit.sha);
  }

  /// Only the stack of the selected commit, with the commit it starts from; again: everything.
  void toggleStack() {
    if (stackRoot != null) {
      stackRoot = null;
    } else {
      final row = selectedRow;
      final stack = row == null ? null : shown?.stackOf(row);
      if (stack == null) return;
      stackRoot = stack.root;
    }
    _applyFilters(selectedRow?.commit.sha);
  }

  void clearFilters() {
    if (!hasFilter) return;
    query = '';
    path = '';
    stackRoot = null;
    _pathCommits = null;
    _applyFilters(selectedRow?.commit.sha);
  }

  void toggleGrouped() {
    grouped = !grouped;
    _regroup();
    notifyListeners();
  }

  /// Fold or unfold a stack's heading ('': the commits in no stack, folded at first).
  void toggleFold(String key) {
    _folded.contains(key) ? _folded.remove(key) : _folded.add(key);
    _regroup();
    notifyListeners();
  }

  // Selection --------------------------------------------------------------------------------------

  GraphRow? get selectedRow {
    final g = shown, s = selection.value;
    if (g == null || s == null || s < 0 || s >= g.rows.length) return null;
    return g.rows[s];
  }

  void select(int row) {
    final g = shown;
    if (g == null || g.rows.isEmpty) return;
    final at = row.clamp(0, g.rows.length - 1);
    if (at >= g.rows.length - 20 && !hasFilter) loadMore();
    if (at == selection.value) return;
    selection.value = at;
    combined.value = false;
    _loadDetail();
  }

  /// Select the commit [sha] when it is shown (a parent link); false when it is not.
  bool selectSha(String sha) {
    final at = shown?.bySha[sha];
    if (at == null) return false;
    select(at);
    pane.value = HistoryPane.list;
    return true;
  }

  /// The rows in the order the grouped view shows them (only unfolded commits).
  List<int> get _groupOrder => [for (final i in groups) if (i is CommitItem) i.row];

  void move(int delta) {
    switch (pane.value) {
      case HistoryPane.list:
        if (!grouped) {
          select((selection.value ?? -1) + delta);
          return;
        }
        final order = _groupOrder;
        if (order.isEmpty) return;
        final at = order.indexOf(selection.value ?? -1);
        select(order[(at < 0 ? 0 : at + delta).clamp(0, order.length - 1)]);
      case HistoryPane.files:
        final n = detail.value?.files.length ?? 0;
        if (n > 0) file.value = ((file.value ?? -1) + delta).clamp(0, n - 1);
      case HistoryPane.diff:
        break;
    }
  }

  /// Right / Left: list → files → diff and back. Right from the list shows a hidden detail and goes
  /// into it, also when it has no files (yet).
  void movePane(int dir) {
    final hasFiles = (detail.value?.files.length ?? 0) > 0;
    final inList = pane.value == HistoryPane.list;
    final opens = dir > 0 && inList && !detailShown;
    if (opens && !panes.single) panes.setDetailOn(true);
    final last = hasFiles ? 2 : (opens || !inList ? 1 : 0);
    final next = (pane.value.index + dir).clamp(0, last);
    if (next == HistoryPane.files.index && file.value == null && hasFiles) file.value = 0;
    pane.value = HistoryPane.values[next];
  }

  /// The detail is on screen. With room for one side only, that is the side with the keys.
  bool get detailShown => panes.single ? pane.value != HistoryPane.list : panes.detailOn.value;

  /// The header's button: show or hide the detail. With room for one side only it switches the side
  /// and leaves the saved choice alone.
  void toggleDetail() {
    if (detailShown) {
      if (!panes.single) panes.setDetailOn(false);
      pane.value = HistoryPane.list;
    } else if (panes.single) {
      movePane(1);
    } else {
      panes.setDetailOn(true);
    }
  }

  /// The layout found another [fit]: a detail that is hidden now does not keep the keys.
  void setFit(HistoryFit fit) {
    if (_disposed) return;
    panes.fit.value = fit;
    if (!detailShown) pane.value = HistoryPane.list;
  }

  void openFile(int i) {
    file.value = i;
    pane.value = HistoryPane.files;
  }

  /// On a merge: switch between everything it brought in and what it did itself.
  void toggleCombined() {
    if (!(selectedRow?.commit.isMerge ?? false)) return;
    combined.value = !combined.value;
    _loadDetail(keepCombined: true);
  }

  Future<void> _loadDetail({bool keepCombined = false}) async {
    final row = selectedRow;
    file.value = null;
    detailError.value = null;
    if (!keepCombined) combined.value = false;
    if (row == null) {
      detail.value = null;
      return;
    }
    final sha = row.commit.sha;
    final cc = combined.value;
    final key = '$sha${cc ? ':cc' : ''}';
    final hit = _cache[key];
    if (hit != null) {
      detail.value = hit;
      return;
    }
    detail.value = null;
    CommitInfo? info;
    final err = await session.run((b) async => info = await b.commitInfo(sha, combined: cc));
    if (_disposed || selectedRow?.commit.sha != sha || combined.value != cc) return;
    if (info != null) {
      _cache[key] = info!;
      detail.value = info;
    } else {
      detailError.value = err;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    session.historyChanged.removeListener(_onHistory);
    _gate.dispose();
    autoFetch.dispose();
    overviewChanged.dispose();
    selection.dispose();
    detail.dispose();
    detailError.dispose();
    file.dispose();
    pane.dispose();
    combined.dispose();
    panes.dispose();
    columns.dispose();
    super.dispose();
  }
}
