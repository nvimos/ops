import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/browser.dart';
import 'package:nvimos_poc/tasks/model.dart';
import 'package:nvimos_poc/tasks/parse.dart';
import 'package:nvimos_poc/tasks/sorter.dart';
import 'package:nvimos_poc/tasks/workspace.dart';
import 'package:nvimos_poc/ui/tasks/rows.dart';
import 'package:nvimos_poc/ui/theme.dart';

Task task(int n, String title, {String status = 'To Do', String priority = '', int done = 0, int checks = 0}) =>
    parseTask('backlog/tasks/task-$n - t.md', [
      '---',
      'id: TASK-$n',
      'title: $title',
      'status: $status',
      if (priority.isNotEmpty) 'priority: $priority',
      '---',
      '',
      '## Acceptance Criteria',
      for (var i = 0; i < checks; i++) '- [${i < done ? 'x' : ' '}] #${i + 1} check $i',
    ], mtime: DateTime(2026, 1, n));

void main() {
  late Session s;
  late Workspace ws;
  late TaskBrowser b;

  setUp(() {
    s = Session();
    ws = Workspace(s);
    ws.tasks = [
      task(2, 'Bravo', status: 'Done', priority: 'low', done: 1, checks: 1),
      task(10, 'alpha', priority: 'high', checks: 2),
      task(3, 'Charlie', status: 'In Progress', done: 1, checks: 2),
    ];
    b = TaskBrowser(ws, lastSeen: () => DateTime(2000));
    b.showStatus(null); // all tasks, Done too
    b.setGroupBy('label'); // one group ("No label"), so the order is the sort's alone
    addTearDown(() {
      b.dispose();
      ws.dispose();
      s.dispose();
    });
  });

  List<String> ids() => [for (final r in b.rows()) if (!r.isHeader) r.key as String];

  test('a column sorts A to Z first; the same column again reverses', () {
    final c = b.taskCols;
    b.taskSort.sortBy(c.title);
    expect(ids(), ['TASK-10', 'TASK-2', 'TASK-3']);
    b.taskSort.sortBy(c.title);
    expect(ids(), ['TASK-3', 'TASK-2', 'TASK-10']);
    b.taskSort.sortBy(c.id);
    expect(ids(), ['TASK-2', 'TASK-3', 'TASK-10'], reason: 'by number, not as text');
    b.taskSort.sortBy(c.priority);
    expect(ids(), ['TASK-10', 'TASK-2', 'TASK-3'], reason: 'high, low, none');
    b.taskSort.sortBy(c.status);
    expect(ids().first, 'TASK-10', reason: 'To Do comes before In Progress and Done');
    expect(ids().last, 'TASK-2');
    b.taskSort.sortBy(c.checks);
    expect(ids(), ['TASK-10', 'TASK-3', 'TASK-2'], reason: '0 of 2, 1 of 2, 1 of 1');
    b.taskSort.sortBy(c.checks);
    expect(ids(), ['TASK-2', 'TASK-3', 'TASK-10']);
  });

  test('the sort button cycles only its own modes, not the column-only ones', () {
    final seen = <String>{};
    for (var i = 0; i < 8; i++) {
      b.taskSort.cycle();
      seen.add(b.taskSort.mode.word);
    }
    expect(seen, {'name', 'modified', 'created', 'length'});
  });

  test('views without a sort before keep their order until a label is clicked', () {
    for (final s in [b.inboxSort, b.specSort, b.legacySort, b.milestoneSort]) {
      expect(s.mode.label, 'As listed');
    }
    final listed = Sorter<int>([Sorter.asListed()], descending: true);
    expect(listed.sorted([3, 1, 2]), [3, 1, 2], reason: 'either way round, the incoming order');
    listed.dispose();
  });

  testWidgets('every view has its labels; a click on one sorts, a second reverses', (t) async {
    Future<void> show(TView v) async {
      b.showView(v);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: SizedBox(width: 900, child: listColumns(b))),
      ));
    }

    const labels = {
      TView.tasks: ['Pri', 'ID', 'St', 'Title', 'Checks'],
      TView.changes: ['St', 'Title', 'Task', 'Archived', 'Checks'],
      TView.inbox: ['ID', 'Title', 'Reason'],
      TView.specs: ['Requirement', 'Scenarios', 'Changes'],
      TView.legacy: ['Done', 'Text', 'Section'],
      TView.milestones: ['Milestone', 'Date', 'Changes', 'Done'],
    };
    for (final MapEntry(key: v, value: names) in labels.entries) {
      await show(v);
      for (final n in names) {
        expect(find.text(n), findsOneWidget, reason: '$v: $n');
      }
    }

    await show(TView.tasks);
    await t.tap(find.text('Title'));
    await t.pump();
    expect(identical(b.taskSort.mode, b.taskCols.title), isTrue);
    expect(b.taskSort.descending, isFalse);
    expect(find.byIcon(Icons.arrow_upward), findsOneWidget, reason: 'the sorted column shows its direction');
    await t.tap(find.text('Title'));
    await t.pump();
    expect(b.taskSort.descending, isTrue);
    expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
    expect(ids(), ['TASK-3', 'TASK-2', 'TASK-10']);

    await show(TView.milestones);
    await t.tap(find.text('Milestone'));
    await t.pump();
    expect(identical(b.milestoneSort.mode, b.milestoneCols.name), isTrue);
  });

  test('sortBy on a sorter alone', () {
    final m = SortMode<int>('By value', 'value', Icons.tag, (a, b) => a.compareTo(b), cycles: false);
    final sorter = Sorter<int>([Sorter.asListed(), m], descending: true);
    sorter.sortBy(m);
    expect(sorter.sorted([2, 3, 1]), [1, 2, 3]);
    sorter.sortBy(m);
    expect(sorter.sorted([2, 3, 1]), [3, 2, 1]);
    sorter.dispose();
  });
}
