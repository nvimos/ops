import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/local/git_command.dart';
import 'package:nvimos_poc/local/git_preflight.dart';
import 'package:nvimos_poc/local/git_repo.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/local/system.dart';

import 'support/nvim.dart';
import 'support/remote_repo.dart';

/// Runs git for real and remembers every argument list.
class _CountingRunner implements ProcessRunner {
  final calls = <List<String>>[];
  final envs = <Map<String, String>>[];

  int count(String word) => calls.where((c) => c.contains(word)).length;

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
    envs.add(environment ?? const {});
    return const SystemProcessRunner().run(
      exe,
      args,
      cwd: cwd,
      stdin: stdin,
      encoding: encoding,
      environment: environment,
      timeout: timeout,
    );
  }

  @override
  Future<void> startDetached(String exe, List<String> args, {String? cwd}) =>
      const SystemProcessRunner().startDetached(exe, args, cwd: cwd);
}

Future<(RemoteRepo, LocalBackend)> _open({ProcessRunner? runner}) async {
  final repo = await RemoteRepo.make();
  final backend = await LocalBackend.open(repo.path, runner: runner);
  addTearDown(backend.close);
  return (repo, backend);
}

Future<String> _sha(Directory d, String ref) async => (await git(d, ['rev-parse', ref])).trim();

