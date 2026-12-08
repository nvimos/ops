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

  /// Commits of its own, from its segment (0 when the branch has no loaded commits).
  final int ahead;

  final bool isRoot;
}

/// The checked-out branch and the local branches stacked under it that are not merged into it.
/// [branches] is in depth-first order, root first; [elsewhere] counts the unmerged branches that
/// are not below this root (siblings, branches off a merged branch, or branches not loaded).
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
/// A branch is unmerged when its tip is not in what the root reaches. It joins the tree only when
/// its `stackedOn` chain leads to the root through other branches in the tree; children are ordered
/// newest tip first. Branches that cannot be placed under this root are counted in [UnmergedMap.elsewhere],
/// including branches whose tip was not loaded. Null when there are no branches or no root to show.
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

  // Follow stackedOn from the root, so only branches whose whole chain reaches the root join.
  final included = <String>{root};
  final children = <String, List<String>>{};
  var grew = true;
  while (grew) {
    grew = false;
    for (final name in unmerged) {
      if (included.contains(name)) continue;
      final on = segOf[name]?.stackedOn;
      if (on != null && included.contains(on)) {
        included.add(name);
        children.putIfAbsent(on, () => []).add(name);
        grew = true;
      }
    }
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
        ahead: segOf[name]?.commits ?? 0,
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

/// The checked-out local branch when there is one, else the default branch (main, master, first).
String? _rootOf(Branches br) {
  final names = br.list.map((b) => b.name).toSet();
  if (br.current != null && names.contains(br.current)) return br.current;
  if (names.contains('main')) return 'main';
  if (names.contains('master')) return 'master';
  return br.current ?? (br.list.isEmpty ? null : br.list.first.name);
}
