@Tags(['integration'])
@Timeout(Duration(seconds: 30))
library;

// Pull request with remote branches (ops-remote-branches, TASK-261): a remote base or head, Merge and
// Rebase only for two local sides, the fast-forward bar. Real git through the local backend.
// Single cases take about 9 s on a busy machine, close to dart_test.yaml's 11 s.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart' show CheckoutHow;
import 'package:nvimos_poc/state/pr.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/fast_forward_bar.dart';
import 'package:nvimos_poc/ui/pr_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'session_test.dart' show until;
import 'support/nvim.dart';
import 'support/remote_repo.dart';
import 'support/tooltip_semantics.dart';
import 'support/view_backend.dart';

Future<(RemoteRepo, PrState)> _open() async {
  final repo = await RemoteRepo.make();
  final s = Session();
  addTearDown(s.dispose);
  addTearDown(s.disconnect);
  await s.openFolder(repo.work.path);
  expect(s.conn, Conn.connected, reason: s.error);
  final pr = PrState(s);
  addTearDown(pr.dispose);
  await until(() => !pr.loading && pr.branches != null && pr.remotes.remotes.isNotEmpty);
  return (repo, pr);
}

/// A branch `feat` on origin with one commit by someone else, fetched into [repo].
Future<void> _remoteFeat(RemoteRepo repo) async {
  final peer = await repo.peer();
  await repo.peerPush(peer, 'feat');
  await git(repo.work, ['fetch', '-q', 'origin']);
}

Future<void> _settled(PrState pr) => until(() => !pr.loading);

