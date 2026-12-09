import '../backend/models.dart';
import 'history_graph.dart';

/// One column of the Lanes view: a branch with its own commits, where it stands in the stacks.
class LaneBranch {
  const LaneBranch({
    required this.name,
    required this.parentName,
    required this.tier,
    required this.column,
    required this.ahead,
    required this.subjects,
    required this.date,
    required this.tip,
  });

  final String name;

  /// The branch it is stacked on (the base branch for one off the base); null for the base.
  final String? parentName;

  /// How many branches it is away from the base (the base is 0): the row of blocks it stands in.
  final int tier;

  /// Its own column, left to right in depth-first order, so a branch is always right of its parent
  /// and the whole subtree of a branch lies between the branch and the next sibling.
  final int column;

  /// Commits of its own (from its segment), and the subjects of the newest few.
  final int ahead;
  final List<String> subjects;

  final DateTime date;
  final String tip;

  bool get isBase => parentName == null;
}

/// The Lanes view: the base branch and every local branch not merged into it, one column each,
/// placed so that no line crosses another. [branches] are in column order, the base first;
/// [notLoaded] counts unmerged branches whose tip is not among the loaded commits (they have no
/// column).
class LanesMap {
  const LanesMap({required this.base, required this.branches, required this.notLoaded});

  final String base;
  final List<LaneBranch> branches;
  final int notLoaded;

  int get columns => branches.length;
  int get tiers => branches.fold(0, (m, b) => b.tier > m ? b.tier : m) + 1;
  int get stacked => branches.length - (branches.isEmpty ? 0 : 1);
}

/// How many subjects a column shows of its branch's own commits.
const lanesSubjectsShown = 2;

/// The lanes of [graph]: the base is the graph's default branch. A branch is unmerged when its tip is
/// not in what the base reaches. Its parent is the branch it is stacked on when that one is unmerged
/// too, else the base (a branch off a merged branch, or off the base itself).
///
/// No crossings, by construction: columns come in depth-first order (children newest tip first), a
/// child's tier is its parent's plus one, and a parent reaches its children by one line down from
/// its block to a bar across the gap below it, then one line down to each child. Everything that
/// stands under that bar is in the subtree of the parent and deeper than its children, so nothing
/// else touches the bar. Null when there is no base branch to show.
LanesMap? buildLanes(Branches branches, HistoryGraph graph) {
  final base = graph.defaultBranch;
  final local = {for (final b in branches.list) b.name: b};
  if (base == null || !local.containsKey(base)) return null;

  final segOf = <String, Segment>{for (final s in graph.segments) if (s.live) s.name: s};
  final baseReach = graph.reach[base];
  final unmerged = <String>{};
  var notLoaded = 0;
  for (final b in branches.list) {
    if (b.name == base) continue;
    if (!segOf.containsKey(b.name)) {
      notLoaded++;
    } else if (baseReach == null || !baseReach.contains(b.sha)) {
      unmerged.add(b.name);
    }
  }

  final children = <String, List<String>>{};
  for (final name in unmerged) {
    final on = segOf[name]?.stackedOn;
    children.putIfAbsent(on != null && unmerged.contains(on) ? on : base, () => []).add(name);
  }
  for (final list in children.values) {
    list.sort((a, b) => local[b]!.date.compareTo(local[a]!.date));
  }

  final subjectsOf = <int, List<String>>{};
  for (final row in graph.rows) {
    final list = subjectsOf.putIfAbsent(row.segment, () => []);
    if (list.length < lanesSubjectsShown) list.add(row.commit.subject);
  }

  final out = <LaneBranch>[];
  void walk(String name, String? parent, int tier) {
    final b = local[name]!;
    final seg = segOf[name];
    out.add(
      LaneBranch(
        name: name,
        parentName: parent,
        tier: tier,
        column: out.length,
        ahead: seg?.commits ?? 0,
        subjects: seg == null ? const [] : (subjectsOf[seg.index] ?? const []),
        date: b.date,
        tip: b.sha,
      ),
    );
    for (final child in children[name] ?? const <String>[]) {
      walk(child, name, tier + 1);
    }
  }

  walk(base, null, 0);
  return LanesMap(base: base, branches: out, notLoaded: notLoaded);
}
