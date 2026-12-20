@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/parse.dart';
import 'package:nvimos_poc/tasks/projects.dart';
import 'package:nvimos_poc/tasks/workspace.dart';

import 'session_test.dart' show until;
import 'support/nvim.dart';
import 'support/temp_dirs.dart';

/// A planning folder shared by two projects, and a code repo whose `.nvimos` points at it.
Future<(Directory, Directory)> sharedPlanning() async {
  final plan = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_plan_'));
  Future<void> w(String p, String s) async {
    await File('${plan.path}/$p').create(recursive: true);
    await File('${plan.path}/$p').writeAsString(s);
  }

  await w('backlog/config.yml', 'project_name: "meta"\nprojects: [frontend, nvim-config]\n');
  await w('backlog/tasks/task-1 - ui.md', '---\nid: TASK-1\ntitle: ui\nstatus: To Do\nlabels: [frontend]\n---\n');
  await w('backlog/tasks/task-2 - keys.md', '---\nid: TASK-2\ntitle: keys\nstatus: To Do\nlabels: [nvim-config, lua]\n---\n');
  await w('backlog/tasks/task-7 - both.md', '---\nid: TASK-7\ntitle: both\nstatus: To Do\nlabels: [docs]\n---\n');
  await w('openspec/changes/keys/proposal.md', '# keys\n\nStatus: To Do (backlog TASK-2)\n');
  await w('openspec/changes/ui/proposal.md', '# ui\n\nStatus: To Do (backlog TASK-1)\n');
  await w('openspec/changes/lua/proposal.md', '# lua\n\nTags: nvim-config, docs\nStatus: To Do\n');
  final code = await makeRepo();
  final path = plan.path.replaceAll('\\', '/');
  await File('${code.path}/.nvimos').writeAsString('# where the planning lives\ntracking = $path\nproject = frontend\n');
  return (code, plan);
}

void main() {
  test('parseBacklogProjects reads projects: from config.yml', () {
    expect(parseBacklogProjects(['project_name: x', 'projects: [frontend, "nvim-config"]']), ['frontend', 'nvim-config']);
    expect(parseBacklogProjects(['project_name: x']), isEmpty);
  });

  test('projects: project: tags, listed tags, aliases, shared and the unknown-name warning', () {
    const p = Projects(listed: {'ops', 'away'}, aliases: {'away-team': 'away'}, tagged: {'relay'});
    expect(p.shows(['project:away'], 'away-team'), isTrue);
    expect(p.shows(['away'], 'away-team'), isTrue);
    expect(p.shows(['project:away-team'], 'away'), isTrue);
    expect(p.shows(['ops', 'debug'], 'away'), isFalse);
    expect(p.shows(['project:relay'], 'away'), isFalse); // not listed, the prefix says it is one
    expect(p.shows(['docs'], 'away'), isTrue); // no project tag: shared
    expect(p.unknown('away-team'), isNull);
    expect(p.unknown('relay'), isNull);
    expect(p.unknown('awya'), contains('awya'));
    expect(const Projects().shows(['docs'], 'ops'), isFalse); // a folder that marks no projects
    expect(const Projects().unknown('ops'), isNull);
    expect(parseProjectAliases(['project_aliases: [away-team=away, "a = b"]']), {'away-team': 'away', 'a': 'b'});
  });

  test('tasks come from the .nvimos folder, filtered by project; a toggles all; new tasks land there', () async {
    final (code, plan) = await sharedPlanning();
    final nvim = await TestNvim.start(cwd: code);
    await nvim.connect().then((r) => r.close());
    final s = Session(port: nvim.port);
    await s.connect();
    final ws = Workspace(s);
    await until(() => ws.loaded);

    expect(ws.tracking!.elsewhere, isTrue);
    expect(ws.project, 'frontend');
    // TASK-2 is nvim-config's; TASK-7 has no project label, so it is shared.
    expect(ws.tasks.map((t) => t.id), ['TASK-1', 'TASK-7']);
    expect(ws.changes.map((c) => c.id), ['ui']);
    expect(ws.absolute('backlog/x.md'), '${plan.path.replaceAll('\\', '/')}/backlog/x.md');
    expect(ws.fullPath('backlog/x.md'), ws.absolute('backlog/x.md'));
    expect(ws.fullPath('C:/abs/y.md'), 'C:/abs/y.md');

    ws.setProjectOnly(false);
    expect(ws.tasks.map((t) => t.id), ['TASK-1', 'TASK-2', 'TASK-7']);
    expect(ws.changes.length, 3); // lua has no task: its Tags line puts it in nvim-config
    ws.setProjectOnly(true);

    // Numbers are shared across projects; the new task gets the project label.
    final (err, id) = await ws.createTask(title: 'new one');
    expect(err, isNull);
    expect(id, 'TASK-8');
    final file = File('${plan.path}/backlog/tasks/task-8 - new-one.md');
    expect(file.existsSync(), isTrue, reason: 'created in the planning folder');
    expect(await file.readAsString(), contains('project:frontend'));
    expect(Directory('${code.path}/backlog').existsSync(), isFalse);
    expect(ws.tasks.map((t) => t.id), contains('TASK-8'));

    ws.dispose();
    s.dispose();
    await nvim.stop();
  });
}
