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
    required this.date,
    required this.tip,
  });

  final String name;

  /// The branch it is stacked on (the base branch for one off the base); null for the base.
  final String? parentName;

  /// How many branches it is away from the base (the base is 0): the row of blocks it stands in.
  final int tier;

  /// Its stack's column, left to right; the stack of the base's newest child shares the base's.
  final int column;

  /// Commits of its own (from its segment).
  final int ahead;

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

  int get columns => branches.fold(0, (m, b) => b.column > m ? b.column : m) + 1;
  int get tiers => branches.fold(0, (m, b) => b.tier > m ? b.tier : m) + 1;
  int get stacked => branches.length - (branches.isEmpty ? 0 : 1);
}

/// The changes of a worktree that count as work: the `git status --porcelain` [lines] without what a
/// `pub get` leaves there (`pubspec.lock`, `windows/flutter/generated_plugin*`, `.flutter_tool_state`),
/// as the project's worktree rules do. Each is `XY path`; the paths are returned.
List<String> worktreeWork(List<String> lines) {
  const noise = ['pubspec.lock', 'windows/flutter/generated_plugin', '.flutter_tool_state'];
  return [
    for (final l in lines)
      if (l.length > 3 && !noise.any((n) => l.substring(3).trim().startsWith(n))) l.substring(3).trim(),
  ];
}

/// The lanes of [graph]: the base is the graph's default branch. A branch is unmerged when its tip is
/// not in what the base reaches. Its parent is the branch it is stacked on when that one is unmerged
/// too, else the base (a branch off a merged branch, or off the base itself).
///
/// Each column is a stack: a chain of branches, one tier higher each (newer above older, as in the
/// graph), through the newest child of each. A child that is not the newest forks to the right: a
/// line leaves its parent sideways at the parent's height and rises in a column of its own. The
/// forks of a stack are given columns from its top branch downwards, so a lower fork's line passes
/// beneath the columns of the higher ones, and nothing crosses. Null when there is no base branch.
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

  final out = <LaneBranch>[];
  void add(String name, String? parent, int tier, int column) {
    final b = local[name]!;
    out.add(
      LaneBranch(
        name: name,
        parentName: parent,
        tier: tier,
        column: column,
        ahead: segOf[name]?.commits ?? 0,
        date: b.date,
        tip: b.sha,
      ),
    );
  }

  // A stack is a column: from [start] the chain goes straight up through the newest child of each
  // branch. The other children fork off to the right, one new column each, taken from the top pill
  // of the stack downwards, so that a lower fork's way sideways passes under the higher ones.
  // Returns the next free column.
  int place(String start, String? parent, int tier, int column) {
    final chain = <(String, String?, int)>[];
    for (String? at = start, on = parent; at != null; on = at, at = children[at]?.firstOrNull) {
      chain.add((at, on, tier + chain.length));
    }
    for (final (name, on, t) in chain) {
      add(name, on, t, column);
    }
    var next = column + 1;
    for (final (name, _, t) in chain.reversed) {
      for (final fork in (children[name] ?? const <String>[]).skip(1)) {
        next = place(fork, name, t + 1, next);
      }
    }
    return next;
  }

  add(base, null, 0, 0);
  // The base is the trunk: its newest child's stack goes straight up above it, the others leave it
  // to the right at its height.
  var next = 1;
  final kids = children[base] ?? const <String>[];
  if (kids.isNotEmpty) next = place(kids.first, base, 1, 0);
  for (final fork in kids.skip(1)) {
    next = place(fork, base, 1, next);
  }
  out.sort((a, b) => a.column != b.column ? a.column.compareTo(b.column) : a.tier.compareTo(b.tier));
  return LanesMap(base: base, branches: out, notLoaded: notLoaded);
}
