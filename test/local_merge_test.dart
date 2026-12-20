@Tags(['integration'])
library;

// Merging beside the checkout in the local backend (lib/local/merge_beside.dart): the same cases as
// the relay's test_14_merge.lua.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/local/git_repo.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/local/system.dart';

import 'support/local_temp_repo.dart';
import 'support/temp_dirs.dart';

const _b = 'b1\nb2\nb3\nb4\nb5\n';

/// The real processes, with the arguments of each kept.
class _Recording extends SystemProcessRunner {
  final calls = <List<String>>[];

  @override
  Future<ProcessOutput> run(
    String exe,
    List<String> args, {
    String? cwd,
    String? stdin,
    Encoding encoding = systemEncoding,
    Map<String, String>? environment,
    Duration? timeout,
  }) {
    calls.add(args);
    return super.run(exe, args, cwd: cwd, stdin: stdin, encoding: encoding, environment: environment, timeout: timeout);
  }
}

/// A `read-tree` that writes part of the merge and then fails, as with a file another program holds.
class _HalfReadTree extends SystemProcessRunner {
  _HalfReadTree([this.partly]);

  /// The file it leaves behind half merged.
  final File? partly;

  @override
  Future<ProcessOutput> run(
    String exe,
    List<String> args, {
    String? cwd,
    String? stdin,
    Encoding encoding = systemEncoding,
    Map<String, String>? environment,
    Duration? timeout,
  }) {
    if (!args.contains('read-tree')) {
      return super.run(exe, args, cwd: cwd, stdin: stdin, encoding: encoding, environment: environment, timeout: timeout);
    }
    partly?.writeAsStringSync('half merged\n');
    return Future.value(const ProcessOutput(128, stderr: 'fatal: cannot write'));
  }
}

/// A `git stash create` that fails, as in a repository with no initial commit or a broken stash.
class _FailingStashCreate extends SystemProcessRunner {
  @override
  Future<ProcessOutput> run(
    String exe,
    List<String> args, {
    String? cwd,
    String? stdin,
    Encoding encoding = systemEncoding,
    Map<String, String>? environment,
    Duration? timeout,
  }) {
    final at = args.indexOf('stash');
    if (at >= 0 && args.skip(at + 1).contains('create')) {
      return Future.value(const ProcessOutput(128, stderr: 'fatal: cannot create a stash'));
    }
    return super.run(exe, args, cwd: cwd, stdin: stdin, encoding: encoding, environment: environment, timeout: timeout);
  }
}