void main() {
  test('two remote refs list their files and commits; Merge and Rebase stay off', () async {
    final (repo, pr) = await _open();
    await _remoteFeat(repo);
    await pr.refresh();
    // The fetch moved refs: the watcher's own refresh may take over the one awaited here.
    await until(() => !pr.loading && pr.remotes.branches.any((b) => b.full == 'origin/feat'));
    pr.pick(base: 'origin/main', head: 'origin/feat');
    await until(() => !pr.loading && pr.diff != null && pr.diff!.files.isNotEmpty);
    expect((pr.baseRemote, pr.headRemote), (true, true));
    expect(pr.diff!.files.map((f) => f.path), ['peer.txt']);
    expect(pr.commits.map((c) => c.subject), ['peer on feat']);
    expect((pr.canMerge, pr.canRebase), (false, false));
    expect(pr.integrateBlock, 'head origin/feat is a remote branch and base origin/main is a remote branch: Ops doesn\'t update it');
  });

  test('a remote head dims Merge and Rebase, naming the head; a remote base names the base', () async {
    final (repo, pr) = await _open();
    await _remoteFeat(repo);
    await git(repo.work, ['branch', 'topic']);
    await git(repo.work, ['checkout', '-q', 'topic']);
    await repo.commitHere('topic work', file: 'topic.txt');
    await git(repo.work, ['checkout', '-q', 'main']);
    await pr.refresh();

    pr.pick(base: 'main', head: 'topic');
    await until(() => !pr.loading && pr.canMerge);
    expect((pr.canMerge, pr.canRebase, pr.integrateBlock), (true, true, null));

    pr.pick(head: 'origin/feat');
    await until(() => !pr.loading && pr.diff != null && pr.diff!.files.any((f) => f.path == 'peer.txt'));
    expect((pr.canMerge, pr.canRebase), (false, false));
    expect(pr.integrateBlock, "head origin/feat is a remote branch: Ops doesn't update it");

    pr.pick(base: 'origin/main', head: 'topic');
    await until(() => !pr.loading && pr.diff != null && pr.diff!.files.any((f) => f.path == 'topic.txt'));
    expect((pr.canMerge, pr.canRebase), (false, false));
    expect(pr.integrateBlock, "base origin/main is a remote branch: Ops doesn't update it");
  });

  test('a local branch named origin/feat stays apart from the remote origin/feat', () async {
    final (repo, pr) = await _open();
    await _remoteFeat(repo);
    await git(repo.work, ['checkout', '-q', '-b', 'origin/feat']);
    await repo.commitHere('local twin', file: 'twin.txt');
    await git(repo.work, ['checkout', '-q', 'main']);
    await pr.refresh();

    pr.pick(base: 'main', head: 'origin/feat', headRemote: true);
    await until(() => !pr.loading && pr.diff?.files.any((f) => f.path == 'peer.txt') == true);
    expect(pr.diff!.files.map((f) => f.path), ['peer.txt']);

    // the branch list names the local twin by its own name; the side flag keeps the two apart
    expect(pr.branchNames, contains('origin/feat'));
    pr.pick(head: 'origin/feat', headRemote: false);
    await until(() => !pr.loading && pr.diff?.files.any((f) => f.path == 'twin.txt') == true);
    expect(pr.diff!.files.map((f) => f.path), ['twin.txt']);
    expect(pr.headRef, 'refs/heads/origin/feat');
  });

  test('the bar shows when the local side is behind, not when diverged; a closed bar returns when the upstream moves',
      () async {
    final (repo, pr) = await _open();
    await git(repo.work, ['branch', 'topic']);
    final peer = await repo.peer();
    await repo.peerPush(peer, 'main');
    await git(repo.work, ['fetch', '-q', 'origin']);
    await pr.refresh();
    pr.pick(base: 'main', head: 'topic');
    await until(() => !pr.loading && pr.fastForwards.isNotEmpty);

    final offer = pr.fastForwards.single;
    expect((offer.branch, offer.upstream, offer.behind), ('main', 'origin/main', 1));

    pr.closeFastForward(offer);
    expect(pr.fastForwards, isEmpty);
    await pr.refresh();
    expect(pr.fastForwards, isEmpty, reason: 'closed stays closed while the upstream stays put');

    await repo.peerPush(peer, 'main', file: 'peer2.txt');
    await git(repo.work, ['fetch', '-q', 'origin']);
    await pr.refresh();
    await until(() => !pr.loading && pr.fastForwards.isNotEmpty);
    expect(pr.fastForwards.single.behind, 2);

    await repo.commitHere('mine'); // ahead 1, behind 2: diverged
    await pr.refresh();
    await until(() => !pr.loading && pr.fastForwards.isEmpty);
    expect(pr.fastForwards, isEmpty);
  });

  test('base and head on the same branch behind mention it once', () async {
    final (repo, pr) = await _open();
    final peer = await repo.peer();
    await repo.peerPush(peer, 'main');
    await git(repo.work, ['fetch', '-q', 'origin']);
    await pr.refresh();
    pr.pick(base: 'main', head: 'main');
    await _settled(pr);

    final offers = pr.fastForwards;
    expect(offers.map((o) => o.branch), ['main']);
    expect((offers.single.upstream, offers.single.behind), ('origin/main', 1));
  });

  test('Fast-forward moves the checked-out base and the bar goes; another branch moves too', () async {
    final (repo, pr) = await _open();
    await git(repo.work, ['branch', 'topic', 'main']);
    await git(repo.work, ['branch', '--set-upstream-to=origin/main', 'topic']);
    final peer = await repo.peer();
    await repo.peerPush(peer, 'main');
    await git(repo.work, ['fetch', '-q', 'origin']);
    await pr.refresh();
    pr.pick(base: 'main', head: 'topic');
    await _settled(pr);
    expect(pr.fastForwards.map((o) => o.branch), ['main', 'topic']);

    final running = pr.fastForward('topic');
    expect(pr.fastForwards.map((o) => o.branch), ['main'], reason: 'the bar goes at once');
    expect(await running, isNull);
    expect((await git(repo.work, ['rev-parse', 'topic'])).trim(), (await git(repo.work, ['rev-parse', 'origin/main'])).trim());

    expect(await pr.fastForward('main'), isNull);
    expect((await git(repo.work, ['rev-parse', 'main'])).trim(), (await git(repo.work, ['rev-parse', 'origin/main'])).trim());
    await _settled(pr);
    expect(pr.fastForwards, isEmpty);
  });

  test('a dirty checked-out base refuses the fast-forward and keeps the bar', () async {
    final (repo, pr) = await _open();
    await git(repo.work, ['branch', 'topic']);
    final peer = await repo.peer();
    await repo.peerPush(peer, 'main');
    await git(repo.work, ['fetch', '-q', 'origin']);
    await File('${repo.work.path}/a.txt').writeAsString('edited\n');
    await pr.refresh();
    pr.pick(base: 'main', head: 'topic');
    await _settled(pr);

    expect(await pr.fastForward('main'), contains('commit or discard your changes'));
    await _settled(pr);
    expect(pr.fastForwards, hasLength(1));

    // what the modal lists: the checked-out base's changed file; another branch has none
    expect((await pr.fastForwardBlockers('main')).map((f) => f.path), ['a.txt']);
    expect(await pr.fastForwardBlockers('topic'), isEmpty);
    // Stash and fast-forward: main moves, and the edit comes back on top (as the relay does)
    expect(await pr.fastForward('main', how: CheckoutHow.stash), isNull);
    await until(() => !pr.loading && pr.fastForwards.isEmpty);
    expect(await File('${repo.work.path}/a.txt').readAsString(), 'edited\n');
    expect((await git(repo.work, ['stash', 'list'])).trim(), isEmpty);
  });

  testWidgets('the view dims Merge and Rebase for a remote head and says why; the bar fast-forwards', (t) async {
    final backend = _RemoteView();
    final s = Session()
      ..backend = backend
      ..repo = RepoInfo({'cwd': '/webshop', 'root': '/webshop', 'head': 'main'});
    final pr = PrState(s);
    addTearDown(s.dispose);
    addTearDown(pr.dispose);
    await t.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: Scaffold(body: PrView(state: pr)))));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('main is 3 behind origin/main'), findsOneWidget);
    expect(find.text('invoices is 1 behind origin/invoices'), findsNothing, reason: 'invoices is diverged');

    pr.pick(head: 'origin/invoices');
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    final merge = t.widget<TextButton>(find.ancestor(of: find.text('merge'), matching: find.byType(TextButton)));
    final rebase = t.widget<TextButton>(find.ancestor(of: find.text('rebase'), matching: find.byType(TextButton)));
    expect((merge.onPressed, rebase.onPressed), (null, null));
    expect(find.byTooltip("head origin/invoices is a remote branch: Ops doesn't update it"), findsNWidgets(2));
    await expectTooltipsInSemantics(t);

    await t.tap(find.text('Fast-forward'));
    await t.pump();
    expect(find.byType(FastForwardBar), findsNothing, reason: 'optimistic: the bar goes at once');
    // main is checked out with changed files: the modal asks first, worded for a fast-forward
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('Fast-forward main?'), findsOneWidget);
    expect(backend.forwarded, isEmpty);
    await t.tap(find.text('Stash and fast-forward'));
    backend.release.complete();
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(backend.forwarded, ['main stash']);
  });

  testWidgets('the view draws base and head on the same behind branch with one fast-forward bar', (t) async {
    final backend = _RemoteView();
    final s = Session()
      ..backend = backend
      ..repo = RepoInfo({'cwd': '/webshop', 'root': '/webshop', 'head': 'main'});
    final pr = PrState(s);
    addTearDown(s.dispose);
    addTearDown(pr.dispose);
    await t.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    pr.pick(base: 'main', head: 'main');
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: Scaffold(body: PrView(state: pr)))));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(pr.fastForwards.map((o) => o.branch), ['main']);
    expect(find.byType(FastForwardBar), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('the fast-forward modal: Cancel moves nothing and brings the bar back', (t) async {
    final backend = _RemoteView();
    final s = Session()
      ..backend = backend
      ..repo = RepoInfo({'cwd': '/webshop', 'root': '/webshop', 'head': 'main'});
    final pr = PrState(s);
    addTearDown(s.dispose);
    addTearDown(pr.dispose);
    await t.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: Scaffold(body: PrView(state: pr)))));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    await t.tap(find.text('Fast-forward'));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    await t.tap(find.text('Cancel'));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(backend.forwarded, isEmpty);
    expect(find.byType(FastForwardBar), findsOneWidget);
  });
}

/// The made-up webshop with remotes: `main` 3 behind `origin/main`, `invoices` diverged.
class _RemoteView extends ViewBackend {
  final forwarded = <String>[];
  final release = Completer<void>();

  @override
  Future<RemoteBranches> remoteBranches() async => RemoteBranches({
    'remotes': [
      {'name': 'origin', 'url': 'x'},
    ],
    'branches': [
      {'remote': 'origin', 'name': 'main', 'sha': 'o1', 'date': 0, 'subject': 's'},
      {'remote': 'origin', 'name': 'invoices', 'sha': 'o2', 'date': 0, 'subject': 's'},
    ],
    'upstream': {'main': 'origin/main', 'invoices': 'origin/invoices'},
    'track': {'main': '[behind 3]', 'invoices': '[ahead 1, behind 1]'},
  });

  @override
  Future<String?> fastForward(String branch, {CheckoutHow? how}) async {
    forwarded.add(how == null ? branch : '$branch ${how.name}');
    await release.future;
    return null;
  }
}
