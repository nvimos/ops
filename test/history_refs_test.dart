@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/state/history.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';

import 'support/nvim.dart';
import 'support/remote_repo.dart';
import 'support/temp_dirs.dart';

/// History's ref filter over real git: a work repo with `origin` and `m1`, where `m1/mac-run/main`
/// is one commit ahead of `origin/main` and local `main` has a commit of its own.
void main() {
  late RemoteRepo repo;
  late HistoryState st;
  late Session session;

  Future<void> open({Prefs? prefs}) async {
    repo = await RemoteRepo.make();
    await repo.commitHere('mac work');
    await git(repo.work, ['push', '-q', 'm1', 'main:mac-run/main']);
    await git(repo.work, ['fetch', '-q', 'm1']);
    await git(repo.work, ['reset', '-q', '--hard', 'origin/main']);
    await repo.commitHere('local only');
    final backend = await LocalBackend.open(repo.path);
    addTearDown(backend.close);
    session = Session(prefs: prefs ?? Prefs.memory())..backend = backend;
    session.repo = RepoInfo({'cwd': repo.path, 'root': repo.path});
    st = HistoryState(session);
    addTearDown(() {
      st.dispose();
      session.dispose();
    });
  }

  Set<String> subjects() => {for (final r in st.shown!.rows) r.commit.subject};

  test('no ticks: the default recipe, the local branches and origin/main', () async {
    await open();
    await st.refresh();
    expect(st.refsApplied, isFalse);
    expect(subjects(), containsAll(['local only', 'first']));
    expect(subjects(), isNot(contains('mac work')));
  });

  test('two ticks draw only those lines, and where they part', () async {
    await open();
    st.setTicks({'origin/main', 'm1/mac-run/main'});
    await st.refresh();
    expect(st.refsApplied, isTrue);
    expect(subjects(), {'mac work', 'first'});
    expect(st.ticks, ['m1/mac-run/main', 'origin/main']);
  });

  test('a local branch named like a remote one: listed by its name, ticked apart as heads/<name>', () async {
    await open();
    // A local `m1/mac-run/main` at the first commit, beside the remote one a commit ahead.
    await git(repo.work, ['branch', 'm1/mac-run/main', 'origin/main']);
    final br = await session.backend!.branches();
    expect(br.list.map((b) => b.name), contains('m1/mac-run/main'));
    expect(br.list.map((b) => b.name), isNot(contains('heads/m1/mac-run/main')));

    st.setTicks({'m1/mac-run/main'}); // the remote one
    await st.refresh();
    expect(subjects(), contains('mac work'));

    st.setTicks({'heads/m1/mac-run/main'}); // the local one
    await st.refresh();
    expect(st.refsApplied, isTrue);
    expect(subjects(), {'first'});
  });

  test('a ticked ref that is missing falls back, keeps its tick, and draws again when it returns', () async {
    await open();
    st.setTicks({'origin/gone'});
    await st.refresh();
    expect(st.refsApplied, isFalse);
    expect(st.shown!.rows, isNotEmpty);
    expect(subjects(), containsAll(['local only', 'first']));
    expect(st.ticks, ['origin/gone']);

    await git(repo.work, ['push', '-q', 'origin', 'main:gone']);
    await git(repo.work, ['fetch', '-q', 'origin']);
    await st.refresh();
    expect(st.refsApplied, isTrue);
    expect(subjects(), {'local only', 'first'});

    await git(repo.work, ['push', '-q', 'origin', ':gone']);
    await git(repo.work, ['fetch', '-q', '--prune', 'origin']);
    await st.refresh();
    expect(st.refsApplied, isFalse);
    expect(st.ticks, ['origin/gone']);
  });

  test('clearing the ticks is the default recipe again', () async {
    await open();
    st.setTicks({'m1/mac-run/main'});
    await st.refresh();
    expect(subjects(), isNot(contains('local only')));
    st.clearTicks();
    await st.refresh();
    expect(st.ticks, isEmpty);
    expect(subjects(), contains('local only'));
  });

  group('kept per repository', () {
    setUp(() => Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_refs_')).path);
    tearDown(() => Prefs.baseOverride = null);

    HistoryState stateFor(Prefs prefs, String root) {
      final s = Session(prefs: prefs)..repo = RepoInfo({'cwd': root, 'root': root});
      addTearDown(s.dispose);
      final h = HistoryState(s);
      addTearDown(h.dispose);
      return h;
    }

    test('two repos keep their own ticks, and a restart restores them', () async {
      final prefs = Prefs.load();
      stateFor(prefs, '/one').setTicks({'main', 'origin/main'});
      stateFor(prefs, '/two').setTicks({'m1/mac-run/main'});
      expect(stateFor(prefs, '/one').ticks, ['main', 'origin/main']);
      expect(stateFor(prefs, '/two').ticks, ['m1/mac-run/main']);
      expect(stateFor(prefs, '/three').ticks, isEmpty);

      final again = Prefs.load();
      expect(stateFor(again, '/one').ticks, ['main', 'origin/main']);
      expect(stateFor(again, '/two').ticks, ['m1/mac-run/main']);
      stateFor(again, '/one').clearTicks();
      expect(stateFor(Prefs.load(), '/one').ticks, isEmpty);
      expect(stateFor(Prefs.load(), '/two').ticks, ['m1/mac-run/main']);
    });
  });
}
