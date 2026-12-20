@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/backend.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/rpc/client.dart';

import 'support/nvim.dart';
import 'support/remote_repo.dart';

// The relay's remote calls (remote_branches, fetch_start / fetch_poll, fast_forward) through
// NvimBackend, against real Neovim: a repo with a bare `origin`, a second bare remote `m1`, and a
// clone (`other`) that pushes what the repo then fetches.
void main() {
  late Directory repo, m1, other;
  late TestNvim nvim;
  late NvimBackend b;

  /// A commit in the clone, pushed to origin [branch].
  Future<void> pushFromOther(String file, {String branch = 'main'}) async {
    await File('${other.path}/$file').writeAsString('x\n');
    await git(other, ['add', '.']);
    await git(other, ['commit', '-q', '-m', 'other $file']);
    await git(other, ['push', '-q', 'origin', 'HEAD:refs/heads/$branch']);
  }

  setUp(() async {
    final fixture = await RemoteRepo.make();
    (repo, m1) = (fixture.work, fixture.m1);
    other = await fixture.peer();
    nvim = await TestNvim.start(cwd: repo);
    b = await NvimBackend.connect('127.0.0.1', nvim.port);
    b.fetchPoll = const Duration(milliseconds: 50);
  });

  tearDown(() async {
    await b.close();
  });

  test('remoteBranches: nested names whole, HEAD skipped, upstream and track', () async {
    await git(repo, ['remote', 'set-head', 'm1', 'main']);
    await pushFromOther('o1.txt');
    await b.fetch(remote: 'origin');
    final r = await b.remoteBranches();
    expect(r.remotes.map((e) => e.name), unorderedEquals(['origin', 'm1']));
    expect(r.remotes.firstWhere((e) => e.name == 'm1').url, m1.path); // as `git remote add` was given it
    expect(r.branches.map((e) => e.full), unorderedEquals(['origin/main', 'm1/main', 'm1/mac-run/main']));
    final nested = r.branches.firstWhere((e) => e.name == 'mac-run/main');
    expect(nested.remote, 'm1');
    expect(nested.subject, 'first');
    expect(r.upstream, {'main': 'origin/main'});
    expect(r.track['main']!.behind, 1);
    expect(r.track['main']!.canFastForward, isTrue);
  });

  test('track strings: even, ahead, diverged, gone', () async {
    expect((await b.remoteBranches()).track['main']!.behind, 0);
    await File('${repo.path}/l.txt').writeAsString('l\n');
    await git(repo, ['add', '.']);
    await git(repo, ['commit', '-q', '-m', 'local']);
    expect((await b.remoteBranches()).track['main']!.ahead, 1);
    await pushFromOther('o2.txt');
    await b.fetch();
    final t = (await b.remoteBranches()).track['main']!;
    expect([t.ahead, t.behind, t.canFastForward], [1, 1, false]);
    await git(repo, ['branch', 'gone', 'main']);
    await git(repo, ['push', '-q', '-u', 'origin', 'gone']);
    await git(other, ['push', '-q', 'origin', '--delete', 'gone']);
    await b.fetch();
    expect((await b.remoteBranches()).track['gone']!.gone, isTrue);
  });

  test('fetch: moved, then unmoved; one remote down is reported, all down throws', () async {
    await pushFromOther('o3.txt');
    expect((await b.fetch()).moved, isTrue);
    final again = await b.fetch();
    expect([again.moved, again.failed], [false, isEmpty]);
    await git(repo, ['remote', 'add', 'dead', '${repo.path}_missing']);
    await pushFromOther('o4.txt');
    final partial = await b.fetch();
    expect(partial.moved, isTrue);
    expect(partial.failed.keys, ['dead']);
    await expectLater(b.fetch(remote: 'dead'), throwsA(isA<StateError>()));
  });

  test('fetch refuses a repository whose own config runs a program', () async {
    await git(repo, ['config', 'core.sshCommand', 'echo hostile']);
    await pushFromOther('o5.txt');
    final err = await b.fetch().then<Object>((_) => 'no error', onError: (Object e) => e);
    expect('$err', allOf(contains('core.sshcommand'), contains('origin')));
    expect((await b.remoteBranches()).branches.where((e) => e.remote == 'origin').length, 1);
  });

  test('fastForward: another branch, the checked-out one, a dirty tree, a diverged branch', () async {
    await git(repo, ['branch', 'side']);
    await git(repo, ['push', '-q', '-u', 'origin', 'side']);
    await pushFromOther('s1.txt', branch: 'side');
    await pushFromOther('m2.txt'); // the clone is on main: this one lands on main (it has s1 too)
    await b.fetch();
    await b.fastForward('side');
    expect((await git(repo, ['rev-parse', 'side'])).trim(), (await git(repo, ['rev-parse', 'origin/side'])).trim());
    expect((await git(repo, ['rev-parse', 'main'])).trim(), isNot((await git(repo, ['rev-parse', 'origin/main'])).trim()));
    await File('${repo.path}/b.txt').writeAsString('dirty\n');
    await expectLater(b.fastForward('main'), throwsA(isA<NvimError>()));
    await git(repo, ['checkout', '-q', '--', 'b.txt']);
    await b.fastForward('main');
    expect(File('${repo.path}/s1.txt').existsSync(), isTrue);
    expect((await git(repo, ['rev-parse', 'main'])).trim(), (await git(repo, ['rev-parse', 'origin/main'])).trim());
  });

  test('fastForward: a diverged branch is refused, a changed file can be stashed', () async {
    await File('${repo.path}/l.txt').writeAsString('l\n');
    await git(repo, ['add', '.']);
    await git(repo, ['commit', '-q', '-m', 'local']);
    await pushFromOther('o6.txt');
    await b.fetch();
    final before = (await git(repo, ['rev-parse', 'main'])).trim();
    await expectLater(b.fastForward('main'), throwsA(isA<NvimError>()));
    await git(repo, ['reset', '-q', '--hard', 'origin/main~1']);
    await File('${repo.path}/b.txt').writeAsString('dirty\n');
    await b.fastForward('main', how: CheckoutHow.stash);
    expect(File('${repo.path}/o6.txt').existsSync(), isTrue);
    expect(File('${repo.path}/b.txt').readAsStringSync(), 'dirty\n');
    expect(before, isNot((await git(repo, ['rev-parse', 'main'])).trim()));
  });

  // The same two fast-forwards with my edits stashed, through the relay and through LocalBackend on
  // a twin fixture; both must say and leave the same thing.
  test('fastForward with stash: other lines come back, a clash stays stashed; the relay matches local', () async {
    const todo = 'buy milk\nwalk the dog\nfix the bike\npay rent\ncall mum\n';
    Future<(String?, String?, String, String)> run(RepoBackend be, Directory work, Directory peer) async {
      Future<void> push(String text) async {
        await File('${peer.path}/todo.txt').writeAsString(text);
        await git(peer, ['add', '.']);
        await git(peer, ['commit', '-q', '-m', 'todo']);
        await git(peer, ['push', '-q', 'origin', 'HEAD:refs/heads/main']);
        await git(work, ['fetch', '-q', 'origin']);
      }

      await push(todo);
      await git(work, ['merge', '-q', '--ff-only', 'origin/main']);
      // a teammate edits the first line, I edit the last: my edit comes back, no note
      await push(todo.replaceFirst('buy milk', 'buy oat milk'));
      await File('${work.path}/todo.txt').writeAsString(todo.replaceFirst('call mum', 'call mum and dad'));
      final clean = await be.fastForward('main', how: CheckoutHow.stash);
      final merged = await File('${work.path}/todo.txt').readAsString();
      // both edit the same line: mine stays in the stash, the file has no markers, a note says so
      await push(todo.replaceFirst('buy milk', 'buy oat milk').replaceFirst('pay rent', 'pay rent on the 1st'));
      await File('${work.path}/todo.txt').writeAsString(merged.replaceFirst('pay rent', 'pay rent today'));
      final clash = await be.fastForward('main', how: CheckoutHow.stash);
      return (clean, clash, merged, await File('${work.path}/todo.txt').readAsString());
    }

    final relay = await run(b, repo, other);
    final twin = await RemoteRepo.make();
    final lb = await LocalBackend.open(twin.work.path);
    addTearDown(lb.close);
    final local = await run(lb, twin.work, await twin.peer());

    expect(relay.$1, isNull);
    expect(relay.$3, todo.replaceFirst('buy milk', 'buy oat milk').replaceFirst('call mum', 'call mum and dad'));
    expect(relay.$2, contains('todo.txt'));
    expect(relay.$2, contains('nvimos: before fast-forwarding main'));
    expect(relay.$4, contains('pay rent on the 1st'));
    expect(relay.$4, isNot(contains('<<<<<<<')));
    expect(await git(repo, ['stash', 'list']), contains('nvimos: before fast-forwarding main'));
    expect(relay, local, reason: 'the relay and the local backend agree');
  }, timeout: const Timeout(Duration(seconds: 40)));

  // Nothing for the stash to save (a submodule's own edits; here a clean tree) makes no entry: my
  // older stash is not the one to pop (a review, 2026-12-11).
  test('fastForward with stash and nothing stashed leaves my older stash alone', () async {
    await File('${repo.path}/b.txt').writeAsString('an old idea\n');
    await git(repo, ['stash', 'push', '-q', '-m', 'my old idea']);
    await pushFromOther('o7.txt');
    await b.fetch();
    expect(await b.fastForward('main', how: CheckoutHow.stash), isNull);
    expect(File('${repo.path}/o7.txt').existsSync(), isTrue);
    expect(await git(repo, ['stash', 'list']), contains('my old idea'));
    expect(await git(repo, ['status', '--porcelain', '--untracked-files=no']), isEmpty);
  });

  test('graph decorates every remote, not only origin', () async {
    final g = await b.graph();
    expect(g.expand((c) => c.refs), containsAll(['origin/main', 'm1/main']));
  });

  test('a slow fetch does not block Neovim, and is killed at the limit', () async {
    final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final held = <Socket>[];
    silent.listen(held.add);
    addTearDown(() async {
      for (final s in held) {
        s.destroy();
      }
      await silent.close();
    });
    await git(repo, ['remote', 'add', 'slow', 'git://127.0.0.1:${silent.port}/x']);
    await b.rpc.lua("require('nvimos.git').fetch_timeout_ms = 2500");
    final fetch = b.fetch(remote: 'slow').then<Object>((_) => 'no error', onError: (Object e) => e);
    final sw = Stopwatch()..start();
    await Future<void>.delayed(const Duration(milliseconds: 700));
    for (var i = 0; i < 3; i++) {
      expect(await b.rpc.request('nvim_eval', ['1+1']), 2);
    }
    expect(sw.elapsedMilliseconds, lessThan(2000), reason: 'Neovim answered while the fetch ran');
    expect('${await fetch}', contains('timed out'));
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('checkoutTracking: a local branch tracking the remote one; an existing name is refused', () async {
    await b.checkoutTracking('m1/mac-run/main', 'mac');
    expect((await git(repo, ['branch', '--show-current'])).trim(), 'mac');
    expect((await b.remoteBranches()).upstream['mac'], 'm1/mac-run/main');
    await expectLater(b.checkoutTracking('origin/main', 'main'), throwsA(predicate((e) => '$e'.contains('exists already'))));
    await File('${repo.path}/a.txt').writeAsString('edited\n');
    await expectLater(b.checkoutTracking('origin/main', 'o'), throwsA(anything));
    await b.checkoutTracking('origin/main', 'o', how: CheckoutHow.stash);
    expect((await git(repo, ['branch', '--show-current'])).trim(), 'o');
  });

  test('the git info says detached, with the short sha, beside the head', () async {
    const read = "local r = require('nvimos.repo'); local i = r.info(); return { r.head(i.git_dir), r.detached(i.git_dir) or vim.NIL }";
    expect(await b.rpc.lua(read), ['main', null]);
    final sha = (await git(repo, ['rev-parse', 'HEAD'])).trim();
    await git(repo, ['checkout', '-q', '--detach']);
    expect(await b.rpc.lua(read), [sha.substring(0, 8), sha.substring(0, 8)]);
  });

  test('a local branch named like a remote one is listed by its own name', () async {
    await git(repo, ['branch', 'origin/main']);
    final names = (await b.branches()).list.map((x) => x.name);
    expect(names, contains('origin/main'));
    expect(names, isNot(contains('heads/origin/main')));
  });

  test('an older relay: a recognisable error', () async {
    await b.rpc.lua("require('nvimos.git').remote_branches = nil");
    await expectLater(b.remoteBranches(), throwsA(isA<RelayLacks>()));
  });
}
