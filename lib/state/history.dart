import 'package:flutter/foundation.dart';

import '../backend/models.dart';
import '../timing/ui_timing.dart';
import 'session.dart';

/// A line of work in the graph: a live branch's commits (claimed along its first-parent line), or
/// those of a branch that is gone, named from the merge that brought it in.
class Segment {
  Segment(this.index, this.name, {this.live = false, this.remote = false});

  final int index;
  final String name;

  /// A local branch that exists now (its tip carries the label).
  final bool live;

  /// A remote-tracking branch (`origin/main`) ahead of every local one.
  final bool remote;

  /// The merge that brought this line into another one, and that one's name (null: not merged,
  /// or merged by a fast-forward, which leaves no trace).
  String? mergedBy;
  String? mergedInto;

  /// The local branch this one is stacked on (its nearest other local ancestor), and the commits
  /// it has of its own.
  String? stackedOn;
  int commits = 0;
}

/// One lane edge of a row, from the top or to the bottom: the lane it starts in and the one it
/// ends in, with the segment whose colour it takes.
typedef LaneEdge = ({int from, int to, int segment});

/// A row of the graph: the commit, its lane, and the edges drawn in its top half (into the dot,
/// or passing by) and bottom half (out of the dot to its parents, or passing by).
class GraphRow {
  GraphRow(this.commit, this.lane, this.segment, this.top, this.bottom, this.width);

  final GraphCommit commit;
  final int lane, segment;
  final List<LaneEdge> top, bottom;

  /// How many lanes this row draws (the widest of its two halves).
  final int width;

  /// The labels at the commit, as [GraphLabel]s: local branches first, then remotes, then tags.
  late final List<GraphLabel> labels = _labels(commit.refs);
}

enum LabelKind { branch, remote, tag }

class GraphLabel {
  const GraphLabel(this.name, this.kind);
  final String name;
  final LabelKind kind;
}

List<GraphLabel> _labels(List<String> refs) {
  final out = <GraphLabel>[];
  for (final raw in refs) {
    final r = raw.startsWith('HEAD -> ') ? raw.substring(8) : raw;
    if (r == 'HEAD' || r.endsWith('/HEAD')) continue;
    if (r.startsWith('tag: ')) {
      out.add(GraphLabel(r.substring(5), LabelKind.tag));
    } else if (r.startsWith('origin/')) {
      out.add(GraphLabel(r, LabelKind.remote));
    } else {
      out.add(GraphLabel(r, LabelKind.branch));
    }
  }
  out.sort((a, b) => a.kind.index.compareTo(b.kind.index));
  return out;
}

final _mergeNames = [
  RegExp(r"^Merge branch '([^']+)'"),
  RegExp(r'^Merge pull request #\d+ from [^/\s]+/(\S+)'),
  RegExp(r"^Merge remote-tracking branch '(?:origin/)?([^']+)'"),
  RegExp(r'^Merge (\S+) into '),
];

/// The branch a merge commit's subject names as merged in; null when it names none.
String? mergedBranchName(String subject) {
  for (final re in _mergeNames) {
    final m = re.firstMatch(subject);
    if (m != null) return m.group(1);
  }
  return null;
}

/// The History graph, computed once from one load: which segment each commit is on, the lanes, and
/// the stack parent of each local branch. Immutable; a new load makes a new one.
class HistoryGraph {
  HistoryGraph._(this.rows, this.segments, this.defaultBranch, this.bySha);

