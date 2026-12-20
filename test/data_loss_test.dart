@Tags(['integration'])
library;

// Actions that threw work away without a word: they ask first, or show what goes.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/backend.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/state/add_ignore.dart';
import 'package:nvimos_poc/backend/repo_backend.dart' show CheckoutHow;
import 'package:nvimos_poc/state/overwrites.dart';
import 'package:nvimos_poc/state/session.dart';

import 'session_test.dart' show until;
import 'support/local_temp_repo.dart';
import 'support/nvim.dart';
import 'support/temp_dirs.dart';

Future<void> _commit(TempRepo temp, Map<String, String> files) async {
  for (final e in files.entries) {
    await temp.write(e.key, e.value);
    await temp.git(['add', '-f', e.key]);
  }
  await temp.git(['commit', '-q', '-m', files.keys.join(' ')]);
}

Future<(LocalBackend, Session)> _open(TempRepo temp) async {
  final backend = await LocalBackend.open(temp.path);
  backend.mergeTemp = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_merge_')).path;
  addTearDown(backend.close);
  return (backend, Session()..backend = backend);
}

/// main and feature both change a.txt and b.txt. Checked out: main.
Future<TempRepo> _conflicting() async {
  final temp = await TempRepo.make();
  await _commit(temp, {'a.txt': 'base\n', 'b.txt': 'base\n'});
  await temp.git(['checkout', '-q', '-b', 'feature']);
  await _commit(temp, {'a.txt': 'theirs\n', 'b.txt': 'theirs\n'});
  await temp.git(['checkout', '-q', 'main']);
  await _commit(temp, {'a.txt': 'ours\n', 'b.txt': 'ours\n'});
  return temp;
}

/// `other` has files that are mine and untracked on main, in every way a forced checkout takes them.
Future<TempRepo> _overwriting() async {
  final temp = await TempRepo.make();
  await _commit(temp, {'a.txt': 'a\n'});
  await temp.git(['checkout', '-q', '-b', 'other']);
  await _commit(temp, {'notes.txt': 'theirs\n', 'build/out.log': 'theirs\n', 'readme.md': 'theirs\n', 'folder': 'theirs\n'});
  await temp.git(['checkout', '-q', 'main']);
  await temp.write('a.txt', 'changed\n');
  await temp.write('notes.txt', 'mine\n');
  await temp.write('build/out.log', 'mine, and ignored\n');
  await temp.write(Platform.isWindows ? 'ReadMe.MD' : 'readme.md', 'mine\n');
  await temp.write('folder/kept.txt', 'mine\n');
  await temp.write('unrelated.txt', 'mine\n');
  return temp;
}

final _lost = ['build/out.log', 'folder/kept.txt', 'notes.txt', Platform.isWindows ? 'ReadMe.MD' : 'readme.md']..sort();

