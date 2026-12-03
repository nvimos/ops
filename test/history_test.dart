import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/local/diff_parse.dart';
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

  test('a plain merge subject is exactly "Merge branch \'x\'", on a merge', () {
    expect(plainMergeName("Merge branch 'PR-x'"), 'PR-x');
    expect(plainMergeName("Merge branch 'feature/a b'"), 'feature/a b');
    for (final other in [
      "Merge branch 'PR-x' into main",
      "Merge branch 'PR-x': the reason",
      "Merge branches 'a' and 'b'",
      "Merge remote-tracking branch 'origin/z'",
      "Revert \"Merge branch 'PR-x'\"",
      "merge branch 'PR-x'",
      "Merge branch ''",
      'Merge branch PR-x',
    ]) {
      expect(plainMergeName(other), isNull, reason: other);
    }
    final rows = HistoryGraph.build([
      c('M', ['r', 'x'], "Merge branch 'PR-x'"),
      c('x', ['r'], "Merge branch 'only-by-name'"),
      c('r', [], 'root'),
    ], [b('main', 'M')]).rows;
    expect(rows.map((r) => r.plainMerge), ['PR-x', null, null]);
  });

  test('stacks: a branch off main with the ones stacked on it, and the commit it starts from', () {
    final g = HistoryGraph.build(commits, branches);
    expect(g.stacks, hasLength(1));
    final s = g.stacks.single;
    expect(s.branches.map((b) => b.name), ['PR-a', 'PR-b']);
    expect(s.base, 'm2');
    expect(s.title, 'stack: PR-a → PR-b, 3 commits');
    expect(g.stackOf(g.rows[g.bySha['b1']!])?.root, 'PR-a');
    expect(g.stackOf(g.rows[g.bySha['m1']!]), isNull);
  });

  test('only: a subset laid out anew, a hidden parent replaced by its nearest shown ancestor', () {
    final g = HistoryGraph.build(commits, branches);
    final sub = g.only([for (final c in commits) if (['b2', 'a1', 'm1'].contains(c.sha)) c]);
    expect(sub.rows.map((r) => r.commit.sha), ['b2', 'a1', 'm1']);
    expect(sub.segmentOf(sub.rows[0]).name, 'PR-b'); // the segments stay
    // b2's hidden parent b1 leads to a1: one lane, a straight line
    expect(sub.rows[0].bottom.map((e) => (e.from, e.to)), [(0, 0)]);
    expect(sub.lanes, 1);
    expect(identical(sub.segments, g.segments), isTrue);
  });

  test('only: a commit no load had (a path filter beyond the range) is on its own segment', () {
    final g = HistoryGraph.build(commits, branches);
    final sub = g.only([c('zz', [], 'old one')]);
    expect(sub.segmentOf(sub.rows.single).name, 'unnamed');
  });

  test('an incomplete load keeps the line of an unloaded parent; a complete one drops it', () {
    final page = [c('t', ['older'], 'tip', ['main'])];
    final open = HistoryGraph.build(page, [b('main', 't')], complete: false);
    expect(open.rows.single.bottom, hasLength(1));
    final done = HistoryGraph.build(page, [b('main', 't')]);
    expect(done.rows.single.bottom, isEmpty);
  });

  test('topoMerge: two loads as one list, children before parents, newest first', () {
    GraphCommit at(String sha, List<String> p, int t) =>
        GraphCommit({'sha': sha, 'parents': p, 'author': 'A', 'date': t, 'cdate': t, 'subject': sha, 'refs': []});
    final range = [at('n2', ['n1'], 50), at('b3', ['b2'], 40), at('n1', ['base'], 30)];
    final older = [at('b3', ['b2'], 40), at('b2', ['b1'], 20), at('b1', ['base'], 10)];
    expect(topoMerge(range, older).map((x) => x.sha), ['n2', 'b3', 'n1', 'b2', 'b1']);
    expect(identical(topoMerge(range, const []), range), isTrue);
  });

  test('groupByStack: a heading per stack with its branches, then the rest, folded at first', () {
    final g = HistoryGraph.build(commits, branches);
    final items = groupByStack(g, {});
    String text(GroupItem i) => switch (i) {
      StackHeading h => 'H ${h.title}${h.folded ? ' (folded)' : ''}',
      BranchHeading b => 'B ${b.segment.name} ${b.count}',
      CommitItem c => g.rows[c.row].commit.sha,
    };
    expect(items.map(text), [
      'H stack: PR-a → PR-b, 3 commits',
      'B PR-a 1',
      'a1',
      'B PR-b 2',
      'b2',
      'b1',
      'H main and merged work, 6 commits (folded)',
    ]);
    expect(groupByStack(g, {'PR-a', ''}).map(text), [
      'H stack: PR-a → PR-b, 3 commits (folded)',
      'H main and merged work, 6 commits',
      'm2',
      'M',
      'x2',
      'x1',
      'm1',
      'r',
    ]);
  });

  test('a combined diff becomes a diff against the first parent', () {
    const cc = 'diff --cc a.txt\n'
        'index 1111111,2222222..3333333\n'
        '--- a/a.txt\n'
        '+++ b/a.txt\n'
        '@@@ -1,3 -1,3 +1,3 @@@\n'
        '  one\n'
        '- ours\n'
        ' -theirs\n'
        '++both\n'
        ' +only theirs had it\n'
        '  three\n';
    final files = parseCombinedDiff(cc);
    expect(files.single.path, 'a.txt');
    final lines = files.single.hunks.single.lines.map((l) => '${l.kind.name} ${l.text}');
    expect(lines, ['context one', 'del ours', 'add both', 'context only theirs had it', 'context three']);
    expect((files.single.additions, files.single.deletions), (1, 1));
    expect(files.single.hunks.single.oldCount, 4);
    expect(files.single.hunks.single.newCount, 4);
  });

  group('remotes in the graph', () {
    List<String> names(List<GraphLabel> l, LabelKind k) => [for (final x in l) if (x.kind == k) x.name];

    test('a remote other than origin is labelled as a remote; the default set is origin only', () {
      const refs = ['HEAD -> main', 'upstream/main', 'origin/main', 'origin/HEAD', 'tag: v1'];
      final two = graphLabels(refs, remotes: {'origin', 'upstream'});
      expect(names(two, LabelKind.remote), ['upstream/main', 'origin/main']);
      expect(names(two, LabelKind.branch), ['main']);
      final dflt = graphLabels(refs);
      expect(names(dflt, LabelKind.remote), ['origin/main']);
      expect(names(dflt, LabelKind.branch), ['main', 'upstream/main'], reason: 'unknown remote: as before');
    });

    test('two remotes on one commit are both labelled; a remote name with a slash works', () {
      final labels = graphLabels(['origin/x', 'team/fork/x'], remotes: {'origin', 'team/fork'});
      expect(names(labels, LabelKind.remote), ['origin/x', 'team/fork/x']);
    });

    test('a remote tip ahead of the local branches is a remote band, not a local one', () {
      final all = [c('u2', ['m1'], 'ahead', ['upstream/main']), c('m1', [], 'root', ['main'])];
      final g = HistoryGraph.build(all, [b('main', 'm1')], remotes: {'origin', 'upstream'});
      final seg = g.segments.firstWhere((s) => s.name == 'upstream/main');
      expect((seg.remote, seg.live), (true, false));
      expect(g.segmentOf(g.rows[g.bySha['u2']!]).name, 'upstream/main');
      expect(names(g.rows[g.bySha['u2']!].labels, LabelKind.remote), ['upstream/main']);
      expect(g.segments.where((s) => s.live).map((s) => s.name), ['main']);

      final old = HistoryGraph.build(all, [b('main', 'm1')]); // origin only: the tip is no remote
      expect(old.segments.where((s) => s.remote), isEmpty);
    });

    test('origin as before, also in a filtered subset', () {
      final all = [c('o2', ['m1'], 'ahead', ['origin/main']), c('m1', [], 'root', ['main'])];
      final g = HistoryGraph.build(all, [b('main', 'm1')]);
      expect(g.segments.where((s) => s.remote).map((s) => s.name), ['origin/main']);
      final only = g.only([all.first]);
      expect(names(only.rows.single.labels, LabelKind.remote), ['origin/main']);
    });
  });
}
