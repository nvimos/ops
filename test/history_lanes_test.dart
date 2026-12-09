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
  test('the base first, then each stack depth first, newest sibling first; merged branches are left out', () {
    final map = build();
    expect(map.base, 'main');
    // off-merged is newest, so first; it hangs on the base because its parent is merged
    expect(map.branches.map((x) => x.name), ['main', 'off-merged', 'feature-a', 'feature-c', 'feature-b']);
    expect(map.branches.map((x) => x.tier), [0, 1, 1, 2, 1]);
    expect(map.branches.map((x) => x.parentName), [null, 'main', 'main', 'feature-a', 'main']);
    expect(map.branches.map((x) => x.column), [0, 1, 2, 3, 4]);
    expect(map.branches.map((x) => x.name), isNot(contains('merged')));
    expect(map.tiers, 3);
    expect(map.stacked, 4);
  });

  test('a column keeps the newest subjects of its own commits', () {
    final a = build().branches.firstWhere((x) => x.name == 'feature-a');
    expect(a.ahead, 2);
    expect(a.subjects, ['a two', 'a one']);
  });

  test('a branch whose tip was not loaded is counted, not placed', () {
    final list = [..._list, b('ghost', 'zz', 990)];
    final map = buildLanes(branches(list), HistoryGraph.build(_commits, list, current: 'main'))!;
    expect(map.branches.map((x) => x.name), isNot(contains('ghost')));
    expect(map.notLoaded, 1);
  });

  test('no line crosses another: a bar spans only its parent and children, and nothing sits under it', () {
    // lines: parent bottom -> bar at gap `tier`, bar from min to max x of parent and children,
    // child verticals from the bar down to the child. Crossing: another block's vertical in the
    // bar's x range in the same gap, i.e. a branch of the same tier inside the span.
    final map = build();
    for (final p in map.branches) {
      final kids = map.branches.where((x) => x.parentName == p.name).toList();
      if (kids.isEmpty) continue;
      final lo = [p.column, ...kids.map((k) => k.column)].reduce((a, b) => a < b ? a : b);
      final hi = [p.column, ...kids.map((k) => k.column)].reduce((a, b) => a > b ? a : b);
      for (final other in map.branches) {
        if (other.column <= lo || other.column >= hi || other.tier != p.tier) continue;
        fail('${other.name} stands under the bar of ${p.name}');
      }
    }
  });
}
