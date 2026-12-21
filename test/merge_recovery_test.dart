@Tags(['integration'])
library;

// OpenSpec change `ops-merge-view-recovery`: a merge view outside changes follow, stale views do
// not overwrite them, abort is readable and retryable, and a directory switch drops the merge view.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/state/merge_conflict.dart';
import 'package:nvimos_poc/state/merge_view.dart';
import 'package:nvimos_poc/state/session.dart';

import 'session_test.dart' show until;
import 'support/local_temp_repo.dart';
import 'support/temp_dirs.dart';

Future<void> _commit(TempRepo temp, Map<String, String> files) async {
  for (final e in files.entries) {
    await temp.write(e.key, e.value);
    await temp.git(['add', e.key]);
  }
  await temp.git(['commit', '-q', '-m', files.keys.join(' ')]);
}

/// main and feature both change a.txt; the merge waits in the conflict view of a real session.
class _Merge {
  _Merge(this.temp, this.session, this.path);

  final TempRepo temp;
  final Session session;
  final String path;

  ConflictController get conflicts => session.conflicts;

  static Future<_Merge> start() async {
    final temp = await TempRepo.make();
    await temp.git(['config', 'merge.conflictStyle', 'merge']);
    await _commit(temp, {'a.txt': 'base\n'});
    await temp.git(['checkout', '-q', '-b', 'feature']);
    await _commit(temp, {'a.txt': 'theirs\n'});
    await temp.git(['checkout', '-q', 'main']);
    await _commit(temp, {'a.txt': 'ours\n'});
    final session = Session();
    addTearDown(session.dispose);
    addTearDown(session.disconnect);
    await session.openFolder(temp.path);
    expect(session.conn, Conn.connected, reason: session.error);
    (session.backend! as LocalBackend).mergeTemp = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_merge_recovery_')).path;
    final r = await session.conflicts.merge('main', 'feature');
    expect(r.error, isNull);
    expect(r.conflict, isNotNull);
    return _Merge(temp, session, r.conflict!.path);
  }
}

/// Another process whose working folder is [path], keeping the folder locked on Windows.
Future<Process> _holdFolder(String path) async {
  final p = await Process.start('powershell.exe', [
    '-NoProfile',
    '-NonInteractive',
    '-Command',
    'Write-Output (Get-Location).Path; Write-Output ready; Start-Sleep -Seconds 60',
  ], workingDirectory: path);
  final lines = await p.stdout.transform(utf8.decoder).transform(const LineSplitter()).take(2).toList().timeout(const Duration(seconds: 10));
  expect(lines, hasLength(2));
  expect(lines[0].replaceAll(r'\', '/').toLowerCase(), path.replaceAll(r'\', '/').toLowerCase());
  expect(lines[1].trim(), 'ready');
  return p;
}

void main() {
  test('an outside edit and add follow in the controller and a stale view does not overwrite them', () async {
    final m = await _Merge.start();
    final c = m.conflicts.current!;
    final stale = MergeViewState((action) async {
      try {
        await action(m.session.backend!);
        return null;
      } catch (e) {
        return '$e';
      }
    }, path: m.path, file: 'a.txt', saveDelay: const Duration(days: 1));
    addTearDown(stale.dispose);
    await stale.load();
    expect(stale.resolvedOutside, isFalse);
    expect(c.unresolved, ['a.txt']);

    final file = File('${m.path}/a.txt');
    await file.writeAsString('resolved outside\n');
    await until(() => c.revision > 0);
    expect(c.fileText, 'resolved outside\n');

    final added = await Process.run('git', ['-c', 'core.fsmonitor=false', 'add', 'a.txt'], workingDirectory: m.path);
    expect(added.exitCode, 0, reason: '${added.stderr}');
    await until(() => c.unresolved.isEmpty);

    final err = await stale.save();
    expect(err, contains('changed in the merge folder outside Ops'));
    expect(file.readAsStringSync(), 'resolved outside\n');
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('abort on a held merge folder fails readably, stays abortable, and succeeds after release', () async {
    if (!Platform.isWindows) return markTestSkipped('folder locks while another process uses the folder are Windows');
    final m = await _Merge.start();
    final holder = await _holdFolder(m.path);
    try {
      final first = await m.conflicts.abort();
      expect(first, isNotNull);
      expect(first, contains('cannot remove merge worktree'));
      expect(first, contains(m.path));
      expect(first, isNot(contains('PathAccessException')));
      expect(first, isNot(contains('ProcessException')));
      expect(m.conflicts.current, isNotNull);
      expect(m.conflicts.abortError, first);
      expect(Directory(m.path).existsSync(), isTrue);
      expect(File('${m.path}/a.txt').readAsStringSync(), contains('<<<<<<<'));
      final listed = (await m.temp.git(['worktree', 'list', '--porcelain'])).stdout as String;
      expect(listed.toLowerCase(), contains(m.path.toLowerCase()), reason: 'the worktree stays registered');

      final second = await m.conflicts.abort();
      expect(second, contains('cannot remove merge worktree'));
      expect(m.conflicts.current, isNotNull);
    } finally {
      holder.kill();
      await holder.exitCode.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    final retry = await m.conflicts.abort();
    expect(retry, isNull);
    expect(m.conflicts.current, isNull);
    expect(m.conflicts.abortError, isNull);
    expect(Directory(m.path).existsSync(), isFalse);
  }, timeout: const Timeout(Duration(seconds: 90)));

  test('abort when the merge folder is already gone drops the merge without an error', () async {
    final m = await _Merge.start();
    Directory(m.path).deleteSync(recursive: true);
    final err = await m.conflicts.abort();
    expect(err, isNull);
    expect(m.conflicts.current, isNull);
    final listed = (await m.temp.git(['worktree', 'list', '--porcelain'])).stdout as String;
    expect(listed.contains(m.path), isFalse, reason: listed);
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('a merge worktree finished outside closes the view', () async {
    final m = await _Merge.start();
    final removed = await Process.run('git', ['-c', 'core.fsmonitor=false', 'worktree', 'remove', '--force', m.path], workingDirectory: m.temp.path);
    expect(removed.exitCode, 0, reason: '${removed.stderr}');
    await until(() => m.conflicts.current == null);
    expect(m.session.diffPrefs.layout, DiffLayout.unified);
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('switching the Active Directory drops the dead merge view', () async {
    final m = await _Merge.start();
    final other = await TempRepo.make();
    await until(() => m.conflicts.current != null);
    await m.session.openFolder(other.path);
    expect(m.session.conn, Conn.connected, reason: m.session.error);
    expect(m.conflicts.current, isNull);
    expect(m.session.diffPrefs.layout, DiffLayout.unified);
  }, timeout: const Timeout(Duration(seconds: 60)));
}
