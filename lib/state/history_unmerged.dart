import '../backend/models.dart';
import 'history_graph.dart';

/// A local branch that is not merged into the root branch, with what a node shows in its tooltip.
class UnmergedBranch {
  const UnmergedBranch({
    required this.name,
    required this.subject,
    required this.date,
    required this.tip,
    required this.parentName,
    required this.depth,
    required this.ahead,
    this.isRoot = false,
  });

  final String name;
  final String subject;
  final DateTime date;
  final String tip;

  /// The branch it is stacked on, by name; null for the root.
  final String? parentName;

  /// How many branches it is away from the root (the root is 0).
  final int depth;

  /// Commits it has that its parent lacks (`<parent>..<name>`, over the loaded commits); the root's
  /// own count from its graph segment.
  final int ahead;

  final bool isRoot;
}

/// The checked-out branch and the local branches stacked under it that are not merged into it.
/// [branches] is in depth-first order, root first; [elsewhere] counts the unmerged branches whose
/// tip was not loaded, so they have no place in the map.
class UnmergedMap {
  const UnmergedMap({required this.root, required this.branches, required this.elsewhere});

  final String root;
  final List<UnmergedBranch> branches;
  final int elsewhere;

  /// The branches stacked under the root (everything but the root).
  int get stacked => branches.length - (branches.isEmpty ? 0 : 1);
}

/// The map of [graph] for the checked-out local branch of [branches], else its default branch.
///
/// A branch is unmerged when its tip is not in what the root reaches, as `git branch --no-merged`
/// with the root says. Each one sits under the nearest other unmerged branch whose tip is in its history,
/// else under the root; children are ordered newest tip first. Branches whose tip was not loaded
/// are counted in [UnmergedMap.elsewhere]. Null when there are no branches or no root to show.
UnmergedMap? buildUnmergedMap(Branches branches, HistoryGraph graph) {
  final local = {for (final b in branches.list) b.name: b};
  final root = _rootOf(branches);
  if (root == null || !local.containsKey(root)) return null;

  final segOf = <String, Segment>{for (final s in graph.segments) if (s.live) s.name: s};
  final rootReach = graph.reach[root];
  final unmerged = <String>{};
  for (final b in branches.list) {
    if (b.name == root) continue;
    // A branch whose tip was not loaded (no segment) has no line in the graph: not a child here.
    if (!segOf.containsKey(b.name)) {
      unmerged.add(b.name);
      continue;
    }
    if (rootReach == null || !rootReach.contains(b.sha)) unmerged.add(b.name);
  }

  // The tree is git's answer, not the graph's stacking hint (`Segment.stackedOn`, which skips the
  // root once it has moved past a fork point): every loaded unmerged branch is placed, under the
  // nearest other unmerged branch in its history, else under the root.
  final placed = unmerged.where(segOf.containsKey).toSet();
  final parentOf = <String, String>{};
  for (final name in placed) {
    final reach = graph.reach[name];
    String? best;
    for (final other in placed) {
      if (other == name || local[other]!.sha == local[name]!.sha) continue;
      if (reach == null || !reach.contains(local[other]!.sha)) continue;
      if (best == null || graph.reach[other]!.length > graph.reach[best]!.length) best = other;
    }
    parentOf[name] = best ?? root;
  }
  final included = {root, ...placed};
  final children = <String, List<String>>{};
  for (final MapEntry(key: name, value: parent) in parentOf.entries) {
    children.putIfAbsent(parent, () => []).add(name);
  }

  for (final list in children.values) {
    list.sort((a, b) => local[b]!.date.compareTo(local[a]!.date));
  }

  final out = <UnmergedBranch>[];
  void walk(String name, String? parent, int depth) {
    final b = local[name]!;
    out.add(
      UnmergedBranch(
        name: name,
        subject: b.subject,
        date: b.date,
        tip: b.sha,
        parentName: parent,
        depth: depth,
        ahead: parent == null ? segOf[name]?.commits ?? 0 : _ahead(graph, name, parent),
        isRoot: parent == null,
      ),
    );
    for (final child in children[name] ?? const <String>[]) {
      walk(child, name, depth + 1);
    }
  }

  walk(root, null, 0);
  return UnmergedMap(root: root, branches: out, elsewhere: unmerged.length - (included.length - 1));
}

/// `git rev-list --count <parent>..<name>` over the loaded commits.
int _ahead(HistoryGraph graph, String name, String parent) {
  final mine = graph.reach[name];
  if (mine == null) return 0;
  final theirs = graph.reach[parent] ?? const <String>{};
  return mine.where((sha) => !theirs.contains(sha)).length;
}

/// The checked-out local branch when there is one, else the default branch (main, master, first).
String? _rootOf(Branches br) {
  final names = br.list.map((b) => b.name).toSet();
  if (br.current != null && names.contains(br.current)) return br.current;
  if (names.contains('main')) return 'main';
  if (names.contains('master')) return 'master';
  return br.current ?? (br.list.isEmpty ? null : br.list.first.name);
}
