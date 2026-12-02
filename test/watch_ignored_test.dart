import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/ignored_paths.dart';
import 'package:nvimos_poc/local/repo_watcher.dart';
import 'package:nvimos_poc/state/session.dart';

import 'support/temp_dirs.dart';

// TASK-250: a busy folder (a home folder whose .gitignore leaves out AppData) reloaded History on
// every write. The watcher drops what git ignores; the log views listen to ref changes only.
void main() {
  test('IgnoredPaths: a listed file, anything under a listed folder, nothing before the first load', () async {
    final ignored = IgnoredPaths(() async => IgnoredPaths.parse('AppData/\u0000a/b.bak\u0000'));
    expect(ignored.contains('AppData/Local/x.json'), isFalse, reason: 'not loaded yet');
    await ignored.reload();
    expect(ignored.contains('AppData'), isTrue);
    expect(ignored.contains('AppData/Local/nvimos/state.json'), isTrue);
    expect(ignored.contains('a/b.bak'), isTrue);
    expect(ignored.contains('a/c.txt'), isFalse);
    expect(ignored.contains('AppDataX/y'), isFalse);
    expect(ignored.contains('.bashrc'), isFalse);
  });

  test('IgnoredPaths: calls during a load make one more load, not one each', () async {
    var calls = 0;
    final gate = Completer<void>();
    final ignored = IgnoredPaths(() async {
      calls++;
      await gate.future;
      return ['x/'];
    });
    final first = ignored.reload();
    ignored.reload();
    ignored.reload();
    gate.complete();
    await first;
    await ignored.reload();
    expect(calls, 3, reason: 'the first, one catch-up, then the later call');
  });

  test('IgnoredPaths.touchesRules: any .gitignore, nothing else', () {
    expect(IgnoredPaths.touchesRules({'.gitignore'}), isTrue);
    expect(IgnoredPaths.touchesRules({'src/.gitignore'}), isTrue);
    expect(IgnoredPaths.touchesRules({'src/a.gitignore.txt', 'b'}), isFalse);
  });

  test('the watcher drops ignored paths; a burst of only ignored paths raises nothing', () async {
    final dir = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_watchign_'));
    final events = StreamController<FileSystemEvent>.broadcast();
    addTearDown(events.close);
    final root = dir.path.replaceAll(r'\', '/');
    final w = RepoWatcher(root,
        debounce: const Duration(milliseconds: 10),
        watch: (_) => events.stream,
        ignored: (rel) => rel.startsWith('AppData/'));
    addTearDown(w.close);
    final got = <RepoChange>[];
    w.changes.listen(got.add);
    await Future<void>.delayed(Duration.zero);

    events.add(FileSystemModifyEvent('$root/AppData/Local/x.json', false, true));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(got, isEmpty);

    events.add(FileSystemModifyEvent('$root/AppData/Local/y.json', false, true));
    events.add(FileSystemModifyEvent('$root/.bashrc', false, true));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(got.single.paths, {'.bashrc'});
  });

  test('movesHistory: refs from the local watcher; the relay\'s working-tree reasons are left out', () {
    expect(Session.movesHistory('changed', {'paths': ['a'], 'refs': false, 'index': false}), isFalse);
    expect(Session.movesHistory('changed', {'paths': <String>[], 'refs': false, 'index': true}), isFalse);
    expect(Session.movesHistory('changed', {'refs': true, 'index': false}), isTrue);
    expect(Session.movesHistory('changed', {'why': ['write', 'gitsigns']}), isFalse);
    expect(Session.movesHistory('changed', {'why': ['write', 'fs']}), isTrue);
    expect(Session.movesHistory('changed', {'why': ['focus']}), isTrue);
    expect(Session.movesHistory('changed', <String, Object?>{}), isTrue);
    expect(Session.movesHistory('repo', {'why': ['write']}), isTrue);
  });
}
