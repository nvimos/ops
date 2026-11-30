import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/workspace.dart';

/// An empty planning folder whose reads wait until the test lets them through, so a test decides
/// when each full load finishes.
class HeldReads implements RepoBackend {
  /// One per full load that started, in order.
  final reads = <Completer<void>>[];

  @override
  Future<List<FileEntry>> listFiles(List<String> dirs) async => [];
  @override
  Future<List<FileText>> readFiles(List<String> paths) async {
    final held = Completer<void>();
    reads.add(held);
    await held.future;
    return [];
  }

  @override
  Future<Branches> branches() async => Branches({'current': 'main', 'branches': []});
  @override
  Future<Tracking> tracking() async => throw UnimplementedError();
  @override
  Stream<PlanningChange> get planningChanges => const Stream.empty();
  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Let every future that can run, run.
Future<void> settle() => Future<void>.delayed(Duration.zero);

/// A workspace whose first load is held, on a [HeldReads] backend.
Future<(Session, HeldReads, Workspace)> open() async {
  final b = HeldReads();
  final s = Session()..backend = b;
  addTearDown(s.dispose);
  final ws = Workspace(s);
  await settle();
  expect(b.reads, hasLength(1));
  expect(ws.loading, isTrue);
  return (s, b, ws);
}

/// Call load() and note when it completes, as [name] in [done].
void call(Workspace ws, String name, List<String> done) => unawaited(ws.load().then((_) => done.add(name)));

Future<void> finish(HeldReads b, int load) async {
  b.reads[load].complete();
  await settle();
}

void main() {
  test('a caller is released by the first load that started after its call, in a stream of calls', () async {
    final (_, b, ws) = await open();
    addTearDown(ws.dispose);
    final done = <String>[];

    call(ws, 'a', done);
    call(ws, 'b', done);
    await finish(b, 0); // the load that ran at the call doesn't count
    expect(done, isEmpty);
    expect(b.reads, hasLength(2));

    call(ws, 'c', done);
    await finish(b, 1);
    expect(done, ['a', 'b']);
    expect(ws.loading, isTrue); // the next one runs already

    call(ws, 'd', done);
    await finish(b, 2);
    expect(done, ['a', 'b', 'c']);

    await finish(b, 3);
    expect(done, ['a', 'b', 'c', 'd']);
    expect(b.reads, hasLength(4));
    expect(ws.loading, isFalse);
  });

  test('a queued load that finds no backend releases its caller', () async {
    final (s, b, ws) = await open();
    addTearDown(ws.dispose);
    final done = <String>[];

    call(ws, 'a', done);
    s.backend = null;
    await finish(b, 0);

    expect(done, ['a']);
    expect(b.reads, hasLength(1));
    expect(ws.loading, isFalse);

    // The next backend loads as usual.
    s.backend = b;
    call(ws, 'b', done);
    await settle();
    await finish(b, 1);
    expect(done, ['a', 'b']);
  });

  test('dispose releases the callers of the running queued load and of the one behind it', () async {
    final (_, b, ws) = await open();
    final done = <String>[];

    call(ws, 'a', done);
    await finish(b, 0);
    call(ws, 'b', done); // 'a' runs now, 'b' waits behind it
    ws.dispose();
    await settle();
    expect(done, ['a', 'b']);

    await finish(b, 1); // the read that was under way ends quietly
    call(ws, 'c', done);
    await settle();
    expect(done, ['a', 'b', 'c']);
    expect(b.reads, hasLength(2));
  });
}
