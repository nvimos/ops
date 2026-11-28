import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/history.dart';

GraphCommit c(String sha, List<String> parents, String subject, [List<String> refs = const []]) =>
    GraphCommit({'sha': sha, 'parents': parents, 'author': 'A', 'date': 0, 'subject': subject, 'refs': refs});

Branch b(String name, String sha) => Branch({'name': name, 'sha': sha});

void main() {
  // main: r - m1 - M (merge of the deleted x1-x2) - m2
  // stack: m2 <- a1 (PR-a) <- b1 - b2 (PR-b, stacked on PR-a)
  final commits = [
    c('b2', ['b1'], 'b two', ['PR-b']),
    c('b1', ['a1'], 'b one'),
    c('a1', ['m2'], 'a one', ['PR-a']),
    c('m2', ['M'], 'main two', ['main', 'tag: v1']),
    c('M', ['m1', 'x2'], "Merge branch 'PR-x'"),
    c('x2', ['x1'], 'x two'),
    c('x1', ['m1'], 'x one'),
    c('m1', ['r'], 'main one'),
    c('r', [], 'root'),
  ];
  final branches = [b('main', 'm2'), b('PR-a', 'a1'), b('PR-b', 'b2')];

  test('every commit is on one line of work: the default first, stacks keep their own commits', () {
    final g = HistoryGraph.build(commits, branches, current: 'main');
    String on(String sha) => g.segmentOf(g.rows[g.bySha[sha]!]).name;
    expect(g.defaultBranch, 'main');
    expect([for (final s in ['m2', 'M', 'm1', 'r']) on(s)], everyElement('main'));
    expect(on('a1'), 'PR-a');
    expect([on('b2'), on('b1')], ['PR-b', 'PR-b']);
  });

  test('a merged and deleted branch takes its name from the merge, and knows where it went', () {
    final g = HistoryGraph.build(commits, branches);
    final x = g.segmentOf(g.rows[g.bySha['x1']!]);
    expect(x.name, 'PR-x');
    expect(x.live, isFalse);
    expect(x.mergedInto, 'main');
    expect(x.mergedBy, 'M');
    expect(x.commits, 2);
  });

  test('a branch is stacked on its nearest local ancestor; only a stack off main gets the band', () {
    final g = HistoryGraph.build(commits, branches);
    final segs = {for (final s in g.segments) s.name: s};
    expect(segs['PR-a']!.stackedOn, 'main');
    expect(segs['PR-b']!.stackedOn, 'PR-a');
    expect(segs['PR-b']!.commits, 2);
    expect(g.stackHead(g.rows[0])?.name, 'PR-b');
    expect(g.inStack(g.rows[1]), isTrue);
    expect(g.inStack(g.rows[2]), isFalse);
  });

  test('lanes: a merge opens a second lane that joins again at the fork point', () {
    final g = HistoryGraph.build(commits, branches);
    GraphRow row(String sha) => g.rows[g.bySha[sha]!];
    expect(row('M').lane, 0);
    expect(row('M').bottom.map((e) => e.to), containsAll([0, 1]));
    expect(row('x2').lane, 1);
    expect(row('x1').lane, 1);
    // m1 has two children (M on lane 0, x1 on lane 1): x1's line bends back into lane 0 below it
    expect(row('x1').bottom.map((e) => (e.from, e.to)), containsAll([(1, 0), (0, 0)]));
    expect(row('m1').top.single.to, 0);
    expect(row('r').bottom, isEmpty);
    expect(g.lanes, 2);
  });

  test('labels: local branches first, then remotes, then tags', () {
    final r = GraphRow(c('s', [], 'x', ['tag: v2', 'origin/main', 'HEAD -> main', 'origin/HEAD']), 0, 0, [], [], 1);
    expect(r.labels.map((l) => (l.name, l.kind)), [
      ('main', LabelKind.branch),
      ('origin/main', LabelKind.remote),
      ('v2', LabelKind.tag),
    ]);
  });

  test('merge subjects name the branch they brought in', () {
    expect(mergedBranchName("Merge branch 'PR-x' into main"), 'PR-x');
    expect(mergedBranchName('Merge pull request #12 from nvimos/fix-y'), 'fix-y');
    expect(mergedBranchName("Merge remote-tracking branch 'origin/z'"), 'z');
    expect(mergedBranchName('fix the thing'), isNull);
  });
}
