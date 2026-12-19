import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/state/changes.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/state/settings.dart';
import 'package:nvimos_poc/ui/active_dir_header.dart';
import 'package:nvimos_poc/ui/remote_pick_dialog.dart';
import 'package:nvimos_poc/ui/settings_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'session_test.dart' show until;
import 'support/nvim.dart';
import 'support/remote_repo.dart';
import 'support/tooltip_semantics.dart';

/// A work repository with a peer's `fix-login` on origin (fetched), opened locally.
Future<({RemoteRepo repo, Session session, ChangesState st, RemoteBranch fix})> open() async {
  final repo = await RemoteRepo.make();
  final peer = await repo.peer();
  await repo.peerPush(peer, 'fix-login');
  await git(repo.work, ['fetch', '-q', 'origin']);
  final s = Session();
  addTearDown(s.dispose);
  addTearDown(s.disconnect);
  await s.openFolder(repo.path);
  expect(s.conn, Conn.connected, reason: s.error);
  final st = ChangesState(s);
  addTearDown(st.dispose);
  await until(() => st.branches != null && st.remotes.branches.isNotEmpty);
  final fix = st.remotes.branches.firstWhere((b) => b.full == 'origin/fix-login');
  return (repo: repo, session: s, st: st, fix: fix);
}

Future<String> head(Directory d) async => (await git(d, ['rev-parse', 'HEAD'])).trim();

