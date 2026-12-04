import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/browser.dart';
import 'package:nvimos_poc/tasks/model.dart';
import 'package:nvimos_poc/tasks/parse.dart';
import 'package:nvimos_poc/tasks/workspace.dart';

void main() {
  late Session s;
  late Workspace ws;
  late TaskBrowser browser;

  setUp(() {
    s = Session();
    ws = Workspace(s); // not connected: load() does nothing
    var n = 0;
    Task task(String labels) =>
        parseTask('backlog/tasks/task-${++n} - t.md', ['---', 'id: TASK-$n', 'title: t$n', 'labels: [$labels]', '---']);
    // TASK-2 has both labels, so grouped by label it shows in two groups.
    ws.tasks = [task('a'), task('a, b'), task('b')];
    browser = TaskBrowser(ws, lastSeen: () => DateTime(2000));
    browser.view = TView.tasks;
    browser.groupBy = 'label';
  });

  tearDown(() {
    browser.dispose();
    ws.dispose();
    s.dispose();
  });

  List<int> items() => [for (var i = 0; i < browser.rows().length; i++) if (!browser.rows()[i].isHeader) i];

  test('a click on the second showing of an item steps on from that row, not from its first showing', () {
    final rows = browser.rows();
    final shown = items().where((i) => rows[i].key == 'TASK-2').toList();
    expect(shown.length, 2, reason: 'TASK-2 is in groups a and b');

    browser.toggle('TASK-2', row: shown.last);
    expect(browser.currentRow(), shown.last);
    final next = browser.move(1);
    expect(next, greaterThan(shown.last), reason: 'the wheel goes on from the clicked row');
    expect(browser.selected, 'TASK-3');

    browser.toggle('TASK-2', row: shown.last);
    expect(browser.move(-1), lessThan(shown.last));
  });

  test('only one row is current, however the item was picked', () {
    final rows = browser.rows();
    final shown = items().where((i) => rows[i].key == 'TASK-2').toList();
    for (final row in shown) {
      browser.select('TASK-2', row: row);
      final lit = [for (final i in items()) if (browser.selected == rows[i].key && browser.currentRow() == i) i];
      expect(lit, [row]);
    }
    // Picked by key alone (a link, a reload): the first showing.
    browser.select('TASK-2');
    expect(browser.currentRow(), shown.first);
    // Stepping always lands on one row, and the key and the row agree.
    for (var k = 0; k < 6; k++) {
      final at = browser.move(1)!;
      expect(browser.currentRow(), at);
      expect(rows[at].key, browser.selected);
    }
  });

  test('clicking the open item on its other row moves the highlight, the same row closes it', () {
    final rows = browser.rows();
    final shown = items().where((i) => rows[i].key == 'TASK-2').toList();
    browser.toggle('TASK-2', row: shown.first);
    browser.toggle('TASK-2', row: shown.last);
    expect(browser.selected, 'TASK-2');
    expect(browser.currentRow(), shown.last);
    browser.toggle('TASK-2', row: shown.last);
    expect(browser.selected, isNull);
  });
}
