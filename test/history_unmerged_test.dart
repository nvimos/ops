import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/history_graph.dart';
import 'package:nvimos_poc/state/history_unmerged.dart';

GraphCommit c(String sha, List<String> parents, int date, String subject, [List<String> refs = const []]) =>
    GraphCommit({'sha': sha, 'parents': parents, 'author': 'A', 'date': date, 'subject': subject, 'refs': refs});

Branch b(String name, String sha, int date, [String subject = '']) =>
    Branch({'name': name, 'sha': sha, 'date': date, 'subject': subject});

/// main: m1 - m2 (a merge of the deleted `merged` branch), with feature-b and feature-a off m1,
/// feature-c stacked on feature-a, and off-merged stacked on the merged branch.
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

final _branches = [
  b('main', 'm2', 900, 'Merge branch merged'),
  b('feature-a', 'a2', 870, 'a two'),
  b('feature-b', 'b1', 850, 'b one'),
  b('feature-c', 'c1', 880, 'c one'),
  b('merged', 'mg', 800, 'merged work'),
  b('off-merged', 'off', 950, 'off merged work'),
];

Branches branches({String? current = 'main', List<Branch>? list}) =>
    Branches({'current': current, 'branches': [for (final x in list ?? _branches) {'name': x.name, 'sha': x.sha, 'date': x.date.millisecondsSinceEpoch ~/ 1000, 'subject': x.subject}]});

void main() {
  test('root main: branches off it, stacked ones at increasing depth; merged excluded', () {
    final map = buildUnmergedMap(branches(), HistoryGraph.build(_commits, _branches, current: 'main'))!;
    expect(map.root, 'main');
    // off-merged forks from the merged branch, which is in main's history: it is off main too
    expect(map.branches.map((x) => x.name), ['main', 'off-merged', 'feature-a', 'feature-c', 'feature-b']);
    expect(map.branches.map((x) => x.depth), [0, 1, 1, 2, 1]);
    expect(map.branches.map((x) => x.parentName), [null, 'main', 'main', 'feature-a', 'main']);
    expect(map.branches.map((x) => x.isRoot), [true, false, false, false, false]);
    expect(map.branches.map((x) => x.ahead), [2, 1, 2, 1, 1]);
    expect(map.branches.map((x) => x.name), isNot(contains('merged')));
    expect(map.stacked, 4);
    expect(map.elsewhere, 0);
  });

  test('root main moved past the fork points: the branches still sit under main', () {
    // main gains m3 after feature-a, feature-b and off-merged were made: its tip is in none of them
    final moved = [c('m3', ['m2'], 990, 'later on main', ['main']), ..._commits.map((x) => x.sha == 'm2' ? c('m2', ['m1', 'mg'], 900, "Merge branch 'merged'") : x)];
    final list = [b('main', 'm3', 990, 'later on main'), ..._branches.where((x) => x.name != 'main')];
    final map = buildUnmergedMap(branches(list: list), HistoryGraph.build(moved, list, current: 'main'))!;
    expect(map.branches.map((x) => x.name), ['main', 'off-merged', 'feature-a', 'feature-c', 'feature-b']);
    expect(map.branches.map((x) => x.parentName), [null, 'main', 'main', 'feature-a', 'main']);
    expect(map.elsewhere, 0);
  });

  test('root a checked-out branch: what git branch --no-merged lists, siblings too; main is merged', () {
    final map = buildUnmergedMap(branches(current: 'feature-a'), HistoryGraph.build(_commits, _branches, current: 'feature-a'))!;
    expect(map.root, 'feature-a');
    expect(map.branches.map((x) => x.name), ['feature-a', 'off-merged', 'feature-c', 'feature-b']);
    expect(map.branches.map((x) => x.parentName), [null, 'feature-a', 'feature-a', 'feature-a']);
    expect(map.branches.map((x) => x.name), isNot(contains('main')));
    expect(map.elsewhere, 0);
  });

  test('a detached HEAD falls back to the default branch', () {
    final map = buildUnmergedMap(branches(current: null), HistoryGraph.build(_commits, _branches, current: null))!;
    expect(map.root, 'main');
    expect(map.branches.map((x) => x.name), ['main', 'off-merged', 'feature-a', 'feature-c', 'feature-b']);
  });

  test('a branch missing from the graph is counted elsewhere, not forced under the root', () {
    final loaded = _commits.where((x) => x.sha != 'b1').toList();
    final map = buildUnmergedMap(branches(), HistoryGraph.build(loaded, _branches, current: 'main'))!;
    expect(map.branches.map((x) => x.name), isNot(contains('feature-b')));
    expect(map.elsewhere, 1); // feature-b, not loaded
  });

  test('no branches or no root: no map', () {
    final empty = Branches({'current': null, 'branches': const []});
    expect(buildUnmergedMap(empty, HistoryGraph.build(const [], const [], current: null)), isNull);
  });
}
