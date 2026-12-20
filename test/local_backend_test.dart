@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/local/git_repo.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/local/system.dart';

import 'support/fake_system.dart';
import 'support/local_temp_repo.dart';

void main() {
  test('a fake runner answers log and diff', () async {
    final temp = await TempRepo.make();
    final runner = FakeRunner((call) {
      if (call.git.first == 'rev-parse') return ProcessOutput(0, stdout: '${temp.path}\n');
      if (call.git.first == 'log') {
        return const ProcessOutput(0, stdout: 'abc123\u001fabc\u001fA\u001f1700000000\u001fa commit\u001e');
      }
      if (call.git.first == 'merge-base') return const ProcessOutput(0, stdout: 'base123\n');
      if (call.git.first == 'diff') {
        return const ProcessOutput(
          0,
          stdout: 'diff --git a/a.txt b/a.txt\n'
              '--- a/a.txt\n'
              '+++ b/a.txt\n'
              '@@ -1 +1 @@\n'
              '-old\n'
              '+new\n',
        );
      }
      return const ProcessOutput(1, stderr: 'unexpected');
    });
    final backend = await LocalBackend.open(temp.path, runner: runner);
    addTearDown(backend.close);

    final commits = await backend.log('main', 'head');
    expect(commits.single.sha, 'abc123');
    expect(commits.single.subject, 'a commit');

    final diff = await backend.diff('main', 'head');
    expect(diff.mergeBase, 'base123');
    expect(diff.files.single.path, 'a.txt');
  });

  test('stage, unstage and discard leave the expected rows', () async {
    final temp = await TempRepo.make();
    await temp.write('a.txt', 'a\n');
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);

    await backend.stage('a.txt');
    var status = await backend.status();
    expect(status.files.single.path, 'a.txt');
    expect(status.files.single.staged, isTrue);

    await backend.unstage('a.txt');
    status = await backend.status();
    expect(status.files.single.untracked, isTrue);

    await backend.discard('a.txt');
    status = await backend.status();
    expect(status.files, isEmpty);
    expect(File('${temp.path}/a.txt').existsSync(), isFalse);
  });

  test('discard restores a tracked file and stages a deletion', () async {
    final temp = await TempRepo.make();
    await temp.write('a.txt', 'one\n');
    await temp.git(['add', 'a.txt']);
    await temp.git(['commit', '-m', 'a']);
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);

    await temp.write('a.txt', 'two\n');
    await backend.discard('a.txt');
    expect(await File('${temp.path}/a.txt').readAsString(), 'one\n');

    await File('${temp.path}/a.txt').delete();
    await backend.stage('a.txt');
    final status = await backend.status();
    expect(status.files.single.path, 'a.txt');
    expect(status.files.single.staged, isTrue);
  });

  test('stage, unstage and discard one hunk', () async {
    final temp = await TempRepo.make();
    final lines = List.generate(20, (i) => 'line ${i + 1}');
    await temp.write('a.txt', '${lines.join('\n')}\n');
    await temp.git(['add', 'a.txt']);
    await temp.git(['commit', '-m', 'base']);
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);

    lines[1] = 'changed early';
    lines[18] = 'changed late';
    await temp.write('a.txt', '${lines.join('\n')}\n');

    final unstaged = await backend.diffFile('a.txt', staged: false);
    expect(unstaged, isNotNull);
    expect(unstaged!.hunks.length, 2);

    await backend.stageHunk('a.txt', unstaged.hunks.first);
    final staged = await backend.diffFile('a.txt', staged: true);
    expect(staged, isNotNull);
    expect(staged!.hunks.length, 1);

    await backend.unstageHunk('a.txt', staged.hunks.first);
    final again = await backend.diffFile('a.txt', staged: false);
    expect(again!.hunks.length, 2);

    await backend.discardHunk('a.txt', again.hunks.last);
    final text = await File('${temp.path}/a.txt').readAsString();
    expect(text, contains('changed early'));
    expect(text, contains('line 19'));
  });

  test('commit, checkout and a clean merge', () async {
    final temp = await TempRepo.make();
    await temp.write('a.txt', 'a\n');
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);

    await backend.stage('a.txt');
    final sha = await backend.commit('add a');
    expect(sha, hasLength(40));
    expect((await backend.status()).files, isEmpty);

    await temp.git(['branch', 'feature']);
    await temp.git(['checkout', '-q', 'feature']);
    await temp.write('b.txt', 'b\n');
    await temp.git(['add', 'b.txt']);
    await temp.git(['commit', '-q', '-m', 'add b']);
    await temp.git(['checkout', '-q', 'main']);

    final merged = await backend.merge('main', 'feature');
    expect(merged.commit, hasLength(40));
    expect(await File('${temp.path}/b.txt').readAsString(), 'b\n');
  });

  test('checkout with stash leaves the changes in a stash (as the relay does), without a decision it refuses', () async {
    final temp = await TempRepo.make();
    await temp.write('a.txt', 'a\n');
    await temp.git(['add', 'a.txt']);
    await temp.git(['commit', '-q', '-m', 'a']);
    await temp.git(['branch', 'feature']);
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);

    await temp.write('a.txt', 'dirty\n');
    await expectLater(backend.checkout('feature'), throwsA(isA<GitException>()));
    expect(await backend.repo.currentBranch(), 'main');

    await backend.checkout('feature', how: CheckoutHow.stash);
    expect(await backend.repo.currentBranch(), 'feature');
    expect(await File('${temp.path}/a.txt').readAsString(), 'a\n');
    expect((await temp.git(['stash', 'list'])).stdout.toString(), contains('before switching to feature'));
  });

  test('checkout with force discards worktree changes', () async {
    final temp = await TempRepo.make();
    await temp.write('a.txt', 'a\n');
    await temp.git(['add', 'a.txt']);
    await temp.git(['commit', '-q', '-m', 'a']);
    await temp.git(['branch', 'feature']);
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);

    await temp.write('a.txt', 'dirty\n');
    await backend.checkout('feature', how: CheckoutHow.force);
    expect(await File('${temp.path}/a.txt').readAsString(), 'a\n');
    expect(await backend.repo.currentBranch(), 'feature');
  });

  test('setLines, create and move work in the planning folder', () async {
    final temp = await TempRepo.make();
    await temp.write('task.md', 'status: To Do\n\nbody\n');
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);

    await backend.setLines('task.md', [LineEdit(0, 1, ['status: Done'], expect: ['status: To Do'])]);
    expect(await File('${temp.path}/task.md').readAsString(), 'status: Done\n\nbody\n');
    await expectLater(
      backend.setLines('task.md', [LineEdit(0, 1, ['status: X'], expect: ['status: To Do'])]),
      throwsA(isA<GitException>()),
    );

    await backend.create('new.md', ['# New']);
    expect(await File('${temp.path}/new.md').readAsString(), '# New\n');
    await expectLater(backend.create('new.md', ['x']), throwsA(isA<GitException>()));

    await backend.move('task.md', 'archive/task.md');
    expect(await File('${temp.path}/archive/task.md').exists(), isTrue);
    expect(await File('${temp.path}/task.md').exists(), isFalse);
  });

  test('merged lists the branches merged into base, not base or a branch at its tip', () async {
    final temp = await TempRepo.make();
    Future<void> commit(String text) async {
      await temp.write('a.txt', text);
      await temp.git(['add', 'a.txt']);
      await temp.git(['commit', '-m', text]);
    }

    await commit('one\n');
    await temp.git(['branch', 'old']); // left behind: main went on past it
    await commit('two\n');
    await temp.git(['branch', 'fresh']); // at main's tip: nothing of its own yet
    await temp.git(['checkout', '-q', '-b', 'open']);
    await commit('three\n'); // not in main
    await temp.git(['checkout', '-q', 'main']);

    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);
    expect(await backend.merged('main'), {'old'});
  });

  test('graph lists the branches commits with parents and refs; commitInfo has message and files', () async {
    final temp = await TempRepo.make();
    Future<void> commit(String file, String text) async {
      await temp.write(file, text);
      await temp.git(['add', file]);
      await temp.git(['commit', '-q', '-m', text.trim()]);
    }

    await commit('a.txt', 'one\n');
    await temp.git(['checkout', '-q', '-b', 'feature']);
    await commit('b.txt', 'two\n');
    await temp.git(['checkout', '-q', 'main']);
    await temp.git(['tag', 'v1']);

    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);
    final g = await backend.graph();
    expect(g.take(2).map((c) => c.subject), ['two', 'one']); // then TempRepo's first commit
    expect(g[0].refs, ['feature']);
    expect(g[1].refs, containsAll(['main', 'tag: v1']));
    expect(g[0].parents, [g[1].sha]);
    expect(g.last.parents, isEmpty);

    final two = await backend.commitInfo(g[0].sha);
    expect(two.message, 'two');
    expect(two.parents, [g[1].sha]);
    expect(two.files.map((f) => (f.path, f.status, f.additions)), [('b.txt', 'added', 1)]);
    final root = await backend.commitInfo(g.last.sha);
    expect(root.parents, isEmpty);
    expect(root.files, isNotEmpty); // against the empty tree

    // pages, a path, revs (what feature has that main has not), and a --since the commits are in
    expect((await backend.graph(limit: 1, skip: 1)).single.sha, g[1].sha);
    expect((await backend.graph(path: 'b.txt')).map((c) => c.subject), ['two']);
    expect((await backend.graph(revs: ['^main', 'feature'])).map((c) => c.subject), ['two']);
    expect(await backend.graph(since: '1.year.ago'), hasLength(g.length));
    expect(g.first.committed, greaterThan(0));
  });

  test('graph of a path says which commits are merges, whatever their rewritten parents', () async {
    final temp = await TempRepo.make();
    Future<void> commit(String file) async {
      await temp.write(file, '$file\n');
      await temp.git(['add', file]);
      await temp.git(['commit', '-q', '-m', file]);
    }

    await commit('a.txt');
    await temp.git(['checkout', '-q', '-b', 'feature']);
    await commit('f.txt');
    await temp.git(['checkout', '-q', 'main']);
    await commit('m.txt');
    await temp.git(['merge', '-q', '--no-ff', '--no-commit', 'feature']);
    await temp.write('a.txt', 'changed by the merge itself\n');
    await temp.git(['add', 'a.txt']);
    await temp.git(['commit', '-q', '-m', 'not named as one']);

    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);
    final g = await backend.graph(path: 'a.txt');
    expect(g.map((c) => c.subject), ['not named as one', 'a.txt']);
    expect(g.first.parents, hasLength(1)); // rewritten: counting them misses the merge
    expect(g.map((c) => c.isMerge), [true, false]);
    expect((await backend.graph()).where((c) => c.isMerge).map((c) => c.subject), ['not named as one']);
  });

  test('commitInfo of a merge: everything brought in, or with combined what the merge itself did', () async {
    final temp = await TempRepo.make();
    Future<void> commit(String text) async {
      await temp.write('a.txt', text);
      await temp.git(['add', 'a.txt']);
      await temp.git(['commit', '-q', '-m', text.trim()]);
    }

    await commit('base\n');
    await temp.git(['checkout', '-q', '-b', 'feature']);
    await commit('feature\n');
    await temp.write('f.txt', 'f\n');
    await temp.git(['add', 'f.txt']);
    await temp.git(['commit', '-q', '-m', 'f']);
    await temp.git(['checkout', '-q', 'main']);
    await commit('main\n');
    // conflicts on a.txt (exit 1)
    await Process.run('git', ['-c', 'core.fsmonitor=false', 'merge', '-q', 'feature'], workingDirectory: temp.path);
    await temp.write('a.txt', 'resolved\n');
    await temp.git(['add', 'a.txt']);
    await temp.git(['commit', '-q', '--no-edit']);

    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);
    final merge = (await backend.graph()).first;
    expect(merge.parents, hasLength(2));
    final all = await backend.commitInfo(merge.sha);
    expect(all.combined, isFalse);
    expect(all.files.map((f) => f.path), containsAll(['a.txt', 'f.txt']));
    final own = await backend.commitInfo(merge.sha, combined: true);
    expect(own.combined, isTrue);
    expect(own.files.map((f) => f.path), ['a.txt']); // f.txt merged cleanly: not the merge's own work
    expect(own.files.single.hunks.single.lines.map((l) => '${l.kind.name} ${l.text}'), contains('add resolved'));
  });

  test('read-only queries answer from the repository', () async {
    final temp = await TempRepo.make();
    await temp.write('a.txt', 'one\ntwo\n');
    await temp.git(['add', 'a.txt']);
    await temp.git(['commit', '-m', 'add a']);
    final second = _sha(await temp.git(['rev-parse', 'HEAD']));

    await temp.git(['branch', 'feature']);
    await temp.write('a.txt', 'one\ntwo\nthree\n');
    await temp.git(['add', 'a.txt']);
    await temp.git(['commit', '-m', 'extend a']);
    final head = _sha(await temp.git(['rev-parse', 'HEAD']));

    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);

    final branches = await backend.branches();
    expect(branches.current, 'main');
    expect(branches.list.map((branch) => branch.name), containsAll(['main', 'feature']));
    expect(branches.list.firstWhere((branch) => branch.name == 'main').sha, head);

    final commits = await backend.log('feature', 'main');
    expect(commits.map((commit) => commit.subject), ['extend a']);
    expect(commits.single.sha, head);

    final diff = await backend.diff('feature', 'main');
    expect(diff.base, 'feature');
    expect(diff.head, 'main');
    expect(diff.mergeBase, second);
    final changed = diff.files.firstWhere((file) => file.path == 'a.txt');
    expect(changed.hunks, isNotEmpty);
    expect(changed.additions, greaterThan(0));

    await temp.write('a.txt', 'one\ntwo\nthree\nfour\n');
    await temp.write('staged.txt', 'staged\n');
    await temp.git(['add', 'staged.txt']);
    await temp.write('untracked.txt', 'untracked\n');

    final status = await backend.status();
    expect(status.branch, 'main');

    final staged = status.files.firstWhere((file) => file.path == 'staged.txt');
    expect(staged.staged, isTrue);
    expect(staged.unstaged, isFalse);
    expect(staged.index, 'A');
    expect(staged.worktree, ' ');

    final unstaged = status.files.firstWhere((file) => file.path == 'a.txt');
    expect(unstaged.staged, isFalse);
    expect(unstaged.unstaged, isTrue);
    expect(unstaged.index, ' ');
    expect(unstaged.worktree, 'M');

    final untracked = status.files.firstWhere((file) => file.path == 'untracked.txt');
    expect(untracked.untracked, isTrue);
    expect(untracked.unstaged, isFalse);
    expect(untracked.index, '?');
    expect(untracked.worktree, '?');

    final changedDiff = await backend.diffFile('a.txt', staged: false);
    expect(changedDiff, isNotNull);
    expect(changedDiff!.path, 'a.txt');
    expect(changedDiff.hunks, isNotEmpty);

    final addedDiff = await backend.diffFile('staged.txt', staged: true);
    expect(addedDiff, isNotNull);
    expect(addedDiff!.path, endsWith('staged.txt'));

    final untrackedDiff = await backend.diffFile('untracked.txt', staged: false);
    expect(untrackedDiff, isNotNull);
    expect(untrackedDiff!.path, endsWith('untracked.txt'));

    final tracking = await backend.tracking();
    expect(tracking.repoRoot, isNotEmpty);
    expect(tracking.root, isNotEmpty);

    final dirs = await backend.dirs();
    expect(dirs.source, 'local');
    expect(dirs.dirs, [backend.root]);
    expect(await backend.pluginRoot(), isNull);
  });

}

String _sha(ProcessResult result) => result.stdout.toString().trim();
