@Tags(['integration'])
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/state/changes.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/state/status_store.dart';

import 'session_test.dart' show until;
import 'support/nvim.dart';

Map<String, Object?> row(String path) => {'path': path, 'index': ' ', 'worktree': 'M', 'unstaged': true};

/// A backend whose status calls wait until the test answers them, in any order.
class _Answers implements RepoBackend {
  final _asked = <Completer<Status>>[];

  void answer(int i, String path) => _asked[i].complete(Status({'branch': 'main', 'files': [row(path)]}));

  @override
  Future<Status> status() => (_asked..add(Completer())).last.future;

  @override
  Future<Branches> branches() async => Branches({'current': 'main', 'branches': <Object?>[]});

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('predict and undo', () {
    late Session s;
    late StatusStore store;

    setUp(() {
      s = Session();
      store = s.store;
      store.status = Status({
        'branch': 'main',
        'files': [row('a.txt'), row('b.txt')],
      });
    });
    tearDown(() => s.dispose());

    test('a prediction shows at once and undo puts back only the rows it changed', () {
      final undo = store.predict((files) => [for (final f in files) f.path == 'a.txt' ? f.moved(toStaged: true) : f]);
      expect(store.status!.files.first.staged, isTrue);

      // a later action changed b.txt meanwhile; undoing the first one must not touch it
      store.status = store.status!.withFiles([store.status!.files.first, store.status!.files.last.moved(toStaged: true)]);
      store.undo(undo);
      expect(store.status!.files.first.staged, isFalse);
      expect(store.status!.files.last.staged, isTrue);
    });

    test('a prediction that drops rows gets them back', () {
      final undo = store.predict((_) => []);
      expect(store.status!.files, isEmpty);
      store.undo(undo);
      expect(store.status!.files.map((f) => f.path), unorderedEquals(['a.txt', 'b.txt']));
    });

    test('a prediction that changes nothing has nothing to undo', () {
      expect(store.predict((files) => files), isNull);
    });
  });

  group('overlapping reloads', () {
    late Session s;
    late StatusStore store;
    late _Answers git;

    setUp(() {
      s = Session()..backend = (git = _Answers());
      store = s.store;
    });
    tearDown(() => s.dispose());

    List<String> shown() => [for (final f in store.status?.files ?? const <StatusFile>[]) f.path];

    // TASK-251: on a large folder each `git status` takes seconds; overlapping ones stacked up.
    test('reloads don\'t overlap: a burst during one gives one more run, after it', () async {
      final first = store.refresh();
      final burst = [store.refresh(), store.refresh(), store.refresh()];
      await Future<void>.delayed(Duration.zero);
      expect(git._asked, hasLength(1), reason: 'the burst waits for the running reload');
      git.answer(0, 'first.txt');
      await until(() => git._asked.length == 2);
      expect(shown(), ['first.txt'], reason: 'the first answer shows when it comes');
      git.answer(1, 'second.txt');
      await first;
      await Future.wait(burst);
      expect(shown(), ['second.txt'], reason: 'every caller ends with an answer given after its call');
      expect(git._asked, hasLength(2), reason: 'a burst of three is one more run, not three');
    });

    test('a reload asked after the runs ended starts a new one', () async {
      final first = store.refresh();
      git.answer(0, 'first.txt');
      await first;
      final second = store.refresh();
      git.answer(1, 'second.txt');
      await second;
      expect(shown(), ['second.txt']);
      expect(git._asked, hasLength(2));
    });

    test('a reload that began before an action shows nothing', () async {
      final first = store.refresh();
      store.hold();
      store.pending--; // the action is done before git answers the old read
      git.answer(0, 'first.txt');
      await first;
      expect(store.status, isNull);
    });
  });

  // TASK-272: Neovim + shared StatusStore; flakes under file concurrency > 1. retry softens CI;
  // a red run alone (`flutter test --concurrency=1 test/status_store_test.dart`) is a real fail.
  // Timeout 30s: the default 11s is too tight once Neovim + two ChangesStates + queue race.
  test('two mode states over one store see the same rows after an action', () async {
    final repo = await makeRepo();
    await File('${repo.path}/a.txt').writeAsString('changed\n');
    final nvim = await TestNvim.start(cwd: repo);
    await nvim.connect().then((r) => r.close());
    final s = Session(port: nvim.port);
    addTearDown(s.dispose);
    addTearDown(s.disconnect); // runs first: the connection closes before Neovim is stopped
    await s.connect();
    final one = ChangesState(s), two = ChangesState(s);
    addTearDown(one.dispose);
    addTearDown(two.dispose);
    await until(() => one.unstaged.length == 1 && two.unstaged.length == 1);
    expect(identical(one.store, two.store), isTrue);

    final first = one.moveFile('a.txt', staged: false);
    expect(two.staged.map((f) => f.path), ['a.txt'], reason: 'the other state sees the move at once');
    expect(s.actions.busy, isTrue);
    expect(await first, isNull);
    expect(s.actions.busy, isFalse);
    expect(two.staged.map((f) => f.path), ['a.txt']);
    expect(one.unstaged, isEmpty);

    // the queue runs actions one after the other
    final order = <String>[];
    final a = s.actions.run('unstage', (b) async {
      order.add('unstage start');
      await b.unstage('a.txt');
      order.add('unstage end');
    });
    final c = s.actions.run('stage', (b) async {
      order.add('stage start');
      await b.stage('a.txt');
      order.add('stage end');
    });
    // The relay runs one git command at a time, so no reload can make either fail: a failure shows
    // git's or the connection's own words.
    expect(((await a).error, (await c).error), (null, null));
    expect(order, ['unstage start', 'unstage end', 'stage start', 'stage end']);
  }, timeout: const Timeout(Duration(seconds: 30)), retry: 2);
}