void main() {
  test('Detach: the commit is checked out, no branch is current, the header says where', () async {
    final m = await open();
    expect(m.st.remoteChoice!.track, isFalse, reason: 'Detach is the default');

    final sw = m.st.detachTo(m.fix);
    expect(m.session.detachedAt.value, 'origin/fix-login', reason: 'at once, before git answers');
    expect(m.session.switchingTo.value, isNull, reason: 'no switch in flight, no "..." for 15 s');
    expect(await sw, isNull);

    expect(await head(m.repo.work), m.fix.sha);
    await until(() => m.st.branches?.current == null);
    expect(ActiveDirHeader.branchLabel(null, m.session.switchingTo.value, detachedAt: m.session.detachedAt.value),
        'detached at origin/fix-login');

    // a branch is the head again: the detached mark goes
    expect(await m.st.switchBranch('main'), isNull);
    expect(m.session.detachedAt.value, isNull);
    await until(() => m.session.switchingTo.value == null && m.st.branches?.current == 'main');
  });

  test('a HEAD detached outside the app: the header shows its short sha; a detach in the app goes when HEAD moves', () async {
    final m = await open();
    final first = (await git(m.repo.work, ['rev-parse', 'HEAD~0'])).trim();
    await git(m.repo.work, ['checkout', '-q', '--detach', 'HEAD']); // from a terminal
    await until(() => m.session.repo?.detached != null);
    expect(m.session.repo!.detached, first.substring(0, 8));
    expect(m.session.repo!.head, isNull);
    String? label() => ActiveDirHeader.branchLabel(m.session.repo?.head, m.session.switchingTo.value,
        detachedAt: m.session.detachedAt.value, detached: m.session.repo?.detached);
    expect(label(), 'detached at ${first.substring(0, 8)}');

    // a detach in the app names the remote branch, until a terminal moves HEAD elsewhere
    expect(await m.st.detachTo(m.fix), isNull);
    await until(() => m.session.repo?.detached == m.fix.sha.substring(0, 8));
    expect(label(), 'detached at origin/fix-login');
    await git(m.repo.work, ['checkout', '-q', '--detach', first]);
    await until(() => m.session.repo?.detached == first.substring(0, 8));
    expect(m.session.detachedAt.value, isNull);
    expect(label(), 'detached at ${first.substring(0, 8)}');

    // the relay's event: an older one sends the sha as head only; a newer one says detached too
    expect(RepoInfo({'cwd': '/r', 'head': 'abcdef12', 'detached': 'abcdef12'}).head, isNull);
    expect(RepoInfo({'cwd': '/r', 'head': 'main'}).detached, isNull);
  });

  test('Detach with changes in the way: refused until the guard says how', () async {
    final m = await open();
    await File('${m.repo.work.path}/base.txt').writeAsString('edited\n');
    await git(m.repo.work, ['add', 'base.txt']);
    await File('${m.repo.work.path}/base.txt').writeAsString('edited again\n');
    await until(() => m.st.wipedByCheckout.isNotEmpty);

    expect(await m.st.detachTo(m.fix), isNotNull);
    expect(m.session.detachedAt.value, isNull, reason: 'a refused checkout leaves no mark');
    expect(await m.st.detachTo(m.fix, how: CheckoutHow.stash), isNull);
    expect(await head(m.repo.work), m.fix.sha);
    expect(await git(m.repo.work, ['stash', 'list']), contains('nvimos: before switching'));
  });

  test('Track it: a local branch of the same name tracks the remote one', () async {
    final m = await open();
    m.session.prefs.setGlobalValue(Settings.remotePickKey, 'track');
    expect(m.st.remoteChoice!.track, isTrue);

    expect(await m.st.trackRemote(m.fix), isNull);
    expect((await git(m.repo.work, ['rev-parse', '--abbrev-ref', 'HEAD'])).trim(), 'fix-login');
    expect((await git(m.repo.work, ['config', 'branch.fix-login.remote'])).trim(), 'origin');
    expect(await head(m.repo.work), m.fix.sha);
    await until(() => m.session.switchingTo.value == null && m.st.branches?.current == 'fix-login');
  });

  test('a name that is taken is refused: a local twin, the same name on two remotes', () async {
    final m = await open();
    final main = m.st.remotes.branches.firstWhere((b) => b.full == 'origin/main');
    expect(m.st.trackClash(main), contains('already exists'));
    expect(await m.st.trackRemote(main), contains('already exists'));

    await git(m.repo.work, ['branch', '-q', 'x-copy', 'main']);
    await git(m.repo.work, ['push', '-q', 'origin', 'main:both']);
    await git(m.repo.work, ['push', '-q', 'm1', 'main:both']);
    await git(m.repo.work, ['fetch', '-q', '--all']);
    await m.st.loadRemotes();
    final both = m.st.remotes.branches.firstWhere((b) => b.full == 'origin/both');
    expect(m.st.trackClash(both), contains('m1/both'));
    expect(m.st.trackClash(both, name: 'both-origin'), isNull, reason: 'Ask names it');
    expect(m.st.trackClash(both, name: ' '), isNotNull);
    expect(await m.st.trackRemote(both, name: 'both-origin'), isNull);
    expect((await git(m.repo.work, ['rev-parse', '--abbrev-ref', 'HEAD'])).trim(), 'both-origin');
  });

  test('the fast-forward bar: shown behind the upstream, closed until it moves again, then fast-forwards', () async {
    final m = await open();
    final peer = await m.repo.peer();
    expect(m.st.fastForwardOffer, isNull, reason: 'up to date');

    await m.repo.peerPush(peer, 'main');
    await git(m.repo.work, ['fetch', '-q', 'origin']);
    await m.st.loadRemotes();
    final offer = m.st.fastForwardOffer!;
    expect((offer.branch, offer.upstream, offer.behind), ('main', 'origin/main', 1));

    m.st.closeFastForward();
    expect(m.st.fastForwardOffer, isNull);
    await m.st.loadRemotes();
    expect(m.st.fastForwardOffer, isNull, reason: 'stays closed while the upstream stands');

    await m.repo.peerPush(peer, 'main', file: 'again.txt');
    await git(m.repo.work, ['fetch', '-q', 'origin']);
    await m.st.loadRemotes();
    expect(m.st.fastForwardOffer?.behind, 2, reason: 'the upstream moved: the bar is back');

    // changes in the way: the same guard as a switch
    await File('${m.repo.work.path}/base.txt').writeAsString('edited\n');
    await git(m.repo.work, ['add', 'base.txt']); // a tracked change; untracked files never block
    await m.st.refresh();
    expect(m.st.wipedByCheckout, isNotEmpty);
    expect(await m.st.fastForward(), isNotNull);
    expect(m.st.fastForwardOffer, isNotNull);
    expect(await m.st.fastForward(how: CheckoutHow.stash), isNull);
    expect(m.st.fastForwardOffer, isNull);
    expect(await head(m.repo.work), (await git(m.repo.work, ['rev-parse', 'origin/main'])).trim());

    // the upstream changed the edited file too: the edit stays in the stash, the file gets no
    // conflict markers (verify-remote-fast-forward, 2026-12-10)
    await m.repo.peerPush(peer, 'main', file: 'clash.txt');
    await git(m.repo.work, ['fetch', '-q', 'origin']);
    await File('${m.repo.work.path}/clash.txt').writeAsString('mine\n');
    await git(m.repo.work, ['add', 'clash.txt']);
    await m.st.refresh();
    await m.st.loadRemotes();
    expect(await m.st.fastForward(how: CheckoutHow.stash), isNull, reason: 'the fast-forward worked: no error');
    expect(m.st.session.notices.current?.message, contains('clash.txt'));
    expect(m.st.session.notices.current?.failure, isFalse, reason: 'a plain note');
    expect(await head(m.repo.work), (await git(m.repo.work, ['rev-parse', 'origin/main'])).trim());
    expect(await File('${m.repo.work.path}/clash.txt').readAsString(), isNot(contains('<<<<<<<')));
    expect(await git(m.repo.work, ['stash', 'list']), contains('nvimos: before fast-forwarding'));
  }, timeout: const Timeout(Duration(seconds: 30))); // about 10 s of git on Windows

  test('a fast-forward that changed other lines of an edited file brings the edit back', () async {
    final m = await open();
    final peer = await m.repo.peer();
    const todo = 'buy milk\nwalk the dog\nfix the bike\npay rent\ncall mum\n';
    await m.repo.peerPush(peer, 'main', file: 'todo.txt', text: todo);
    await git(m.repo.work, ['pull', '-q', '--ff-only']);

    // the teammate edits the first line, I edit the last one
    await m.repo.peerPush(peer, 'main', file: 'todo.txt', text: todo.replaceFirst('buy milk', 'buy oat milk'));
    await git(m.repo.work, ['fetch', '-q', 'origin']);
    await File('${m.repo.work.path}/todo.txt').writeAsString(todo.replaceFirst('call mum', 'call mum and dad'));
    await m.st.refresh();
    await m.st.loadRemotes();
    expect(await m.st.fastForward(how: CheckoutHow.stash), isNull);
    expect(m.st.session.notices.current, isNull, reason: 'nothing to say');
    expect(await File('${m.repo.work.path}/todo.txt').readAsString(),
        todo.replaceFirst('buy milk', 'buy oat milk').replaceFirst('call mum', 'call mum and dad'));
    expect(await git(m.repo.work, ['stash', 'list']), isNot(contains('nvimos: before fast-forwarding')));
  }, timeout: const Timeout(Duration(seconds: 30)));

  group('settings:', () {
    ({Session s, SettingsState st}) settings() {
      final s = Session(prefs: Prefs.memory());
      addTearDown(s.dispose);
      final st = SettingsState(s);
      addTearDown(st.dispose);
      s.repo = RepoInfo({'cwd': '/a', 'root': '/a'});
      return (s: s, st: st);
    }

    test('a global value, an own value per repository, unticking drops it', () {
      final m = settings();
      expect((m.st.remotePick, m.st.fetchRemotes, m.st.remotePickOwn), (RemotePick.detach, true, false));

      m.st.setRemotePick(RemotePick.track);
      expect(m.s.remotePick, RemotePick.track);
      m.st.setRemotePickOwn(true);
      m.st.setRemotePick(RemotePick.ask);
      expect(m.st.remotePickOwn, isTrue);

      m.s.repo = RepoInfo({'cwd': '/b', 'root': '/b'});
      expect((m.st.remotePick, m.st.remotePickOwn), (RemotePick.track, false), reason: 'another repository: global');

      m.s.repo = RepoInfo({'cwd': '/a', 'root': '/a'});
      expect(m.st.remotePick, RemotePick.ask);
      m.st.setRemotePickOwn(false);
      expect(m.st.remotePick, RemotePick.track);

      m.st.setFetchRemotes(false);
      expect(m.s.fetchRemotes, isFalse);
      m.st.setFetchRemotesOwn(true);
      m.st.setFetchRemotes(true);
      expect((m.st.fetchRemotes, m.st.fetchRemotesOwn), (true, true));
      m.s.repo = RepoInfo({'cwd': '/b', 'root': '/b'});
      expect(m.st.fetchRemotes, isFalse);
    });

    test('Track it for one repository only: there it tracks, another repository still detaches', () async {
      final a = await RemoteRepo.make();
      final b = await RemoteRepo.make();
      final peer = await a.peer();
      await a.peerPush(peer, 'fix-login');
      await git(a.work, ['fetch', '-q', 'origin']);
      final prefs = Prefs.memory();
      final sa = Session(prefs: prefs);
      final sb = Session(prefs: prefs);
      addTearDown(sa.dispose);
      addTearDown(sa.disconnect);
      addTearDown(sb.dispose);
      addTearDown(sb.disconnect);

      // Repository A gets its own Track it and makes a local branch tracking the remote one.
      await sa.openFolder(a.path);
      expect(sa.conn, Conn.connected, reason: sa.error);
      final sta = ChangesState(sa);
      addTearDown(sta.dispose);
      await until(() => sta.branches != null && sta.remotes.branches.isNotEmpty);
      final fix = sta.remotes.branches.firstWhere((x) => x.full == 'origin/fix-login');
      final settings = SettingsState(sa);
      addTearDown(settings.dispose);
      settings.setRemotePickOwn(true);
      settings.setRemotePick(RemotePick.track);
      expect((sa.remotePick, sta.remoteChoice!.track), (RemotePick.track, true));
      expect(await sta.trackRemote(fix), isNull);
      expect((await git(a.work, ['rev-parse', '--abbrev-ref', 'HEAD'])).trim(), 'fix-login');
      expect((await git(a.work, ['config', 'branch.fix-login.remote'])).trim(), 'origin');

      // Another repository shares the prefs but has no own value: the global Detach still applies.
      await sb.openFolder(b.path);
      expect(sb.conn, Conn.connected, reason: sb.error);
      final stb = ChangesState(sb);
      addTearDown(stb.dispose);
      await until(() => stb.branches != null && stb.remotes.branches.isNotEmpty);
      final mac = stb.remotes.branches.firstWhere((x) => x.full == 'm1/mac-run/main');
      expect((sb.remotePick, stb.remoteChoice!.track), (RemotePick.detach, false));
      expect(await stb.detachTo(mac), isNull);
      expect((await git(b.work, ['branch', '--show-current'])).trim(), '');
      expect((await git(b.work, ['branch', '--list', 'mac-run/main'])).trim(), '');
      expect(await head(b.work), mac.sha);
    }, timeout: const Timeout(Duration(seconds: 30)));

    testWidgets('the Git tab: both entries say remote, the box is one tap target', (t) async {
      final m = settings();
      m.st.setTab(SettingsTab.git);
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SettingsView(state: m.st))));
      expect(find.textContaining('REMOTE'), findsNWidgets(2));
      expect(find.text('for this repository only'), findsNWidgets(2));

      await t.tap(find.text('Track it'));
      await t.pump();
      expect(m.st.remotePick, RemotePick.track);
      await t.tap(find.text('for this repository only').first);
      await t.pump();
      expect(m.st.remotePickOwn, isTrue);
      await t.tap(find.text('Ask'));
      await t.pump();
      expect(m.s.prefs.scopedText(Settings.remotePickKey, repo: '/a'), 'ask');
      expect(m.s.prefs.scopedText(Settings.remotePickKey), 'track');
      await expectTooltipsInSemantics(t);
    });
  });

  group('Ask dialog:', () {
    final branch = RemoteBranch({'remote': 'origin', 'name': 'fix-login', 'sha': 'abc1234'});

    Future<void> show(WidgetTester t, void Function(RemoteChoice?) done) async {
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => done(
                await askRemoteCheckout(context, branch: branch, clash: (n) => n == 'main' ? 'A local branch main already exists' : null),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
    }

    testWidgets('the name is filled in; a clash shows under the field and blocks Track it', (t) async {
      RemoteChoice? got;
      var closed = false;
      await show(t, (c) {
        got = c;
        closed = true;
      });
      expect(find.widgetWithText(TextField, 'fix-login'), findsOneWidget);

      await t.enterText(find.byType(TextField), 'main');
      await t.pump();
      expect(find.text('A local branch main already exists'), findsOneWidget);
      expect(t.widget<TextButton>(find.widgetWithText(TextButton, 'Track it')).onPressed, isNull);

      await t.enterText(find.byType(TextField), 'login-fix');
      await t.pump();
      await t.tap(find.text('Track it'));
      await t.pumpAndSettle();
      expect((closed, got!.track, got!.name), (true, true, 'login-fix'));
    });

    testWidgets('Detach and Cancel', (t) async {
      RemoteChoice? got;
      var closed = false;
      await show(t, (c) {
        got = c;
        closed = true;
      });
      await t.tap(find.text('Detach'));
      await t.pumpAndSettle();
      expect((closed, got!.track), (true, false));

      closed = false;
      await show(t, (c) {
        got = c;
        closed = true;
      });
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect((closed, got), (true, null));
    });
  });
}