  /// [commits] newest first in topological order (as `git log --topo-order` gives them);
  /// [branches] the local branches with their tips.
  factory HistoryGraph.build(List<GraphCommit> commits, List<Branch> branches, {String? current}) {
    final index = {for (final (i, c) in commits.indexed) c.sha: i};
    final names = branches.map((b) => b.name).toSet();
    final defaultBranch = names.contains('main')
        ? 'main'
        : names.contains('master')
        ? 'master'
        : (current ?? (branches.isEmpty ? null : branches.first.name));

    // What each branch tip reaches, among the loaded commits (for the claim order and stacks).
    final reach = <String, Set<String>>{};
    Set<String> reachOf(String sha) {
      final seen = <String>{};
      final todo = [sha];
      while (todo.isNotEmpty) {
        final s = todo.removeLast();
        if (!index.containsKey(s) || !seen.add(s)) continue;
        todo.addAll(commits[index[s]!].parents);
      }
      return seen;
    }

    final tips = {for (final b in branches) if (index.containsKey(b.sha)) b.name: b.sha};
    for (final MapEntry(:key, :value) in tips.entries) {
      reach[key] = reachOf(value);
    }

    final segments = <Segment>[];
    final owner = List<int>.filled(commits.length, -1);
    void claim(int seg, String sha) {
      var s = sha;
      while (true) {
        final i = index[s];
        if (i == null || owner[i] >= 0) return;
        owner[i] = seg;
        segments[seg].commits++;
        final p = commits[i].parents;
        if (p.isEmpty) return;
        s = p.first;
      }
    }

    // The default branch first, then the others, an ancestor's branch before its descendants', so a
    // stacked branch keeps only its own commits.
    final order = tips.keys.toList()
      ..sort((a, b) {
        if (a == defaultBranch) return -1;
        if (b == defaultBranch) return 1;
        final byReach = reach[a]!.length.compareTo(reach[b]!.length);
        return byReach != 0 ? byReach : a.compareTo(b);
      });
    final segOf = <String, int>{};
    for (final name in order) {
      final seg = segments.length;
      segments.add(Segment(seg, name, live: true));
      segOf[name] = seg;
      claim(seg, tips[name]!);
    }
    // Remote-tracking tips ahead of the local branches (origin/main with commits not pulled yet).
    for (final (i, c) in commits.indexed) {
      if (owner[i] >= 0) continue;
      for (final l in _labels(c.refs)) {
        if (l.kind != LabelKind.remote || owner[i] >= 0) continue;
        final seg = segments.length;
        segments.add(Segment(seg, l.name, remote: true));
        claim(seg, c.sha);
      }
    }

    // Merges, newest first: a merged line nobody claimed takes the name the merge gives it; a
    // live branch's line remembers the (oldest) merge that brought it in.
    for (final (i, c) in commits.indexed) {
      if (owner[i] < 0) {
        final seg = segments.length;
        segments.add(Segment(seg, 'unnamed'));
        claim(seg, c.sha);
      }
      final into = segments[owner[i]];
      for (final p in c.parents.skip(1)) {
        final pi = index[p];
        if (pi == null) continue;
        if (owner[pi] < 0) {
          final seg = segments.length;
          segments.add(Segment(seg, mergedBranchName(c.subject) ?? 'unnamed'));
          claim(seg, p);
        }
        final merged = segments[owner[pi]];
        if (merged.index != into.index) {
          merged.mergedBy = c.sha;
          merged.mergedInto = into.name;
        }
      }
    }

    // Stacks: each local branch sits on the nearest other local branch its tip reaches.
    for (final name in order) {
      if (name == defaultBranch) continue;
      String? best;
      for (final other in order) {
        if (other == name || tips[other] == tips[name] || !reach[name]!.contains(tips[other])) continue;
        if (best == null || reach[other]!.length > reach[best]!.length) best = other;
      }
      segments[segOf[name]!].stackedOn = best;
    }

    final rows = _lanes(commits, owner, index);
    return HistoryGraph._(rows, segments, defaultBranch, index);
  }

  static List<GraphRow> _lanes(List<GraphCommit> commits, List<int> owner, Map<String, int> index) {
    int segOf(String sha) => index[sha] == null ? -1 : owner[index[sha]!];
    final lanes = <String?>[];
    final rows = <GraphRow>[];
    for (final (i, c) in commits.indexed) {
      var lane = lanes.indexOf(c.sha);
      if (lane < 0) {
        lane = lanes.indexOf(null);
        if (lane < 0) {
          lane = lanes.length;
          lanes.add(null);
        }
      }
      final top = <LaneEdge>[
        for (final (j, s) in lanes.indexed)
          if (s != null) (from: j, to: s == c.sha ? lane : j, segment: segOf(s)),
      ];
      final passing = {for (final (j, s) in lanes.indexed) if (s != null && s != c.sha) j};
      for (var j = 0; j < lanes.length; j++) {
        if (lanes[j] == c.sha) lanes[j] = null;
      }
      final out = <int>{};
      for (final (k, p) in c.parents.indexed) {
        var at = lanes.indexOf(p);
        if (at < 0) {
          at = k == 0 && lanes[lane] == null ? lane : lanes.indexOf(null);
          if (at < 0) {
            at = lanes.length;
            lanes.add(null);
          }
          lanes[at] = p;
        }
        out.add(at);
      }
      while (lanes.isNotEmpty && lanes.last == null) {
        lanes.removeLast();
      }
      // A lane passing by goes straight on; a parent's lane gets a line from the dot (both, when a
      // parent is already on a lane passing by: the line joins it).
      final bottom = <LaneEdge>[
        for (final (j, s) in lanes.indexed)
          if (s != null) ...[
            if (passing.contains(j)) (from: j, to: j, segment: segOf(s)),
            // joining a lane passing by: the bend keeps this commit's colour
            if (out.contains(j)) (from: lane, to: j, segment: passing.contains(j) ? owner[i] : segOf(s)),
          ],
      ];
      final width = [lane + 1, for (final e in top) e.from + 1, for (final e in bottom) e.to + 1].reduce((a, b) => a > b ? a : b);
      rows.add(GraphRow(c, lane, owner[i], top, bottom, width));
    }
    return rows;
  }

  final List<GraphRow> rows;
  final List<Segment> segments;
  final String? defaultBranch;
  final Map<String, int> bySha;

  /// The widest row: the lane column's width for the whole list.
  late final int lanes = rows.fold(1, (w, r) => r.width > w ? r.width : w);

