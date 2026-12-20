@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart' show LineEdit;
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/edits.dart';
import 'package:nvimos_poc/tasks/model.dart';
import 'package:nvimos_poc/tasks/parse.dart';
import 'package:nvimos_poc/tasks/workspace.dart';

import 'session_test.dart' show until;
import 'support/nvim.dart';
import 'support/temp_dirs.dart';

/// Recording due dates (OpenSpec change `ops-deadlines`, TASK-293): reading `due_date:` and `Due:`,
/// and the line edits that set and clear them.

Task task(List<String> front) => parseTask('backlog/tasks/task-1 - a.md', ['---', 'id: TASK-1', ...front, '---', '', 'body']);

Change change(List<String> proposal) =>
    parseChanges({'openspec/changes/x/proposal.md': proposal}, const {}).single;

List<String> after(List<String> lines, LineEdit? e) => applyEdits(lines, [e!]);

void main() {
  test('a day is YYYY-MM-DD and exists; anything else is no date', () {
    expect(parseDay('2027-01-24'), DateTime(2027, 1, 24));
    for (final bad in ['next friday', '2026-02-30', '2026-13-01', '2027-1-4', '2027-01-24 12:00', '']) {
      expect(parseDay(bad), isNull, reason: bad);
    }
  });

  test('a task reads due_date, quoted or not; a bad value is kept and is no date', () {
    expect(task(["due_date: '2027-01-24'"]).due, DateTime(2027, 1, 24));
    expect(task(['due_date: 2027-01-24']).due, DateTime(2027, 1, 24));
    final bad = task(['due_date: next friday']);
    expect(bad.due, isNull);
    expect(bad.dueRaw, 'next friday');
    expect(task(['due_date:']).dueRaw, '');
    expect(task([]).due, isNull);
  });

  test('a proposal reads Due: in its header only', () {
    expect(change(['# X', '', 'Status: To Do', 'Due: 2027-01-24', '', '## Why']).due, DateTime(2027, 1, 24));
    final prose = change(['# X', '', 'Status: To Do', '', '## Why', '', 'Due: 2027-01-24']);
    expect(prose.dueLine, -1);
    expect(change(['# X', '', '```', 'Due: 2027-01-24', '```']).due, isNull);
  });

  test('a task: the line is added before ---, replaced in place, and taken out', () {
    final t = task(['status: To Do']);
    final added = after(t.lines, taskDueEdit(t, '2027-01-24'));
    expect(added, ['---', 'id: TASK-1', 'status: To Do', "due_date: '2027-01-24'", '---', '', 'body']);
    final dated = parseTask(t.path, added);
    expect(after(added, taskDueEdit(dated, '2027-02-01'))[3], "due_date: '2027-02-01'");
    expect(after(added, taskDueEdit(dated, '')), t.lines);
    expect(taskDueEdit(dated, '2027-01-24'), isNull, reason: 'the same day: nothing to write');
    expect(taskDueEdit(t, ''), isNull, reason: 'no date to take out');
    expect(taskDueEdit(dated, '2027-02-01')!.expect, ["due_date: '2027-01-24'"]);
    expect(taskDueEdit(t, '2027-01-24')!.expect, ['---']);
  });

  test('a proposal: above a wrapped Status line, in place, and out again', () {
    final lines = ['# X', '', 'Status: To Do (backlog TASK-1); the rest of', 'the sentence.', '', '## Why'];
    final added = after(lines, changeDueEdit(change(lines), '2027-01-24'));
    expect(added, ['# X', '', 'Due: 2027-01-24', 'Status: To Do (backlog TASK-1); the rest of', 'the sentence.', '', '## Why']);
    expect(change(added).status, 'To Do');
    expect(after(added, changeDueEdit(change(added), '2027-03-01'))[2], 'Due: 2027-03-01');
    expect(after(added, changeDueEdit(change(added), '')), lines);
  });

  test('a proposal without Status or Milestone gets a paragraph, and loses it without a trace', () {
    final lines = ['# X', '', 'Some words.'];
    final added = after(lines, changeDueEdit(change(lines), '2027-01-24'));
    expect(added, ['# X', '', 'Due: 2027-01-24', '', 'Some words.']);
    expect(after(added, changeDueEdit(change(added), '')), lines);
  });

  test('on disk: only the date line changes, a bad value stays, and a changed file is refused', () async {
    final repo = await makeRepo();
    Future<File> w(String p, String s) async =>
        (await File('${repo.path}/$p').create(recursive: true)).writeAsString(s);
    const one = '---\nid: TASK-1\ntitle: one\nstatus: To Do\n---\n\nbody\n';
    const bad = '---\nid: TASK-2\ntitle: two\nstatus: To Do\ndue_date: next friday\n---\n';
    const proposal = '# P\n\nStatus: To Do\n\n## Why\n\nWords.\n';
    final f1 = await w('backlog/tasks/task-1 - one.md', one);
    final f2 = await w('backlog/tasks/task-2 - two.md', bad);
    final p = await w('openspec/changes/p/proposal.md', proposal);

    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_appdata_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    final s = Session();
    addTearDown(s.dispose);
    addTearDown(s.disconnect);
    await s.openFolder(repo.path);
    final ws = Workspace(s);
    addTearDown(ws.dispose);
    await until(() => ws.loaded && !ws.loading);

    expect(ws.error, isNull);
    expect(ws.task('TASK-2')!.due, isNull);
    expect(await f2.readAsString(), bad);

    expect(await ws.setTaskDue(ws.task('TASK-1')!, '2027-01-24'), isNull);
    expect(await f1.readAsString(), one.replaceFirst('status: To Do\n', "status: To Do\ndue_date: '2027-01-24'\n"));
    expect(ws.task('TASK-1')!.due, DateTime(2027, 1, 24));
    expect(await ws.setTaskDue(ws.task('TASK-1')!, ''), isNull);
    expect(await f1.readAsString(), one);

    expect(await ws.setChangeDue(ws.changes.single, '2027-01-24'), isNull);
    expect(await p.readAsString(), proposal.replaceFirst('Status:', 'Due: 2027-01-24\nStatus:'));

    // Changed meanwhile: the line the app read is gone, so nothing is written over.
    final stale = ws.task('TASK-1')!;
    final other = one.replaceFirst('title: one\n', 'title: one\nlabels: []\n');
    await f1.writeAsString(other);
    expect(await ws.setTaskDue(stale, '2027-01-24'), isNotNull);
    expect(await f1.readAsString(), other);
  });
}