void main() {
  late TempRepo temp;
  late LocalBackend backend;

  Future<String> sha(String rev) async => (await temp.git(['rev-parse', rev])).stdout.toString().trim();
  String read(String f) => File('${temp.path}/$f').readAsStringSync();

  Future<void> commitAll(String msg) async {
    await temp.git(['add', '.']);
    await temp.git(['commit', '-q', '-m', msg]);
  }

  // A clean merge onto the checked-out main: feature changes line 1 of b.txt and adds c.txt. My
  // edits: a.txt (not merged) and b.txt at [line] (1: feature's line, 5: another one).
  Future<void> editing(int? line) async {
    await temp.write('b.txt', _b);
    await commitAll('five lines');
    await temp.git(['checkout', '-q', '-b', 'feature']);
    await temp.write('b.txt', _b.replaceFirst('b1', 'feature'));
    await temp.write('c.txt', 'new\n');
    await commitAll('feature work');
    await temp.git(['checkout', '-q', 'main']);
    await temp.write('a.txt', 'my a\n');
    if (line != null) await temp.write('b.txt', _b.replaceFirst('b$line', 'mine'));
  }

  // main and feature both change b.txt: a conflict.
  Future<void> conflicting() async {
    await temp.write('b.txt', 'bee\n');
    await commitAll('b');
    await temp.git(['checkout', '-q', '-b', 'feature']);
    await temp.write('b.txt', 'feature\n');
    await temp.write('c.txt', 'new\n');
    await commitAll('feature work');
    await temp.git(['checkout', '-q', 'main']);
    await temp.write('b.txt', 'main\n');
    await commitAll('main work');
  }

  setUp(() async {
    temp = await TempRepo.make();
    // Global zdiff3 would put ||||||| into "ours" and break the hunk checks.
    await temp.git(['config', 'merge.conflictStyle', 'merge']);
    await temp.write('a.txt', 'one\n');
    await commitAll('a');
    backend = await LocalBackend.open(temp.path);
    backend.mergeTemp = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_merge_')).path;
    addTearDown(backend.close);
  });

  test('check names the merged files I am editing; another branch checked out is not here', () async {
    await editing(5);
    final c = await backend.mergeCheck('main', 'feature');
    expect(c.here, isTrue);
    expect(c.files, ['b.txt']);
    expect(c.unsaved, isEmpty);
    await temp.git(['checkout', '-q', '-b', 'mine']);
    expect((await backend.mergeCheck('main', 'feature')).here, isFalse);
  });

  test('an edit in a merged file refuses by default; nothing moves', () async {
    await editing(5);
    final before = await sha('main');
    await expectLater(backend.merge('main', 'feature'), throwsA(isA<GitException>().having((e) => e.message, 'message', contains('uncommitted changes in b.txt'))));
    expect(await sha('main'), before);
  });

  test('stash, apply, pop keeps my edit on top and drops the stash; an unrelated edit stays', () async {
    await editing(5);
    final r = await backend.merge('main', 'feature', how: MergeHow.stash);
    expect(r.commit, await sha('main'));
    expect(r.stash, 'dropped');
    expect(read('b.txt'), 'feature\nb2\nb3\nb4\nmine\n');
    expect(read('a.txt'), 'my a\n');
    expect(read('c.txt'), 'new\n');
    expect((await temp.git(['stash', 'list'])).stdout.toString().trim(), isEmpty);
  });

  test('stash, apply, pop on the same line leaves markers and keeps the stash', () async {
    await editing(1);
    final r = await backend.merge('main', 'feature', how: MergeHow.stash);
    expect(r.stash, 'kept');
    expect(read('b.txt'), contains('<<<<<<<'));
    expect((await temp.git(['stash', 'list'])).stdout.toString(), contains('ops: merge feature'));
  });

  // Newer git exits 128 for an apply onto an unmerged index, older git 1: don't run it at all.
  // Two full stash merges: over the default 11s.
  test('a clash in the files is applied once; a clash in the staged part is applied again', () async {
    Future<List<List<String>>> applies({required bool staged}) async {
      await temp.git(['reset', '-q', '--hard']);
      await temp.git(['stash', 'clear']);
      await temp.git(['checkout', '-q', '-B', 'main', 'feature~1']);
      await temp.write('b.txt', _b.replaceFirst('b1', 'mine'));
      if (staged) await temp.git(['add', 'b.txt']);
      final runner = _Recording();
      final recorded = await LocalBackend.open(temp.path, runner: runner);
      addTearDown(recorded.close);
      expect((await recorded.merge('main', 'feature', how: MergeHow.stash)).stash, 'kept');
      expect(read('b.txt'), contains('<<<<<<<'));
      return [for (final a in runner.calls) if (a.contains('apply')) a.sublist(a.indexOf('apply') + 1)];
    }

    await editing(null);
    expect(await applies(staged: false), [['-q', '--index']]);
    expect(await applies(staged: true), [['-q', '--index'], ['-q']]);
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('discard throws my edit in a merged file away; behind moves main only', () async {
    await editing(5);
    await backend.merge('main', 'feature', how: MergeHow.discard);
    expect(read('b.txt'), _b.replaceFirst('b1', 'feature'));
    expect(read('a.txt'), 'my a\n');

    await temp.git(['reset', '-q', '--hard', 'main~1']);
    await temp.write('b.txt', _b.replaceFirst('b5', 'mine'));
    final r = await backend.merge('main', 'feature', how: MergeHow.behind);
    expect(r.behind, isTrue);
    expect(r.commit, await sha('main'));
    expect(read('b.txt'), _b.replaceFirst('b5', 'mine'));
    expect(File('${temp.path}/c.txt').existsSync(), isFalse);
  });

  test('an untracked file the merge would write over refuses before anything moves or is discarded', () async {
    await editing(5);
    await temp.write('c.txt', 'my notes\n');
    final before = await sha('main');
    for (final how in [MergeHow.refuse, MergeHow.stash, MergeHow.discard]) {
      await expectLater(
        backend.merge('main', 'feature', how: how),
        throwsA(isA<GitException>().having((e) => e.message, 'message', allOf(contains('untracked'), contains('c.txt')))),
        reason: '$how',
      );
      expect(await sha('main'), before, reason: '$how');
      expect(read('b.txt'), _b.replaceFirst('b5', 'mine'), reason: '$how');
      expect(read('c.txt'), 'my notes\n', reason: '$how');
    }
    expect((await temp.git(['stash', 'list'])).stdout, isEmpty);
    expect((await temp.git(['diff', '--cached', '--name-only'])).stdout, isEmpty);
  });

  test('an edit to a file the merge renames counts as an edit to a merged file', () async {
    await temp.write('b.txt', _b);
    await commitAll('five lines');
    await temp.git(['checkout', '-q', '-b', 'feature']);
    await temp.git(['mv', 'b.txt', 'renamed.txt']);
    await commitAll('rename');
    await temp.git(['checkout', '-q', 'main']);
    await temp.write('b.txt', _b.replaceFirst('b5', 'mine'));
    final before = await sha('main');
    expect((await backend.mergeCheck('main', 'feature')).files, ['b.txt']);
    await expectLater(backend.merge('main', 'feature'), throwsA(isA<GitException>()));
    expect(await sha('main'), before);
    expect(read('b.txt'), _b.replaceFirst('b5', 'mine'));
  });

  test('an untracked file beside a rename is not its target: preflight is read-only and the merge goes ahead', () async {
    await temp.write('b.txt', _b);
    await commitAll('five lines');
    await temp.git(['checkout', '-q', '-b', 'feature']);
    await temp.git(['mv', 'b.txt', 'renamed.txt']);
    await commitAll('rename');
    await temp.git(['checkout', '-q', 'main']);
    await temp.write('renamed.txt.notes', 'my notes\n');
    final before = await sha('main');
    final statusBefore = (await temp.git(['status', '--porcelain', '--untracked-files=all'])).stdout.toString();

    final check = await backend.mergeCheck('main', 'feature');
    expect(check.files, isEmpty, reason: 'an untracked file is not an edit to a merged file');
    expect(await sha('main'), before, reason: 'preflight does not move the branch');
    expect((await temp.git(['status', '--porcelain', '--untracked-files=all'])).stdout.toString(), statusBefore,
        reason: 'preflight changes nothing in the folder');
    expect(read('renamed.txt.notes'), 'my notes\n');
    expect(File('${temp.path}/renamed.txt').existsSync(), isFalse);
    expect((await temp.git(['stash', 'list'])).stdout.toString().trim(), isEmpty);

    final r = await backend.merge('main', 'feature');
    expect(r.commit, await sha('main'));
    expect(read('renamed.txt'), _b);
    expect(File('${temp.path}/b.txt').existsSync(), isFalse);
    expect(read('renamed.txt.notes'), 'my notes\n', reason: 'the untracked file stays');
  });

  test('when the folder cannot be brought forward the branch is put back', () async {
    await editing(null);
    final before = await sha('main');
    final lock = File('${temp.path}/.git/index.lock')..writeAsStringSync('');
    await expectLater(backend.merge('main', 'feature'), throwsA(isA<GitException>()));
    lock.deleteSync();
    expect(await sha('main'), before);
    expect(read('a.txt'), 'my a\n');
    expect((await temp.git(['diff', '--cached', '--name-only'])).stdout, isEmpty);
  });

  Future<LocalBackend> failing(File? partly) async {
    final b = await LocalBackend.open(temp.path, runner: _HalfReadTree(partly));
    addTearDown(b.close);
    return b;
  }

  Future<String> stashList() async => (await temp.git(['stash', 'list'])).stdout.toString().trim();

  test('when git stash create fails, discard refuses before moving base or losing the edit', () async {
    await editing(5);
    final b = await LocalBackend.open(temp.path, runner: _FailingStashCreate());
    addTearDown(b.close);
    final before = await sha('main');
    await expectLater(
      b.merge('main', 'feature', how: MergeHow.discard),
      throwsA(isA<GitException>().having((e) => e.message, 'message', allOf(contains('stash'), contains('cannot create a stash')))),
    );
    expect(await sha('main'), before);
    expect(read('b.txt'), _b.replaceFirst('b5', 'mine'));
    expect(read('a.txt'), 'my a\n');
    expect(await stashList(), isEmpty);
    expect((await temp.git(['status', '--porcelain', '--untracked-files=no'])).stdout, contains('b.txt'));
  });

  test('a stash that cannot come back after a failed merge is named in the error with how to restore it', () async {
    await editing(5);
    final b = await failing(File('${temp.path}/b.txt'));
    await expectLater(
      b.merge('main', 'feature', how: MergeHow.stash),
      throwsA(isA<GitException>().having(
        (e) => e.message,
        'message',
        allOf(contains('git stash'), contains('ops: merge feature'), contains('may remain'), contains('git stash apply')),
      )),
    );
    expect(await stashList(), contains('ops: merge feature'));
  });

  test('merge actions in a repository with no first commit refuse cleanly and change nothing', () async {
    final empty = await TempRepo.nested(temp, 'no-first-commit');
    final b = await LocalBackend.open(empty.path);
    addTearDown(b.close);
    b.mergeTemp = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_merge_')).path;
    await empty.write('staged.txt', 'one\n');
    await empty.git(['add', 'staged.txt']);

    final actions = <String, Future<Object?> Function()>{
      'mergeCheck': () => b.mergeCheck('main', 'feature'),
      'mergePreflight': () => b.mergePreflight('main', 'feature'),
      'merge': () => b.merge('main', 'feature'),
      'merge discard': () => b.merge('main', 'feature', how: MergeHow.discard),
      'mergeStart': () => b.mergeStart('main', 'feature'),
      'mergeRebase': () => b.mergeRebase('main', 'feature'),
      'rebase': () => b.rebase('main', 'feature'),
    };
    for (final action in actions.entries) {
      await expectLater(
        action.value(),
        throwsA(isA<GitException>().having((e) => e.message, 'message', isNotEmpty)),
        reason: action.key,
      );
    }
    final showRef = await Process.run('git', ['-c', 'core.fsmonitor=false', 'show-ref'], workingDirectory: empty.dir.path);
    expect(showRef.exitCode, isNot(0), reason: 'no commit or branch was created');
    expect(showRef.stdout.toString().trim(), isEmpty);
    expect((await empty.git(['status', '--porcelain'])).stdout.toString().trim(), 'A  staged.txt');
    expect(File('${empty.path}/staged.txt').readAsStringSync(), 'one\n');
    expect((await empty.git(['stash', 'list'])).stdout.toString().trim(), isEmpty);
    expect(File('${empty.path}/.git/MERGE_HEAD').existsSync(), isFalse);
    final worktrees = (await empty.git(['worktree', 'list', '--porcelain'])).stdout.toString();
    expect('worktree '.allMatches(worktrees), hasLength(1), reason: 'no merge worktree was left behind');
  });

  test('discard gives my edits back when the folder cannot follow', () async {
    await editing(5);
    final b = await failing(null);
    final before = await sha('main');
    await expectLater(b.merge('main', 'feature', how: MergeHow.discard), throwsA(isA<GitException>()));
    expect(await sha('main'), before);
    expect(read('b.txt'), _b.replaceFirst('b5', 'mine'));
    expect(read('a.txt'), 'my a\n');
    expect(await stashList(), isEmpty);
  });

  test('discard keeps nothing in the stash when the merge goes through; a staged deletion too', () async {
    await editing(null);
    await temp.git(['rm', '-q', 'b.txt']);
    await backend.merge('main', 'feature', how: MergeHow.discard);
    expect(read('b.txt'), _b.replaceFirst('b1', 'feature'));
    expect(await stashList(), isEmpty);
  });

  test('an untracked file that differs only in case is in the way, where git ignores case', () async {
    final ignores = (await temp.git(['config', '--default', 'false', '--get', 'core.ignorecase'])).stdout.toString().trim() == 'true';
    if (!ignores) return markTestSkipped('a case-sensitive file system');
    await editing(5);
    await temp.write('C.txt', 'my notes\n');
    final before = await sha('main');
    await expectLater(
      backend.merge('main', 'feature', how: MergeHow.discard),
      throwsA(isA<GitException>().having((e) => e.message, 'message', allOf(contains('untracked'), contains('C.txt')))),
    );
    expect(await sha('main'), before);
    expect(read('b.txt'), _b.replaceFirst('b5', 'mine'));
    expect(read('C.txt'), 'my notes\n');
  });

  test('a merge with a clean folder does not write over an ignored file', () async {
    await editing(null);
    await temp.git(['checkout', '-q', '--', 'a.txt']);
    File('${temp.path}/.git/info/exclude').writeAsStringSync('c.txt\n');
    await temp.write('c.txt', 'my secrets\n');
    final before = await sha('main');
    await expectLater(
      backend.merge('main', 'feature'),
      throwsA(isA<GitException>().having((e) => e.message, 'message', allOf(contains('untracked'), contains('c.txt')))),
    );
    expect(await sha('main'), before);
    expect(read('c.txt'), 'my secrets\n');
  });

  test('a merge into a base that is not checked out moves only the branch', () async {
    await editing(null);
    await temp.git(['checkout', '-q', '-b', 'mine']);
    final r = await backend.merge('main', 'feature');
    expect(r.commit, await sha('main'));
    expect(read('a.txt'), 'my a\n');
    expect(File('${temp.path}/c.txt').existsSync(), isFalse);
  });

  test('a conflict waits in its worktree: hunks, pick, add, then finish brings the folder forward', () async {
    await conflicting();
    expect(await backend.mergePreflight('main', 'feature'), ['b.txt']);
    final s = await backend.mergeStart('main', 'feature');
    expect(s.files, ['b.txt']);
    expect(read('b.txt'), 'main\n');
    final hunks = await backend.mergeHunks(s.path, 'b.txt');
    expect(hunks.single.ours, ['main']);
    expect(hunks.single.theirs, ['feature']);
    await expectLater(backend.mergeAdd(s.path, 'b.txt'), throwsA(isA<GitException>()));
    await backend.mergePick(s.path, 'b.txt', 0, 'theirs');
    await backend.mergeAdd(s.path, 'b.txt');
    expect(await backend.mergeUnmerged(s.path), isEmpty);
    await temp.write('a.txt', 'my edit\n');
    final r = await backend.mergeFinish('main', 'feature', s.path);
    expect(r.commit, await sha('main'));
    expect((read('b.txt'), read('c.txt'), read('a.txt')), ('feature\n', 'new\n', 'my edit\n'));
    expect(Directory(s.path).existsSync(), isFalse);
  });

  test('finish refuses when base moved meanwhile, and keeps the worktree; abort removes it', () async {
    await conflicting();
    await temp.git(['checkout', '-q', '-b', 'mine', 'main~1']);
    final s = await backend.mergeStart('main', 'feature');
    await backend.mergePick(s.path, 'b.txt', 0, 'theirs');
    await backend.mergeAdd(s.path, 'b.txt');
    await temp.git(['checkout', '-q', 'main']);
    await temp.write('a.txt', 'agent fix\n');
    await commitAll('agent fix');
    final moved = await sha('main');
    await temp.git(['checkout', '-q', 'mine']);
    await expectLater(
      backend.mergeFinish('main', 'feature', s.path),
      throwsA(isA<GitException>().having((e) => e.message, 'message', contains('base moved during the merge'))),
    );
    expect(await sha('main'), moved);
    expect(Directory(s.path).existsSync(), isTrue);
    await backend.mergeAbort(s.path);
    expect(Directory(s.path).existsSync(), isFalse);
  });

  test('mergeRebase puts head on the moved base beside the checkout; the merge is then a fast-forward', () async {
    await editing(null);
    await temp.write('d.txt', 'agent fix\n');
    await temp.git(['add', 'd.txt']);
    await temp.git(['commit', '-q', '-m', 'agent fix']);
    final next = await backend.mergeRebase('main', 'feature');
    expect(next, await sha('feature'));
    expect(await sha('feature~1'), await sha('main'));
    expect(read('a.txt'), 'my a\n');
    expect(await backend.mergeRebase('main', 'feature'), RepoBackend.upToDate);
    expect((await backend.merge('main', 'feature')).commit, next);
    expect(read('c.txt'), 'new\n');
  });

  test('a conflicting rebase is undone and names the files', () async {
    await conflicting();
    final before = await sha('feature');
    await expectLater(
      backend.mergeRebase('main', 'feature'),
      throwsA(isA<GitException>().having((e) => e.message, 'message', contains('rebase conflict in b.txt'))),
    );
    expect(await sha('feature'), before);
  });

  // The user's own config has rerere on with autoUpdate (a review, 2026-12-11): git fills in and
  // stages a fix it recorded before, and stops with nothing unmerged. Merge and Rebase read the
  // config and still report the conflict by name, undone, saying rerere had a fix for it.
  test('with rerere and autoUpdate in my config, a conflict rerere fills in is still named and undone', () async {
    await conflicting();
    await temp.git(['config', 'rerere.enabled', 'true']);
    await temp.git(['config', 'rerere.autoUpdate', 'true']);
    // I resolved this merge once by hand: rerere recorded it
    await expectLater(temp.git(['merge', 'feature']), throwsStateError); // the conflict
    await temp.write('b.txt', 'both\n');
    await commitAll('resolved');
    await temp.git(['reset', '-q', '--hard', 'HEAD~1']);
    final before = await sha('main');
    final named = allOf(contains('conflict in b.txt'), contains('rerere'));
    await expectLater(
      backend.merge('main', 'feature'),
      throwsA(isA<GitException>().having((e) => e.message, 'message', allOf(contains('merge undone'), named))),
    );
    expect(await sha('main'), before);
    expect(read('b.txt'), 'main\n');
    final head = await sha('feature');
    await expectLater(
      backend.mergeRebase('main', 'feature'),
      throwsA(isA<GitException>().having((e) => e.message, 'message', allOf(contains('rebase undone'), named))),
    );
    expect(await sha('feature'), head);
  });

  test('the outcome of an old relay (a bare sha) reads as a plain merge', () {
    final o = MergeOutcome.from('abc');
    expect((o.commit, o.stash, o.behind), ('abc', null, false));
  });
}
