@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/workspace.dart';
import 'package:nvimos_poc/timing/ui_timing.dart';

import 'session_test.dart' show until;
import 'support/nvim.dart';
import 'support/temp_dirs.dart';

/// How often [name] was timed so far: a full load, a partial one, a git refresh.
int count(String name) => UiTiming.instance.samples[name]?.length ?? 0;

/// An app repo whose `.nvimos` puts the planning in a folder beside it, like nvimos-ops and
/// nvimos-meta: the local backend's repo watcher doesn't see it.
Future<(Directory repo, Directory plan)> twoRepos() async {
  final repo = await makeRepo();
  final plan = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_plan_'));
  Future<void> w(String p, String s) async {
    await File('${plan.path}/$p').create(recursive: true);
    await File('${plan.path}/$p').writeAsString(s);
  }

  await w('backlog/config.yml', 'project_name: "demo"\nstatuses: ["To Do", "In Progress", "Needs Test", "Done"]\n');
  for (var i = 1; i <= 5; i++) {
    await w('backlog/tasks/task-$i - t$i.md', '---\nid: TASK-$i\ntitle: t$i\nstatus: To Do\n---\n');
  }
  await w('openspec/changes/1-first/proposal.md', '# 1. first\n\nStatus: To Do (backlog TASK-1)\n');
  await File('${repo.path}/.nvimos').writeAsString('tracking = ${plan.path.replaceAll(r'\', '/')}\n');
  await git(repo, ['add', '.']);
  await git(repo, ['commit', '-q', '-m', 'tracking']);
  return (repo, plan);
}

Future<(Session, Workspace)> open(Directory repo) async {
  Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_appdata_')).path;
  addTearDown(() => Prefs.baseOverride = null);
  final s = Session();
  addTearDown(s.dispose);
  addTearDown(s.disconnect); // first: the watchers let go of the folders before they are deleted
  await s.openFolder(repo.path);
  expect(s.conn, Conn.connected, reason: s.error);
  final ws = Workspace(s);
  addTearDown(ws.dispose);
  await until(() => ws.loaded && !ws.loading);
  return (s, ws);
}

void main() {
  test('a task edited in the planning folder is read on its own; the others stay as they were', () async {
    final (repo, plan) = await twoRepos();
    final (_, ws) = await open(repo);
    expect(ws.tasks, hasLength(5));
    final before = {for (final t in ws.allTasks) t.id: t};
    final loads = count('tasks.load');

    await File('${plan.path}/backlog/tasks/task-3 - t3.md')
        .writeAsString('---\nid: TASK-3\ntitle: t3\nstatus: Needs Test\n---\n');
    await until(() => ws.task('TASK-3')?.status == 'Needs Test');

    expect(count('tasks.load'), loads, reason: 'no full load for one file');
    for (final id in ['TASK-1', 'TASK-2', 'TASK-4', 'TASK-5']) {
      expect(identical(ws.task(id), before[id]), isTrue, reason: '$id was not parsed again');
    }
  });

  test('a new task file appears and a deleted one goes, without a full load', () async {
    final (repo, plan) = await twoRepos();
    final (_, ws) = await open(repo);
    final loads = count('tasks.load');

    await File('${plan.path}/backlog/tasks/task-6 - t6.md').writeAsString('---\nid: TASK-6\ntitle: t6\nstatus: To Do\n---\n');
    await until(() => ws.task('TASK-6') != null);
    await File('${plan.path}/backlog/tasks/task-2 - t2.md').delete();
    await until(() => ws.task('TASK-2') == null);
    expect(count('tasks.load'), loads);
  });

  test('a commit in the app repo refreshes the branches and reads no planning file', () async {
    final (repo, _) = await twoRepos();
    final (_, ws) = await open(repo);
    final loads = count('tasks.load'), partial = count('tasks.loadPaths'), refreshes = count('tasks.git');
    final tasks = ws.allTasks;

    await File('${repo.path}/a.txt').writeAsString('x\n');
    await git(repo, ['add', 'a.txt']);
    await git(repo, ['commit', '-q', '-m', 'work']);
    await git(repo, ['branch', 'agent/task-4-t4']);
    await until(() => count('tasks.git') > refreshes && ws.branchFor(ws.task('TASK-4')!) == 'agent/task-4-t4');

    expect(count('tasks.load'), loads, reason: 'an index or ref change is no reason to read the planning');
    expect(count('tasks.loadPaths'), partial, reason: 'the stat check found nothing that moved');
    expect(identical(ws.allTasks, tasks), isTrue);
  });

  test('the stat check reads a file whose mtime moved, and only that one', () async {
    final (repo, plan) = await twoRepos();
    final (_, ws) = await open(repo);
    final loads = count('tasks.load');
    final t1 = ws.task('TASK-1');

    final f = File('${plan.path}/backlog/tasks/task-5 - t5.md');
    await f.writeAsString('---\nid: TASK-5\ntitle: t5\nstatus: Done\n---\n');
    f.setLastModifiedSync(DateTime.now().add(const Duration(seconds: 5)));
    await ws.statCheck();
    expect(ws.task('TASK-5')?.status, 'Done');
    expect(identical(ws.task('TASK-1'), t1), isTrue);
    expect(count('tasks.load'), loads);
  });
}
