@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/backend.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/local/planning_watcher.dart';

import 'support/local_temp_repo.dart';
import 'support/temp_dirs.dart';

/// A watcher on [dir] that closes with the test. A short debounce keeps the tests quick.
PlanningWatcher watch(Directory dir) {
  // maxWait is far above what a burst of 30 writes takes: on a loaded macOS runner it took longer
  // than 600 ms, the cap flushed in the middle and "one change" came as two.
  final w = PlanningWatcher(dir.path, debounce: fsMs(60), maxWait: const Duration(seconds: 5));
  addTearDown(w.close);
  return w;
}

/// A planning folder outside any repo, with the three planning folders.
Future<Directory> planning() async {
  final dir = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_planning_'));
  for (final d in ['backlog/tasks', 'openspec/changes/a', 'legacy']) {
    await Directory('${dir.path}/$d').create(recursive: true);
  }
  await fsEventsQuiet();
  return dir;
}

Future<void> settle([int ms = 400]) => Future<void>.delayed(fsMs(ms));

void main() {
  test('a burst of task writes is one change, with paths relative to the planning folder', () async {
    final dir = await planning();
    final seen = <PlanningChange>[];
    watch(dir).changes.listen(seen.add);
    await settle(100);

    for (var i = 0; i < 30; i++) {
      await File('${dir.path}/backlog/tasks/task-$i - t.md').writeAsString('# $i');
    }
    await File('${dir.path}/openspec/changes/a/proposal.md').writeAsString('# a');
    await settle();

    expect(seen, hasLength(1), reason: 'a pull of many files is one change');
    expect(seen.single.all, isFalse);
    expect(seen.single.paths, containsAll(['backlog/tasks/task-0 - t.md', 'backlog/tasks/task-29 - t.md', 'openspec/changes/a/proposal.md']));
    expect(seen.single.paths.every(PlanningWatcher.isPlanning), isTrue);
  });

  test('files outside the planning folders raise nothing; index.tsv does', () async {
    final dir = await planning();
    await Directory('${dir.path}/other').create();
    final seen = <PlanningChange>[];
    watch(dir).changes.listen(seen.add);
    await settle(100);

    await File('${dir.path}/other/notes.md').writeAsString('x');
    await File('${dir.path}/README.md').writeAsString('x');
    await settle();
    expect(seen, isEmpty);

    await File('${dir.path}/index.tsv').writeAsString('id\ttitle');
    await settle();
    // One file can be reported in two signals (a create, then a write, a moment apart on macOS).
    expect(seen.expand((c) => c.paths).toSet(), {'index.tsv'});
    expect(seen.any((c) => c.all), isFalse);
  });

  test('a change folder moved as a whole names the folder', () async {
    final dir = await planning();
    await File('${dir.path}/openspec/changes/a/proposal.md').writeAsString('# a');
    await Directory('${dir.path}/openspec/changes/archive').create();
    final seen = <PlanningChange>[];
    watch(dir).changes.listen(seen.add);
    await settle(100);

    await Directory('${dir.path}/openspec/changes/a').rename('${dir.path}/openspec/changes/archive/2026-11-28-a');
    await settle();
    // Where a moved folder can't be followed (its own watch ends, as on Linux) the change is `all`.
    final paths = seen.expand((c) => c.paths).toSet();
    expect(paths.contains('openspec/changes/a') || seen.any((c) => c.all), isTrue, reason: '$seen');
  });

  test('the local backend watches the planning folder .nvimos names, outside the repo', () async {
    final repo = await TempRepo.make();
    final dir = await planning();
    await File('${repo.path}/.nvimos').writeAsString('tracking = ${dir.path.replaceAll(r'\', '/')}\n');
    final b = await LocalBackend.open(repo.path);
    addTearDown(b.close);
    b.makePlanningWatcher = (root) =>
        PlanningWatcher(root, debounce: const Duration(milliseconds: 60), maxWait: const Duration(milliseconds: 600));
    final seen = <PlanningChange>[];
    final sub = b.planningChanges.listen(seen.add);
    addTearDown(sub.cancel);
    await settle(300);
    expect(b.planningRoot?.toLowerCase(), (await b.tracking()).root.toLowerCase());

    await File('${dir.path}/backlog/tasks/task-1 - one.md').writeAsString('# one');
    await settle();
    expect(seen.expand((c) => c.paths), contains('backlog/tasks/task-1 - one.md'));
  });

  test('a relay hint carries planning paths for files and write; resync and other reasons do not', () {
    NvimEvent ev(String reason, List<String> why, List<String> paths) =>
        NvimEvent('git', reason, 1, {'why': why, 'paths': paths});
    List<PlanningChange> of(NvimEvent e) => NvimBackend.planningOf(e).toList();

    expect(of(ev('changed', ['files'], ['backlog/tasks/t.md'])).single.paths, {'backlog/tasks/t.md'});
    expect(of(ev('changed', ['write'], ['C:/p/backlog/x.md'])).single.paths, {'C:/p/backlog/x.md'});
    expect(of(ev('changed', ['focus', 'gitsigns'], [])), isEmpty);
    expect(of(ev('changed', ['fs'], ['index'])), isEmpty);
    expect(of(ev('snapshot', [], [])).single.all, isTrue);
  });
}
