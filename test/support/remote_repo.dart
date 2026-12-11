import 'dart:io';

import 'nvim.dart';
import 'repo_template.dart';
import 'temp_dirs.dart';

/// A repository with two bare remotes, `origin` and `m1`, for the tests of remote branches.
///
/// [work] is [makeRepo]'s repository (branch `main`, upstream `origin/main`); `main` is pushed to
/// both remotes, and `m1` also holds the nested `mac-run/main`. Every folder goes through
/// [keepForCleanup].
class RemoteRepo {
  RemoteRepo._(this.work, this.origin, this.m1);

  final Directory work, origin, m1;

  String get path => work.path.replaceAll(r'\', '/');

  /// A copy of one built per test file ([copiesOf]); its remote URLs name its own two bares.
  static Future<RemoteRepo> make() async {
    final copies = await copiesOf('remote', ['nvimos_repo_', 'nvimos_remote_', 'nvimos_remote_'], (d) async {
      final [work, origin, m1] = d;
      await fillRepo(work);
      await git(origin, ['init', '-q', '--bare', '-b', 'main']);
      await git(m1, ['init', '-q', '--bare', '-b', 'main']);
      await git(work, ['remote', 'add', 'origin', origin.path]);
      await git(work, ['remote', 'add', 'm1', m1.path]);
      await git(work, ['push', '-q', '-u', 'origin', 'main']);
      await git(work, ['push', '-q', 'm1', 'main', 'main:mac-run/main']);
      await git(work, ['fetch', '-q', 'm1']);
    });
    final [work, origin, m1] = copies;
    return RemoteRepo._(work, origin, m1);
  }

  /// Another clone of [origin], where someone else commits and pushes; the work repo sees it only
  /// after a fetch.
  Future<Directory> peer() async {
    final d = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_peer_'));
    await git(d, ['clone', '-q', origin.path, '.']);
    return d;
  }

  /// A commit by [peer] on [branch] (created from `main` when new), pushed to origin.
  Future<void> peerPush(Directory peer, String branch, {String file = 'peer.txt', String? text}) async {
    final exists = (await git(peer, ['branch', '-a', '--list', '*$branch'])).trim().isNotEmpty;
    await git(peer, exists ? ['checkout', '-q', branch] : ['checkout', '-q', '-b', branch, 'origin/main']);
    await File('${peer.path}/$file').writeAsString(text ?? '${DateTime.now().microsecondsSinceEpoch}\n');
    await git(peer, ['add', '.']);
    await git(peer, ['commit', '-q', '-m', 'peer on $branch']);
    await git(peer, ['push', '-q', 'origin', branch]);
  }

  /// A commit in [work] on the checked-out branch.
  Future<void> commitHere(String message, {String file = 'local.txt'}) async {
    await File('${work.path}/$file').writeAsString('$message ${DateTime.now().microsecondsSinceEpoch}\n');
    await git(work, ['add', '.']);
    await git(work, ['commit', '-q', '-m', message]);
  }
}