  Segment segmentOf(GraphRow r) => segments[r.segment];

  /// The live branch whose label sits on [r] and that is stacked on another, for the band header.
  Segment? stackHead(GraphRow r) {
    final s = segments[r.segment];
    if (!s.live || s.stackedOn == null || s.stackedOn == defaultBranch) return null;
    return r.labels.any((l) => l.kind == LabelKind.branch && l.name == s.name) ? s : null;
  }

  /// Whether [r] is on a branch stacked on another non-default branch (drawn with a band).
  bool inStack(GraphRow r) {
    final s = segments[r.segment];
    return s.live && s.stackedOn != null && s.stackedOn != defaultBranch;
  }
}

/// Which part of the History mode has the keys.
enum HistoryPane { list, files, diff }

/// The History mode: the graph of the local branches and the detail of the selected commit.
/// The selection, the file and the pane are notifiers of their own, so a move rebuilds the
/// highlight and the detail, not the list.
class HistoryState extends ChangeNotifier {
  HistoryState(this.session) {
    session.gitChanged.addListener(_onGit);
  }

  final Session session;
  HistoryGraph? graph;
  bool loading = false;
  String? error;

  /// The selected row of the graph list.
  final selection = ValueNotifier<int?>(null);

  /// The selected commit's detail: null while it loads.
  final detail = ValueNotifier<CommitInfo?>(null);
  final detailError = ValueNotifier<String?>(null);

  /// The selected file of the detail (its index in the files), whose diff is shown.
  final file = ValueNotifier<int?>(null);
  final pane = ValueNotifier(HistoryPane.list);

  final _cache = <String, CommitInfo>{};
  int _gen = 0;
  bool _loaded = false;
  bool _disposed = false;

  /// Load once, when the mode is first shown.
  void ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    refresh();
  }

  void _onGit() {
    if (_loaded) refresh();
  }

  Future<void> refresh() => UiTiming.instance.time('history.refresh', _refresh);

  Future<void> _refresh() async {
    final b = session.backend;
    if (b == null) return;
    final gen = ++_gen;
    loading = true;
    notifyListeners();
    try {
      final results = await Future.wait([b.branches(), b.graph()]);
      if (gen != _gen || _disposed) return;
      final br = results[0] as Branches;
      final commits = results[1] as List<GraphCommit>;
      final keep = selectedRow?.commit.sha;
      graph = HistoryGraph.build(commits, br.list, current: br.current);
      error = null;
      _cache.clear();
      final at = keep == null ? null : graph!.bySha[keep];
      selection.value = at ?? (graph!.rows.isEmpty ? null : 0);
      _loadDetail();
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
  }

  GraphRow? get selectedRow {
    final g = graph, s = selection.value;
    if (g == null || s == null || s < 0 || s >= g.rows.length) return null;
    return g.rows[s];
  }

  void select(int row) {
    final g = graph;
    if (g == null || g.rows.isEmpty) return;
    final at = row.clamp(0, g.rows.length - 1);
    if (at == selection.value) return;
    selection.value = at;
    _loadDetail();
  }

  /// Select the commit [sha] when it is loaded (a parent link); false when it is not in the graph.
  bool selectSha(String sha) {
    final at = graph?.bySha[sha];
    if (at == null) return false;
    select(at);
    pane.value = HistoryPane.list;
    return true;
  }

  void move(int delta) {
    switch (pane.value) {
      case HistoryPane.list:
        select((selection.value ?? -1) + delta);
      case HistoryPane.files:
        final n = detail.value?.files.length ?? 0;
        if (n > 0) file.value = ((file.value ?? -1) + delta).clamp(0, n - 1);
      case HistoryPane.diff:
        break;
    }
  }

  /// Right / Left: list → files → diff and back.
  void movePane(int dir) {
    final hasFiles = (detail.value?.files.length ?? 0) > 0;
    final next = (pane.value.index + dir).clamp(0, hasFiles ? 2 : 0);
    if (next == HistoryPane.files.index && file.value == null && hasFiles) file.value = 0;
    pane.value = HistoryPane.values[next];
  }

  void openFile(int i) {
    file.value = i;
    pane.value = HistoryPane.files;
  }

  Future<void> _loadDetail() async {
    final row = selectedRow;
    file.value = null;
    detailError.value = null;
    if (row == null) {
      detail.value = null;
      return;
    }
    final sha = row.commit.sha;
    final hit = _cache[sha];
    if (hit != null) {
      detail.value = hit;
      return;
    }
    detail.value = null;
    CommitInfo? info;
    final err = await session.run((b) async => info = await b.commitInfo(sha));
    if (_disposed || selectedRow?.commit.sha != sha) return;
    if (info != null) {
      _cache[sha] = info!;
      detail.value = info;
    } else {
      detailError.value = err;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    session.gitChanged.removeListener(_onGit);
    selection.dispose();
    detail.dispose();
    detailError.dispose();
    file.dispose();
    pane.dispose();
    super.dispose();
  }
}
