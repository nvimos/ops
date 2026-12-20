@Tags(['integration'])
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/git_repo.dart' show GitException;
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/local/move_lock.dart';

import 'support/nvim.dart' show makeRepo;

void main() {
  test('a move waits for the running accesses and holds back the later ones', () async {
    final lock = MoveLock();
    final log = <String>[];
    final first = Completer<void>(), second = Completer<void>(), moving = Completer<void>();
    final a = lock.access(() async {
      await first.future;
      log.add('a');
    });
    final b = lock.access(() async {
      await second.future;
      log.add('b');
    });
    final move = lock.move(() async {
      log.add('move starts');
      await moving.future;
      log.add('move ends');
    });
    final later = lock.access(() async => log.add('later'));

    second.complete();
    await b;
    expect(log, ['b']);
    first.complete();
    await a;
    await pumpEventQueue();
    expect(log, ['b', 'a', 'move starts']);
    moving.complete();
    await Future.wait([move, later]);
    expect(log, ['b', 'a', 'move starts', 'move ends', 'later']);
  });

  test('a failed access or move leaves the lock free', () async {
    final lock = MoveLock();
    await expectLater(lock.access<void>(() async => throw StateError('read')), throwsStateError);
    await expectLater(lock.move<void>(() async => throw StateError('move')), throwsStateError);
    expect(await lock.access(() async => 1), 1);
    expect(await lock.move(() async => 2), 2);
  });

  test('an access that ends as a move starts does not deadlock', () async {
    final lock = MoveLock();
    for (var i = 0; i < 500; i++) {
      final gate = Completer<void>();
      final a = lock.access(() => gate.future);
      final move = lock.move(() async {});
      gate.complete();
      await Future.wait([a, move]).timeout(const Duration(seconds: 1));
    }
  });

  test('a folder moves while the local backend reads and lists the files in it', () async {
    final repo = await makeRepo();
    final paths = [for (var i = 0; i < 40; i++) 'openspec/changes/1-first/$i.md'];
    for (final p in paths) {
      final f = File('${repo.path}/$p');
      await f.parent.create(recursive: true);
      await f.writeAsString('line\n' * 2000);
    }
    final backend = await LocalBackend.open(repo.path);
    addTearDown(backend.close);

    var from = 'openspec/changes/1-first', to = 'openspec/changes/2-moved';
    for (var i = 0; i < 20; i++) {
      final reads = [
        for (var n = 0; n < 4; n++) backend.readFiles([for (final p in paths) p.replaceFirst('openspec/changes/1-first', from)]),
      ];
      final listing = backend.listFiles(['openspec']);
      await Future<void>.delayed(Duration(milliseconds: i % 5));
      await backend.move(from, to);
      // A file read after the move is gone from its old path, not an error.
      await Future.wait<Object>([...reads, listing]);
      (from, to) = (to, from);
    }
  });

  test('a closed local backend holds no file: its folder can be deleted at once', () async {
    final repo = await makeRepo();
    final paths = [for (var i = 0; i < 40; i++) 'openspec/specs/$i/spec.md'];
    for (final p in paths) {
      final f = File('${repo.path}/$p');
      await f.parent.create(recursive: true);
      await f.writeAsString('line\n' * 2000);
    }
    for (var i = 0; i < 10; i++) {
      final backend = await LocalBackend.open(repo.path);
      // Cut off by the close, or done before it: either way nothing stays open.
      final read = backend.readFiles(paths).then<void>((_) {}, onError: (Object _) {});
      await Future<void>.delayed(Duration(milliseconds: i * 2));
      await backend.close();
      final dest = '${repo.path}/moved-$i';
      final moved = Directory('${repo.path}/openspec').renameSync(dest);
      moved.renameSync('${repo.path}/openspec');
      await read;
      await expectLater(backend.readFiles(paths), throwsA(isA<GitException>()));
    }
  });
}
