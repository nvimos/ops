import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/planning_churn.dart' show PlanningChurn;
import 'support/temp_dirs.dart';

/// TASK-266: the churn `make snappy-app` runs on its Tasks fixture.
void main() {
  late Directory root;

  setUp(() {
    root = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_churn_'));
    File('${root.path}/backlog/tasks/task-1 - a.md')
      ..createSync(recursive: true)
      ..writeAsStringSync('---\nid: TASK-1\n---\n\n- [ ] #1 one\r\n- [x] #2 two\n');
    File('${root.path}/backlog/tasks/task-2 - none.md').writeAsStringSync('---\nid: TASK-2\n---\nno boxes\n');
    File('${root.path}/openspec/changes/c/tasks.md')
      ..createSync(recursive: true)
      ..writeAsStringSync('# Tasks\n\n- [ ] 1.1 build\n');
    File('${root.path}/openspec/changes/archive/old/tasks.md')
      ..createSync(recursive: true)
      ..writeAsStringSync('- [ ] archived\n');
  });

  String read(String rel) => File('${root.path}/$rel').readAsStringSync();

  test('it touches only open files with boxes, one box per write, keeping the rest of the file', () async {
    final c = PlanningChurn(root.path, seed: 1);
    expect(c.files, ['backlog/tasks/task-1 - a.md', 'openspec/changes/c/tasks.md']);
    final before = {for (final f in c.files) f: read(f)};
    await c.step();
    expect(c.writes, 1);
    final changed = c.touched.single;
    final a = before[changed]!.split('\n'), b = read(changed).split('\n');
    expect(b, hasLength(a.length));
    final diff = [for (var i = 0; i < a.length; i++) if (a[i] != b[i]) i];
    expect(diff, hasLength(1), reason: 'one box toggled');
    expect(b[diff.single].replaceFirst(RegExp(r'\[[ x]\]'), '[?]'), a[diff.single].replaceFirst(RegExp(r'\[[ x]\]'), '[?]'));
    expect(read('backlog/tasks/task-1 - a.md'), contains('\r\n'), reason: 'line endings kept');
  });

  test('a dry run counts and writes nothing', () async {
    final c = PlanningChurn(root.path, seed: 2, dryRun: true);
    final before = {for (final f in c.files) f: read(f)};
    for (var i = 0; i < 5; i++) {
      await c.step();
    }
    expect(c.writes, 5);
    expect({for (final f in c.files) f: read(f)}, before);
  });

  test('started, it writes at its own pace until stopped', () async {
    final c = PlanningChurn(root.path, seed: 3, minMs: 5, maxMs: 10);
    c.start();
    // wait for the writes, not for a fixed time: a busy runner managed 3 in 200 ms
    final waited = Stopwatch()..start();
    while (c.writes <= 3 && waited.elapsed < const Duration(seconds: 5)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await c.stop();
    final n = c.writes;
    expect(n, greaterThan(3));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.writes, n, reason: 'nothing after stop');
  });

  test('only a folder under the temp folder is churned without --force', () {
    expect(PlanningChurn.insideTemp(root.path), isTrue);
    expect(PlanningChurn.insideTemp(Directory.current.path), isFalse);
  });
}