void main() {
  test('lists the remotes with URLs and every branch, nested names whole, HEAD left out', () async {
    final (repo, b) = await _open();
    await git(repo.work, ['remote', 'set-head', 'origin', 'main']);
    await git(repo.work, ['remote', 'set-head', 'm1', 'main']);
    final r = await b.remoteBranches();
    expect({for (final x in r.remotes) x.name: x.url}, {'origin': repo.origin.path, 'm1': repo.m1.path});
    expect([for (final x in r.branches) x.full]..sort(), ['m1/mac-run/main', 'm1/main', 'origin/main']);
    final nested = r.branches.singleWhere((x) => x.full == 'm1/mac-run/main');
    expect((nested.remote, nested.name, nested.ref), ('m1', 'mac-run/main', 'refs/remotes/m1/mac-run/main'));
    expect(nested.sha, await _sha(repo.work, 'HEAD'));
    expect(nested.subject, 'first');
    expect(r.upstream, {'main': 'origin/main'});
    expect(r.track['main']!.ahead + r.track['main']!.behind, 0);
  });

  test('a repository with no remote has no remote branches and fetch does nothing', () async {
    final d = await makeRepo();
    final b = await LocalBackend.open(d.path.replaceAll(r'\', '/'));
    addTearDown(b.close);
    final r = await b.remoteBranches();
    expect([r.remotes.length, r.branches.length, r.upstream.length], [0, 0, 0]);
    final f = await b.fetch();
    expect(f.failed, isEmpty);
    expect(f.moved, false);
  });

  test('every track shape: in step, ahead, behind, both, gone', () async {
    final (repo, b) = await _open();
    final w = repo.work;
    for (final n in ['same', 'ahead', 'behind', 'both', 'gone']) {
      await git(w, ['checkout', '-q', '-b', n, 'main']);
      await git(w, ['push', '-q', '-u', 'origin', n]);
    }
    await git(w, ['checkout', '-q', 'ahead']);
    await repo.commitHere('ahead one', file: 'ahead.txt');
    await git(w, ['checkout', '-q', 'behind']);
    await repo.commitHere('on origin', file: 'behind.txt');
    await git(w, ['push', '-q', 'origin', 'behind']);
    await git(w, ['reset', '-q', '--hard', 'HEAD~1']);
    await git(w, ['checkout', '-q', 'both']);
    await repo.commitHere('on origin', file: 'both1.txt');
    await git(w, ['push', '-q', 'origin', 'both']);
    await git(w, ['reset', '-q', '--hard', 'HEAD~1']);
    await repo.commitHere('mine', file: 'both2.txt');
    await git(w, ['push', '-q', 'origin', '--delete', 'gone']);
    await git(w, ['checkout', '-q', 'main']);

    final t = (await b.remoteBranches()).track;
    expect((t['same']!.ahead, t['same']!.behind, t['same']!.gone), (0, 0, false));
    expect((t['ahead']!.ahead, t['ahead']!.behind), (1, 0));
    expect((t['behind']!.ahead, t['behind']!.behind, t['behind']!.canFastForward), (0, 1, true));
    expect((t['both']!.ahead, t['both']!.behind, t['both']!.canFastForward), (1, 1, false));
    expect((t['gone']!.gone, t['gone']!.canFastForward), (true, false));
  });

  test('fetch reports what moved; a second one moves nothing', () async {
    final (repo, b) = await _open();
    final peer = await repo.peer();
    await repo.peerPush(peer, 'fix-login');
    expect((await b.remoteBranches()).branches.map((x) => x.full), isNot(contains('origin/fix-login')));
    final first = await b.fetch();
    expect(first.failed, isEmpty);
    expect(first.moved, true);
    expect((await b.remoteBranches()).branches.map((x) => x.full), contains('origin/fix-login'));
    final second = await b.fetch();
    expect(second.failed, isEmpty);
    expect(second.moved, false);
  });

  test('fetch prunes: a branch deleted on the remote goes, its upstream shows gone', () async {
    final (repo, b) = await _open();
    final peer = await repo.peer();
    await repo.peerPush(peer, 'old');
    await b.fetch();
    await git(repo.work, ['branch', '-q', '--track', 'old', 'origin/old']);
    await git(peer, ['push', '-q', 'origin', '--delete', 'old']);
    expect((await b.fetch()).moved, true);
    final r = await b.remoteBranches();
    expect(r.branches.map((x) => x.full), isNot(contains('origin/old')));
    expect(r.track['old']!.gone, true);
  });

  test('one remote down is reported, the other still fetched', () async {
    final (repo, b) = await _open();
    final peer = await repo.peer();
    await repo.peerPush(peer, 'fresh');
    await git(repo.work, ['remote', 'set-url', 'm1', '${repo.m1.path}-not-there']);
    final f = await b.fetch();
    expect(f.failed.keys, ['m1']);
    expect(f.failed['m1'], startsWith('unreachable'));
    expect(f.moved, true);
    expect((await b.remoteBranches()).branches.map((x) => x.full), contains('origin/fresh'));
  });

  test('fetch of every remote failing throws', () async {
    final (repo, b) = await _open();
    for (final r in ['origin', 'm1']) {
      await git(repo.work, ['remote', 'set-url', r, '${repo.m1.path}-not-there']);
    }
    await expectLater(b.fetch(), throwsA(isA<GitException>()));
  });

  test('a remote that never answers is killed after the limit', () async {
    final (repo, b) = await _open();
    b.fetchLimit = const Duration(seconds: 2);
    final held = <Socket>[];
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(held.add);
    addTearDown(() async {
      for (final s in held) {
        s.destroy();
      }
      await server.close();
    });
    await git(repo.work, ['remote', 'add', 'hung', 'git://127.0.0.1:${server.port}/x']);
    final peer = await repo.peer();
    await repo.peerPush(peer, 'while-hung');
    final watch = Stopwatch()..start();
    final f = await b.fetch();
    expect(f.failed.keys, ['hung']);
    expect(f.failed['hung'], contains('timed out'));
    expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
    expect((await b.remoteBranches()).branches.map((x) => x.full), contains('origin/while-hung'));
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('a repository whose own config sets what a fetch runs is refused, naming the key', () async {
    final (repo, b) = await _open();
    await git(repo.work, ['config', 'remote.origin.uploadpack', 'touch /tmp/owned; git-upload-pack']);
    final f = await b.fetch();
    expect(f.failed.keys, ['origin']);
    expect(f.failed['origin'], contains('remote.origin.uploadpack'));

    await git(repo.work, ['config', '--unset', 'remote.origin.uploadpack']);
    for (final kv in {'core.sshCommand': 'ssh -v', 'credential.helper': 'store', 'protocol.ext.allow': 'always'}.entries) {
      await git(repo.work, ['config', kv.key, kv.value]);
      await expectLater(
        b.fetch(),
        throwsA(isA<GitException>().having((e) => e.message.toLowerCase(), 'message', contains(kv.key.toLowerCase()))),
        reason: kv.key,
      );
      await git(repo.work, ['config', '--unset', kv.key]);
    }
    expect((await b.fetch()).failed, isEmpty);
  });

  test('fetch runs without a prompt, with ssh in batch mode and no hooks', () async {
    final runner = _CountingRunner();
    final (repo, b) = await _open(runner: runner);
    await b.fetch(remote: 'origin');
    final i = runner.calls.indexWhere((c) => c.contains('fetch') && c.contains('--prune'));
    final call = runner.calls[i];
    // The user's own ssh (this machine's GIT_SSH_COMMAND or core.sshCommand) is kept, in batch mode.
    expect(runner.envs[i]['GIT_SSH_COMMAND'], endsWith(' -o BatchMode=yes -o ConnectTimeout=10'));
    expect(runner.envs[i]['GIT_TERMINAL_PROMPT'], '0');
    expect(call.any((a) => a.startsWith('core.hooksPath=')), true);
    expect(call.last, 'origin');
    expect(repo.path, isNotEmpty);
  });

  test('batch ssh: the environment beats core.sshCommand, which beats plain ssh', () {
    const opts = ' -o BatchMode=yes -o ConnectTimeout=10';
    const own = [ConfigEntry('global', 'file:x', 'core.sshCommand', 'C:/ssh.exe')];
    expect(GitCommand.batchSsh(const [], env: const {}), 'ssh$opts');
    expect(GitCommand.batchSsh(own, env: const {}), 'C:/ssh.exe$opts');
    expect(GitCommand.batchSsh(own, env: const {'GIT_SSH_COMMAND': 'ssh -i k'}), 'ssh -i k$opts');
    expect(GitCommand.batchSsh(own, env: const {'GIT_SSH': 'plink.exe'}), isNull);
  });

  test('fast-forward of the checked-out branch, with the uncommitted-changes guard', () async {
    final (repo, b) = await _open();
    final peer = await repo.peer();
    await repo.peerPush(peer, 'main');
    await b.fetch();
    expect((await b.remoteBranches()).track['main']!.canFastForward, true);

    await File('${repo.work.path}/a.txt').writeAsString('edited\n');
    await expectLater(b.fastForward('main'), throwsA(isA<GitException>()));
    expect(await _sha(repo.work, 'HEAD'), isNot(await _sha(repo.work, 'origin/main')));

    await b.fastForward('main', how: CheckoutHow.stash);
    expect(await _sha(repo.work, 'HEAD'), await _sha(repo.work, 'origin/main'));
    expect((await b.remoteBranches()).track['main']!.behind, 0);
    expect(File('${repo.work.path}/peer.txt').existsSync(), true);
    // the changes are back in the working tree, and no stash is left behind
    expect(File('${repo.work.path}/a.txt').readAsStringSync(), 'edited\n');
    expect((await git(repo.work, ['stash', 'list'])).trim(), isEmpty);
  });

  test('fast-forward of another branch moves it without touching the checkout', () async {
    final (repo, b) = await _open();
    final w = repo.work;
    await git(w, ['checkout', '-q', '-b', 'side', 'main']);
    await git(w, ['push', '-q', '-u', 'origin', 'side']);
    final peer = await repo.peer();
    await repo.peerPush(peer, 'side');
    await b.fetch();
    await git(w, ['checkout', '-q', 'main']);
    final main = await _sha(w, 'main');
    final side = await _sha(w, 'side');
    await b.fastForward('side');
    expect(await _sha(w, 'side'), await _sha(w, 'origin/side'));
    expect(await _sha(w, 'side'), isNot(side));
    expect(await _sha(w, 'main'), main);
    expect((await git(w, ['rev-parse', '--abbrev-ref', 'HEAD'])).trim(), 'main');
  });

  test('a diverged branch is refused, checked out or not', () async {
    final (repo, b) = await _open();
    final w = repo.work;
    final peer = await repo.peer();
    await repo.peerPush(peer, 'main');
    await b.fetch();
    await repo.commitHere('mine');
    final mine = await _sha(w, 'HEAD');
    await expectLater(b.fastForward('main'), throwsA(isA<GitException>()));
    expect(await _sha(w, 'HEAD'), mine);

    await git(w, ['checkout', '-q', '-b', 'other']);
    await expectLater(b.fastForward('main'), throwsA(isA<GitException>()));
    expect(await _sha(w, 'main'), mine);
  });

  test('the remote part is cached until a fetch or a ref moves', () async {
    final runner = _CountingRunner();
    final (repo, b) = await _open(runner: runner);
    await b.remoteBranches();
    final reads = runner.count('refs/remotes');
    expect(reads, greaterThan(0));
    await b.remoteBranches();
    await b.remoteBranches();
    expect(runner.count('refs/remotes'), reads, reason: 'a second call reads no remote refs');

    // a push from a terminal moves a remote-tracking ref
    await git(repo.work, ['push', '-q', 'm1', 'main:other']);
    expect((await b.remoteBranches()).branches.map((x) => x.full), contains('m1/other'));
    final afterPush = runner.count('refs/remotes');
    expect(afterPush, greaterThan(reads));

    await b.remoteBranches();
    expect(runner.count('refs/remotes'), afterPush);
    await b.fetch();
    final afterFetch = runner.count('refs/remotes');
    await b.remoteBranches();
    expect(runner.count('refs/remotes'), greaterThan(afterFetch), reason: 'fetch drops the cache');
  });

  test('a local commit or branch change keeps the cache but updates the tracks', () async {
    final runner = _CountingRunner();
    final (repo, b) = await _open(runner: runner);
    await b.remoteBranches();
    final reads = runner.count('--get-regexp');
    await repo.commitHere('mine');
    await git(repo.work, ['branch', 'x']);
    final r = await b.remoteBranches();
    expect(r.track['main']!.ahead, 1);
    expect(runner.count('--get-regexp'), reads);
  });
}
