import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/browser.dart';
import 'package:nvimos_poc/tasks/day_clock.dart';
import 'package:nvimos_poc/tasks/deadlines.dart';
import 'package:nvimos_poc/tasks/model.dart';
import 'package:nvimos_poc/tasks/parse.dart';
import 'package:nvimos_poc/tasks/workspace.dart';

/// The Deadlines facet's data (OpenSpec change `ops-deadlines`, TASK-294): what is listed, in which
/// group, and the day moving on.

String ymd(DateTime d) => fmtDate(d);

void main() {
  var now = DateTime(2026, 12, 8, 23, 59);
  late Session s;
  late Workspace ws;
  late TaskBrowser b;

  DateTime day(int from) => DateTime(2026, 12, 8 + from);

  Task task(int n, int? due, {String status = 'To Do', String path = 'backlog/tasks', String? raw}) => parseTask(
    '$path/task-$n - t.md',
    ['---', 'id: TASK-$n', 'title: task $n', 'status: $status', if (due != null) "due_date: '${ymd(day(due))}'", ?raw, '---'],
  );

  Change change(String id, int due, {String status = 'To Do', bool archived = false}) => parseChanges({
    'openspec/changes/${archived ? 'archive/2026-01-01-' : ''}$id/proposal.md': [
      '# $id',
      '',
      'Status: $status',
      'Due: ${ymd(day(due))}',
    ],
  }, const {}).single;

  setUp(() {
    now = DateTime(2026, 12, 8, 23, 59);
    s = Session();
    ws = Workspace(s);
    b = TaskBrowser(ws, lastSeen: () => DateTime(2000), now: () => now);
    b.showView(TView.deadlines);
    addTearDown(() {
      b.dispose();
      ws.dispose();
      s.dispose();
    });
  });

  List<String> listed() => [for (final r in b.rows()) r.isHeader ? '# ${r.title}' : (r.data! as Deadline).id];

  test('what is coming: soonest first, in groups, empty groups left out', () {
    ws.tasks = [task(1, 1), task(2, null)];
    ws.changes = [change('three-weeks', 21)];
    ws.milestoneFiles = [Milestone('Q1', day(113), id: 'm-3'), Milestone('none', null, id: 'm-4')];
    expect(listed(), ['# Next 7 days', 'TASK-1', '# Next 30 days', 'three-weeks', '# Later', 'm-3']);
    expect(b.navDeadlines().count, 1);
    expect([for (final d in b.deadlines) d.kind], [DueKind.task, DueKind.proposal, DueKind.milestone]);
  });

  test('the borders of the groups', () {
    expect(
      [for (final n in [-1, 0, 1, 7, 8, 30, 31]) dueGroup(n)],
      ['Overdue', 'Today', 'Next 7 days', 'Next 7 days', 'Next 30 days', 'Next 30 days', 'Later'],
    );
    expect(daysUntil(DateTime(2027, 3, 29), DateTime(2027, 3, 27)), 2, reason: 'across the clock change');
  });

  test('what was missed is first, under Overdue, and counted', () {
    ws.tasks = [task(1, 0), task(2, -7), task(3, 8)];
    expect(listed().take(2), ['# Overdue', 'TASK-2']);
    expect(b.navDeadlines().count, 2);
  });

  test('finished work, archived proposals and completed milestones are no deadlines', () {
    ws.tasks = [
      task(1, -1, status: 'Done'),
      task(2, -1, status: 'Dropped'),
      task(3, -1, path: 'backlog/archive/tasks'),
    ];
    ws.changes = [change('old', -1, archived: true), change('done', -1, status: 'Done'), change('no', -1, status: 'Dropped')];
    ws.milestoneFiles = [Milestone('was', day(-1), id: 'm-0', completed: true)];
    expect(b.deadlines, isEmpty);
    expect(b.emptyText, contains('Due menu'));
  });

  test('a proposal and its task each show their own date', () {
    ws.allTasks = ws.tasks = [task(1, 3), task(2, null)];
    ws.changes = [change('a', 5, status: 'To Do (backlog TASK-1)'), change('b', 6, status: 'To Do (backlog TASK-2)')];
    expect([for (final d in b.deadlines) d.id], ['TASK-1', 'a', 'b']);
  });

  test('a bad value is not listed', () {
    ws.tasks = [task(1, null, raw: 'due_date: next friday')];
    expect(b.deadlines, isEmpty);
  });

  test('the filter narrows the list, and a cursor move keeps the derived list', () {
    ws.tasks = [task(1, 1), task(2, 2)];
    final all = b.deadlines;
    b.move(1);
    b.move(1);
    expect(b.selected, 'TASK-2');
    expect(identical(b.deadlines, all), isTrue);
    b.setQuery('task 2');
    expect(listed(), ['# Next 7 days', 'TASK-2']);
  });

  test('past midnight the groups and the count are right, without a reload', () {
    ws.tasks = [task(1, 0), task(2, 8)];
    var notices = 0;
    b.addListener(() => notices++);
    expect(listed(), ['# Today', 'TASK-1', '# Next 30 days', 'TASK-2']);
    expect(b.navDeadlines().count, 1);
    b.clock.check();
    expect(notices, 0, reason: 'the same day is no news');
    now = DateTime(2026, 12, 9, 0, 0, 30);
    b.clock.check();
    expect(notices, 1);
    expect(listed(), ['# Overdue', 'TASK-1', '# Next 7 days', 'TASK-2']);
    expect(b.navDeadlines().count, 2);
  });

  testWidgets('the clock looks again every minute', (t) async {
    var at = DateTime(2026, 12, 8, 23, 59, 30);
    final clock = DayClock(now: () => at)..start();
    at = DateTime(2026, 12, 9, 0, 0, 30);
    await t.pump(DayClock.every);
    expect(clock.value, DateTime(2026, 12, 9));
    clock.dispose();
  });
}
