import 'dart:collection';

import '../backend/models.dart';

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

  /// Its oldest commit (the last one its first-parent walk claimed): its first parent is where the
  /// line leaves the one below it.
  String? oldest;
}

/// A stack: a local branch off the default branch and the branches stacked on it, depth first
/// ("PR-a → PR-b → PR-c"); [base] the commit it starts from, when it is loaded.
class BranchStack {
  BranchStack(this.branches, this.base);

  final List<Segment> branches;
  final String? base;

  String get root => branches.first.name;
  int get commits => branches.fold(0, (n, s) => n + s.commits);
  String get title => 'stack: ${branches.map((s) => s.name).join(' → ')}, $commits commit${commits == 1 ? '' : 's'}';
}

/// One lane edge of a row, from the top or to the bottom: the lane it starts in and the one it
/// ends in, with the segment whose colour it takes.
typedef LaneEdge = ({int from, int to, int segment});

/// A row of the graph: the commit, its lane, and the edges drawn in its top half (into the dot,
/// or passing by) and bottom half (out of the dot to its parents, or passing by).
class GraphRow {
  GraphRow(this.commit, this.lane, this.segment, this.top, this.bottom, this.width, [this.remotes = defaultRemotes]);

  final GraphCommit commit;
  final int lane, segment;
  final List<LaneEdge> top, bottom;

  /// How many lanes this row draws (the widest of its two halves).
  final int width;

  /// The remote names the labels are told apart by.
  final Set<String> remotes;

  /// The labels at the commit, as [GraphLabel]s: local branches first, then remotes, then tags.
  late final List<GraphLabel> labels = graphLabels(commit.refs, remotes: remotes);

  /// The branch a merge brought in, when that is all its subject says ([plainMergeName]).
  late final String? plainMerge = commit.isMerge ? plainMergeName(commit.subject) : null;
}

enum LabelKind { branch, remote, tag }

class GraphLabel {
  const GraphLabel(this.name, this.kind);
  final String name;
  final LabelKind kind;
}

/// The remote names assumed when the backend names none (an older relay, a failed call).
const defaultRemotes = {'origin'};

