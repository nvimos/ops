import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/history_graph.dart';
import 'package:nvimos_poc/state/history_lanes.dart';

GraphCommit c(String sha, List<String> parents, int date, String subject, [List<String> refs = const []]) =>
    GraphCommit({'sha': sha, 'parents': parents, 'author': 'A', 'date': date, 'subject': subject, 'refs': refs});

Branch b(String name, String sha, int date, [String subject = '']) =>
    Branch({'name': name, 'sha': sha, 'date': date, 'subject': subject});

Branches branches(List<Branch> list, {String current = 'main'}) => Branches({
  'current': current,
  'branches': [for (final x in list) {'name': x.name, 'sha': x.sha, 'date': x.date.millisecondsSinceEpoch ~/ 1000, 'subject': x.subject}],
});

/// main m1 - m2 (a merge of the deleted `merged`), feature-b and feature-a off m2, feature-c on
/// feature-a, off-merged on the merged branch.
final _commits = [
  c('off', ['mg'], 950, 'off merged work', ['off-merged']),
  c('m2', ['m1', 'mg'], 900, "Merge branch 'merged'", ['main']),
  c('c1', ['a2'], 880, 'c one', ['feature-c']),
  c('a2', ['a1'], 870, 'a two', ['feature-a']),
  c('a1', ['m2'], 860, 'a one'),
  c('b1', ['m2'], 850, 'b one', ['feature-b']),
  c('mg', ['m1'], 800, 'merged work', ['merged']),
  c('m1', [], 100, 'root'),
];
final _list = [
  b('main', 'm2', 900),
  b('feature-a', 'a2', 870, 'a two'),
  b('feature-b', 'b1', 850, 'b one'),
  b('feature-c', 'c1', 880, 'c one'),
  b('merged', 'mg', 800),
  b('off-merged', 'off', 950, 'off merged work'),
];

LanesMap build() => buildLanes(branches(_list), HistoryGraph.build(_commits, _list, current: 'main'))!;

void main() {
  test('stacks are columns: the newest child continues the stack, the others fork to the right', () {
    final map = build();
    expect(map.base, 'main');
    // off-merged is newest, so it stands above the base (it hangs on it because its parent is merged);
    // feature-a and feature-b fork off the base, feature-c continues feature-a's stack
    expect(map.branches.map((x) => x.name), ['main', 'off-merged', 'feature-a', 'feature-c', 'feature-b']);
    expect(map.branches.map((x) => x.tier), [0, 1, 1, 2, 1]);
    expect(map.branches.map((x) => x.parentName), [null, 'main', 'main', 'feature-a', 'main']);
    expect(map.branches.map((x) => x.column), [0, 0, 1, 1, 2]);
    expect(map.branches.map((x) => x.name), isNot(contains('merged')));
    expect(map.tiers, 3);
    expect(map.columns, 3);
    expect(map.stacked, 4);
  });

  test('a column counts the commits of its own branch', () {
    final a = build().branches.firstWhere((x) => x.name == 'feature-a');
    expect(a.ahead, 2);
  });

  test('a branch whose tip was not loaded is counted, not placed', () {
    final list = [..._list, b('ghost', 'zz', 990)];
    final map = buildLanes(branches(list), HistoryGraph.build(_commits, list, current: 'main'))!;
    expect(map.branches.map((x) => x.name), isNot(contains('ghost')));
    expect(map.notLoaded, 1);
  });

  /// main m; stack p1 - p2 - p3 - z (p3's newest child continues it); x forks off p1 (low), y off p3
  /// (high), w off main.
  final stackCommits = [
    c('z1', ['c1'], 900, 'z', ['z']),
    c('y1', ['c1'], 800, 'y', ['y']),
    c('c1', ['b1'], 700, 'c', ['p3']),
    c('b1', ['a1'], 600, 'b', ['p2']),
    c('x1', ['a1'], 500, 'x', ['x']),
    c('w1', ['m'], 450, 'w', ['w']),
    c('a1', ['m'], 400, 'a', ['p1']),
    c('m', [], 100, 'root', ['main']),
  ];
  final stackList = [
    b('main', 'm', 100),
    b('p1', 'a1', 400),
    b('p2', 'b1', 600),
    b('p3', 'c1', 700),
    b('z', 'z1', 900),
    b('y', 'y1', 800),
    b('x', 'x1', 500),
    b('w', 'w1', 50),
  ];
  LanesMap stacks() =>
      buildLanes(branches(stackList), HistoryGraph.build(stackCommits, stackList, current: 'main'))!;

  test('forks take columns from the top of a stack downwards, so a lower fork passes beneath', () {
    final map = stacks();
    LaneBranch at(String n) => map.branches.firstWhere((x) => x.name == n);
    // the stack of p1 (the base's newest child) is column 0, straight up from the base
    expect([for (final n in ['main', 'p1', 'p2', 'p3', 'z']) at(n).column], [0, 0, 0, 0, 0]);
    expect([for (final n in ['p1', 'p2', 'p3', 'z']) at(n).tier], [1, 2, 3, 4]);
    // y forks off p3 (tier 3), x off p1 (tier 1): the higher fork is nearer; w, off the base, is last
    expect(at('y').column, 1);
    expect(at('x').column, 2);
    expect(at('w').column, 3);
    expect(at('y').tier, 4);
    expect(at('x').tier, 2);
  });

  test('no line crosses another', () {
    // A fork's line runs sideways at its parent's height from the parent's column to its own, then
    // rises. It must meet no pill at that height, and no column that rises through that height.
    for (final map in [build(), stacks()]) {
      final tops = <int, int>{}; // column -> highest tier
      final origin = <int, int>{}; // column -> the tier the column rises from (its parent's)
      for (final x in map.branches) {
        tops[x.column] = tops[x.column] == null || x.tier > tops[x.column]! ? x.tier : tops[x.column]!;
        final parent = map.branches.where((p) => p.name == x.parentName).firstOrNull;
        if (parent != null && parent.column != x.column) origin[x.column] = parent.tier;
      }
      for (final x in map.branches) {
        final parent = map.branches.where((p) => p.name == x.parentName).firstOrNull;
        if (parent == null || parent.column == x.column) continue;
        final t = parent.tier;
        for (var col = parent.column + 1; col < x.column; col++) {
          final pill = map.branches.where((o) => o.column == col && o.tier == t);
          expect(pill, isEmpty, reason: '${x.name}: a pill at tier $t in column $col');
          final rises = (origin[col] ?? 0) < t && t <= (tops[col] ?? -1);
          expect(rises, isFalse, reason: '${x.name}: column $col rises through tier $t');
        }
      }
    }
  });
}