void main() {
  test('Merge again after a restart keeps the resolved conflicts until told to start over', () async {
    final temp = await _conflicting();
    final (backend, first) = await _open(temp);
    final path = (await first.conflicts.merge('main', 'feature')).conflict!.path;
    final a = File('$path/a.txt')..writeAsStringSync('resolved by hand\n');
    expect(await first.conflicts.addFile('a.txt'), isNull);

    // the app was closed: a new session knows nothing of the merge
    final again = Session()..backend = backend;
    final asked = (await again.conflicts.merge('main', 'feature')).waiting!;
    expect(a.readAsStringSync(), 'resolved by hand\n');
    expect([asked.resolved, asked.unresolved, asked.canGoOn], [['a.txt'], ['b.txt'], true]);

    expect(await again.conflicts.goOn('main', 'feature', asked), isNull);
    expect(again.conflicts.current!.unresolved, ['b.txt']);
    expect(again.conflicts.current!.file, 'b.txt');

    // b.txt is resolved while the question is open: the answer is not about this any more
    File('$path/b.txt').writeAsStringSync('also resolved\n');
    expect(await again.conflicts.addFile('b.txt'), isNull);
    final now = (await again.conflicts.merge('main', 'feature', over: asked)).waiting!;
    expect(now.resolved, ['a.txt', 'b.txt']);
    expect(a.readAsStringSync(), 'resolved by hand\n');

    // base moved: it cannot be gone on with, and is still not thrown away unasked
    await _commit(temp, {'c.txt': 'c\n'});
    expect((await backend.mergeWaiting('main', 'feature'))!.canGoOn, isFalse);

    // committed in its folder (a refused finish keeps it so): still waiting
    await temp.git(['-C', path, 'commit', '-q', '-m', 'merged']);
    final kept = (await again.conflicts.merge('main', 'feature')).waiting!;
    expect(kept.resolved, ['a.txt', 'b.txt']);

    // starting over shows the conflicts fresh: git's rerere (on since the merge commit) replayed the
    // fixes and made the start fail
    final fresh = await again.conflicts.merge('main', 'feature', over: kept);
    expect(fresh.error, isNull);
    expect(fresh.conflict!.files, ['a.txt', 'b.txt']);
    // both files get their markers back, in the zdiff3 style a first start shows (with the base)
    for (final f in ['a.txt', 'b.txt']) {
      expect(File('$path/$f').readAsStringSync(), allOf(contains('<<<<<<<'), contains('|||||||')), reason: f);
    }
  }, timeout: const Timeout(Duration(seconds: 30))); // about 9 s of git calls alone

  test('Ignore and untrack drops a staged version only when asked about it', () async {
    final temp = await TempRepo.make();
    await _commit(temp, {'a.txt': 'committed\n', 'gone.txt': 'committed\n', 'plain.txt': 'committed\n'});
    for (final f in ['a.txt', 'gone.txt', 'new.txt']) {
      await temp.write(f, 'staged\n');
      await temp.git(['add', f]);
    }
    await temp.write('a.txt', 'on disk\n');
    await temp.write('new.txt', 'on disk\n');
    File('${temp.path}/gone.txt').deleteSync();
    await temp.write('plain.txt', 'only on disk\n');
    final state = AddIgnoreState((await _open(temp)).$2);
    addTearDown(state.dispose);
    await until(() => state.visible.isNotEmpty);
    state.selectAll();
    const rules = IgnoreFileRef.gitignore('.gitignore');

    final refused = await state.ignoreAndUntrackSelected(rules);
    expect(refused.error, contains('Nothing ignored'));
    expect((await temp.git(['show', ':a.txt'])).stdout, 'staged\n');
    expect(File('${temp.path}/.gitignore').readAsStringSync(), 'build/\n');

    final asked = await state.untrackTarget();
    expect(asked.staged.keys.toList()..sort(), ['a.txt', 'gone.txt', 'new.txt']);

    // staged again while the question is open
    await temp.git(['add', 'a.txt']);
    await temp.write('a.txt', 'on disk, later\n');
    expect((await state.ignoreAndUntrackSelected(rules, asked)).error, contains('a.txt'));
    expect((await temp.git(['show', ':a.txt'])).stdout, 'on disk\n');

    state.selectAll();
    expect((await state.ignoreAndUntrackSelected(rules, await state.untrackTarget())).error, isNull);
    expect((await temp.git(['ls-files', 'a.txt', 'new.txt', 'plain.txt'])).stdout, '');
    expect(File('${temp.path}/a.txt').readAsStringSync(), 'on disk, later\n');
  });

  test('the checkout question knows the untracked files a discard overwrites or removes', () async {
    final temp = await _overwriting();
    final session = (await _open(temp)).$2;

    final shown = await overwritesOf(session, 'refs/heads/other');
    expect(shown.all!.toList()..sort(), _lost);
    expect(shown.ignored, ['build/out.log'], reason: 'the others are untracked: git itself refuses to take them');

    // a file that appears while the question is open stops the discard
    Future<String?> after(Overwrites seen, CheckoutHow? how) => unshownOverwrites(session, 'refs/heads/other', seen, how);
    expect(await after(shown, CheckoutHow.force), isNull);
    expect(await after(Overwrites(shown.all!.sublist(1)), CheckoutHow.force), contains(shown.all!.first));
    expect(await after(Overwrites(shown.all), CheckoutHow.stash), contains('build/out.log'));
  });

  test('the Neovim backend answers both like the local one; an older relay never says "nothing"', () async {
    final temp = await _overwriting();
    await temp.git(['checkout', '-q', '--', 'a.txt']);
    final nvim = await TestNvim.start(cwd: temp.dir);
    final remote = await NvimBackend.connect('127.0.0.1', nvim.port);
    addTearDown(remote.close);
    final mergeTemp = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_merge_')).path;
    await remote.rpc.lua('vim.env.TEMP = ...', [mergeTemp]);

    expect((await remote.checkoutOverwrites('refs/heads/other'))!.toList()..sort(), _lost);

    await temp.git(['checkout', '-q', '-b', 'feature']);
    await _commit(temp, {'a.txt': 'theirs\n'});
    await temp.git(['checkout', '-q', 'main']);
    await _commit(temp, {'a.txt': 'ours\n'});
    expect(await remote.mergeWaiting('main', 'feature'), isNull);
    final path = (await remote.mergeStart('main', 'feature')).path;
    final there = (await remote.mergeWaiting('main', 'feature'))!;
    expect([there.path, there.unresolved, there.resolved, there.canGoOn], [path, ['a.txt'], <String>[], true]);
    expect(await remote.mergeWork(path), isEmpty);
    File('$path/a.txt').writeAsStringSync('resolved\n');
    await remote.mergeAdd(path, 'a.txt');
    expect((await remote.mergeWaiting('main', 'feature'))!.resolved, ['a.txt']);
    expect(await remote.mergeWork(path), ['a.txt']);
    await remote.mergeAbort(path);

    await remote.rpc.lua("local m = require('nvimos.merge'); m.waiting, m.work = nil, nil; "
        "require('nvimos.git').checkout_overwrites = nil");
    expect(await remote.mergeWork(path), isNull);
    expect((await remote.mergeWaiting('main', 'feature'))!.unknown, isTrue);
    expect(await remote.checkoutOverwrites('refs/heads/other'), isNull);
  });
}