/// The labels of [refs]; a ref under one of the [remotes] (`upstream/main`) is a remote label.
List<GraphLabel> graphLabels(List<String> refs, {Set<String> remotes = defaultRemotes}) {
  final out = <GraphLabel>[];
  for (final raw in refs) {
    final r = raw.startsWith('HEAD -> ') ? raw.substring(8) : raw;
    if (r == 'HEAD' || r.endsWith('/HEAD')) continue;
    if (r.startsWith('tag: ')) {
      out.add(GraphLabel(r.substring(5), LabelKind.tag));
    } else if (remotes.any((n) => r.startsWith('$n/'))) {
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

final _plainMerge = RegExp(r"^Merge branch '([^']+)'$");

/// The branch of a subject that is exactly "Merge branch 'x'"; null for any other one, also
/// "Merge branch 'x' into y".
String? plainMergeName(String subject) => _plainMerge.firstMatch(subject)?.group(1);

/// Two loads (the range, and a branch's older commits) as one list in topological order: a commit
/// after all its children, the newest committer date first among the ready ones.
List<GraphCommit> topoMerge(List<GraphCommit> a, List<GraphCommit> b) {
  final all = <String, GraphCommit>{for (final c in [...a, ...b]) c.sha: c};
  if (all.length == a.length) return a;
  final order = {for (final (i, c) in all.values.indexed) c.sha: i};
  final children = <String, int>{for (final s in all.keys) s: 0};
  for (final c in all.values) {
    for (final p in c.parents) {
      if (children.containsKey(p)) children[p] = children[p]! + 1;
    }
  }
  int cmp(GraphCommit x, GraphCommit y) {
    final d = y.committed.compareTo(x.committed);
    return d != 0 ? d : order[x.sha]!.compareTo(order[y.sha]!);
  }

  final ready = SplayTreeSet<GraphCommit>(cmp)..addAll(all.values.where((c) => children[c.sha] == 0));
  final out = <GraphCommit>[];
  while (ready.isNotEmpty) {
    final c = ready.first;
    ready.remove(c);
    out.add(c);
    for (final p in c.parents) {
      final n = children[p];
      if (n == null) continue;
      children[p] = n - 1;
      if (n == 1) ready.add(all[p]!);
    }
  }
  return out;
}

/// The History graph, computed once from one load: which segment each commit is on, the lanes, the
/// stack parent of each local branch and the stacks. Immutable; a new load makes a new one, and
/// [only] a laid-out subset of it (a filter) that keeps the segments.
class HistoryGraph {
  HistoryGraph._(this.rows, this.segments, this.defaultBranch, this.owners, this.loaded, this.stacks, this.complete, this.remotes, this.reach)
    : bySha = {for (final (i, r) in rows.indexed) r.commit.sha: i};

  /// [commits] newest first in topological order (as `git log --topo-order` gives them);
  /// [branches] the local branches with their tips. [complete]: nothing older is left to load, so a
  /// parent that is not here leaves no line running off the bottom.
  factory HistoryGraph.build(
    List<GraphCommit> commits,
    List<Branch> branches, {
    String? current,
    bool complete = true,
    Set<String> remotes = defaultRemotes,
  }) {
    final index = {for (final (i, c) in commits.indexed) c.sha: i};
    final names = branches.map((b) => b.name).toSet();
    final defaultBranch = names.contains('main')
        ? 'main'
        : names.contains('master')
        ? 'master'
        : (current ?? (branches.isEmpty ? null : branches.first.name));

    // What each branch tip reaches, among the loaded commits (for the claim order and stacks).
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
    final reach = {for (final MapEntry(:key, :value) in tips.entries) key: reachOf(value)};

    final segments = <Segment>[];
    final owner = List<int>.filled(commits.length, -1);
    void claim(int seg, String sha) {
      var s = sha;
      while (true) {
        final i = index[s];
        if (i == null || owner[i] >= 0) return;
        owner[i] = seg;
        segments[seg]
          ..commits += 1
          ..oldest = s;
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
      for (final l in graphLabels(c.refs, remotes: remotes)) {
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

    final owners = {for (final (i, c) in commits.indexed) c.sha: owner[i]};
    final loaded = {for (final c in commits) c.sha: c};
    final stacks = _stacks(segments, defaultBranch, loaded);
    final rows = _lanes(commits, owners, loaded, complete: complete, remotes: remotes);
    return HistoryGraph._(rows, segments, defaultBranch, owners, loaded, stacks, complete, remotes, reach);
  }

  /// The stacks: each live branch off the default branch (or off nothing loaded) with the branches
  /// stacked on it, depth first.
  static List<BranchStack> _stacks(List<Segment> segments, String? defaultBranch, Map<String, GraphCommit> loaded) {
    final live = segments.where((s) => s.live && s.name != defaultBranch).toList();
    final names = live.map((s) => s.name).toSet();
    final children = <String, List<Segment>>{};
    for (final s in live) {
      final on = s.stackedOn;
      if (on != null && names.contains(on)) children.putIfAbsent(on, () => []).add(s);
    }
    final out = <BranchStack>[];
    for (final root in live.where((s) => s.stackedOn == null || !names.contains(s.stackedOn))) {
      final chain = <Segment>[];
      void walk(Segment s) {
        chain.add(s);
        for (final c in children[s.name] ?? const <Segment>[]) {
          walk(c);
        }
      }

      walk(root);
      final oldest = root.oldest == null ? null : loaded[root.oldest];
      out.add(BranchStack(chain, oldest == null || oldest.parents.isEmpty ? null : oldest.parents.first));
    }
    return out;
  }

  /// Lay out [commits] (topological order). A parent that is not among them but was loaded is
  /// replaced by its nearest ancestors that are (as git rewrites parents for a path); one that was
  /// never loaded keeps its line running off the bottom, unless the load is [complete].
  static List<GraphRow> _lanes(
    List<GraphCommit> commits,
    Map<String, int> owners,
    Map<String, GraphCommit> loaded, {
    required bool complete,
    Set<String> remotes = defaultRemotes,
  }) {
    final shown = {for (final c in commits) c.sha};
    final memo = <String, List<String>>{};
    List<String> visible(String sha) {
      if (shown.contains(sha)) return [sha];
      final hit = memo[sha];
      if (hit != null) return hit;
      final c = loaded[sha];
      memo[sha] = const []; // a cycle guard; history has none
      final out = c == null ? (complete ? const <String>[] : [sha]) : {for (final p in c.parents) ...visible(p)}.toList();
      return memo[sha] = out;
    }

    int segOf(String sha) => owners[sha] ?? -1;
    final lanes = <String?>[];
    final rows = <GraphRow>[];
    for (final c in commits) {
      final parents = {for (final p in c.parents) ...visible(p)}.toList();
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
      for (final (k, p) in parents.indexed) {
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
      // parent is already on a lane passing by: the line joins it, in this commit's colour).
      final bottom = <LaneEdge>[
        for (final (j, s) in lanes.indexed)
          if (s != null) ...[
            if (passing.contains(j)) (from: j, to: j, segment: segOf(s)),
            if (out.contains(j)) (from: lane, to: j, segment: passing.contains(j) ? segOf(c.sha) : segOf(s)),
          ],
      ];
      final width = [lane + 1, for (final e in top) e.from + 1, for (final e in bottom) e.to + 1].reduce((a, b) => a > b ? a : b);
      rows.add(GraphRow(c, lane, segOf(c.sha), top, bottom, width, remotes));
    }
    return rows;
  }

  final List<GraphRow> rows;
  final List<Segment> segments;
  final String? defaultBranch;

  /// The segment of every loaded commit, by hash, and the loaded commits themselves.
  final Map<String, int> owners;
  final Map<String, GraphCommit> loaded;
  final List<BranchStack> stacks;
  final bool complete;

  /// The remote names the rows' labels are told apart by.
  final Set<String> remotes;

  /// What each local branch tip reaches among the loaded commits, by branch name; a branch whose
  /// tip was not loaded is missing. Used to tell whether a branch is merged into another.
  final Map<String, Set<String>> reach;

  /// The row of each shown commit.
  final Map<String, int> bySha;

  /// The widest row: the lane column's width for the whole list.
  late final int lanes = rows.fold(1, (w, r) => r.width > w ? r.width : w);

  /// Only [keep] (in topological order), laid out anew with the same segments; a commit no load had
  /// (a path filter's) is on a segment of its own, "unnamed".
  HistoryGraph only(List<GraphCommit> keep) {
    final segs = segments;
    final owners = Map.of(this.owners);
    final loaded = Map.of(this.loaded);
    if (keep.any((c) => !owners.containsKey(c.sha))) {
      final other = Segment(segs.length, 'unnamed');
      final copy = [...segs, other];
      for (final c in keep) {
        owners.putIfAbsent(c.sha, () => other.index);
        loaded.putIfAbsent(c.sha, () => c);
      }
      return HistoryGraph._(_lanes(keep, owners, loaded, complete: complete, remotes: remotes), copy, defaultBranch, owners, loaded, stacks, complete, remotes, reach);
    }
    return HistoryGraph._(_lanes(keep, owners, loaded, complete: complete, remotes: remotes), segs, defaultBranch, owners, loaded, stacks, complete, remotes, reach);
  }

  Segment segmentOf(GraphRow r) => r.segment < 0 ? Segment(-1, 'unnamed') : segments[r.segment];

  /// The stack [r]'s commit is in, if any.
  BranchStack? stackOf(GraphRow r) {
    if (r.segment < 0) return null;
    for (final s in stacks) {
      if (s.branches.any((b) => b.index == r.segment)) return s;
    }
    return null;
  }

  /// The live branch whose label sits on [r] and that is stacked on another, for the band header.
  Segment? stackHead(GraphRow r) {
    if (r.segment < 0) return null;
    final s = segments[r.segment];
    if (!s.live || s.stackedOn == null || s.stackedOn == defaultBranch) return null;
    return r.labels.any((l) => l.kind == LabelKind.branch && l.name == s.name) ? s : null;
  }

  /// Whether [r] is on a branch stacked on another non-default branch (drawn with a band).
  bool inStack(GraphRow r) {
    if (r.segment < 0) return false;
    final s = segments[r.segment];
    return s.live && s.stackedOn != null && s.stackedOn != defaultBranch;
  }
}

/// An item of the grouped view: a stack's heading, a branch's heading under it, or a commit.
sealed class GroupItem {
  const GroupItem();
}

class StackHeading extends GroupItem {
  const StackHeading(this.key, this.title, {required this.folded});

  /// The fold key: the stack's root branch, or '' for the commits in no stack.
  final String key;
  final String title;
  final bool folded;
}

class BranchHeading extends GroupItem {
  const BranchHeading(this.segment, this.count);
  final Segment segment;
  final int count;
}

class CommitItem extends GroupItem {
  const CommitItem(this.row);

  /// The row in the shown graph.
  final int row;
}

/// The grouped view of [g]: one heading per stack (newest first), its commits under it by branch,
/// then the commits in no stack under a heading of their own; the stacks whose root is in [folded]
/// are folded, the rest group is folded unless '' is in it.
List<GroupItem> groupByStack(HistoryGraph g, Set<String> folded) {
  final bySeg = <int, List<int>>{};
  for (final (i, r) in g.rows.indexed) {
    bySeg.putIfAbsent(r.segment, () => []).add(i);
  }
  final stacks = [
    for (final s in g.stacks)
      if (s.branches.any((b) => bySeg.containsKey(b.index))) s,
  ];
  int newest(BranchStack s) => s.branches.map((b) => bySeg[b.index]?.first ?? 1 << 30).reduce((a, b) => a < b ? a : b);
  stacks.sort((a, b) => newest(a).compareTo(newest(b)));
  final out = <GroupItem>[];
  final inStack = <int>{};
  for (final s in stacks) {
    final isFolded = folded.contains(s.root);
    out.add(StackHeading(s.root, s.title, folded: isFolded));
    for (final b in s.branches) {
      inStack.add(b.index);
      final rows = bySeg[b.index] ?? const <int>[];
      if (isFolded || rows.isEmpty) continue;
      out.add(BranchHeading(b, rows.length));
      out.addAll(rows.map(CommitItem.new));
    }
  }
  final rest = [for (final (i, r) in g.rows.indexed) if (!inStack.contains(r.segment)) i];
  if (rest.isNotEmpty) {
    // folded unless opened: its key '' in [folded] means open
    final isFolded = !folded.contains('');
    out.add(StackHeading('', '${g.defaultBranch ?? 'other'} and merged work, ${rest.length} commits', folded: isFolded));
    if (!isFolded) out.addAll(rest.map(CommitItem.new));
  }
  return out;
}
