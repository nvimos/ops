@Tags(['verify'])
library;

// A lasting check (verify tag only, no retire line): it guards the per-repository isolation of
// the remote pick, and nothing else checks it end to end. Proves TASK-260's Verify box
// "Track it for this repository only: a local branch here, another repo still detaches".

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/changes.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/state/settings.dart';

import '../session_test.dart' show until;
import '../support/nvim.dart';
import '../support/remote_repo.dart';

Future<String> head(Directory d) async => (await git(d, ['rev-parse', 'HEAD'])).trim();

void main() {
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
}
