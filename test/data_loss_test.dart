// Actions that threw work away without a word: they ask first, or show what goes.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/state/session.dart';

import 'support/local_temp_repo.dart';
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

    expect((await again.conflicts.merge('main', 'feature', over: kept)).conflict, isNotNull);
    expect(a.readAsStringSync(), contains('<<<<<<<'));
  });
}
