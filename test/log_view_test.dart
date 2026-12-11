import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/local/browser.dart';
import 'package:nvimos_poc/state/action_failure.dart';
import 'package:nvimos_poc/state/action_queue.dart';
import 'package:nvimos_poc/state/log_state.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/auto_status.dart';
import 'package:nvimos_poc/tasks/workspace.dart';
import 'package:nvimos_poc/ui/log_view.dart';
import 'support/tooltip_semantics.dart';

void main() {
  test('a notice shown before the Log existed (before connecting) is in it', () {
    final session = Session();
    session.notices.show('no Neovim at 127.0.0.1:6666');
    session.notices.record('note before connecting');
    final log = LogState(session);
    expect([for (final e in log.entries) (e.title, e.error)],
        [('note before connecting', false), ('no Neovim at 127.0.0.1:6666', true)]);
    session.notices.dismiss();
    log.dispose();
  });

  testWidgets('a log row opens to its detail', (tester) async {
    final log = LogState(Session());
    addTearDown(log.dispose);
    log.addScan(const ScanReport(
      directory: 'C:/fake',
      depth: 3,
      visited: 4,
      found: 1,
      skipped: 2,
      elapsed: Duration(milliseconds: 20),
      slowest: [],
      widest: [],
      stopped: false,
    ));

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LogView(log: log))));
    expect(find.textContaining('scanned C:/fake'), findsOneWidget);
    await tester.tap(find.textContaining('scanned C:/fake'));
    await tester.pump();
    expect(find.textContaining('origin: RepoBrowser.scan'), findsOneWidget);
    await expectTooltipsInSemantics(tester);
  });

  testWidgets('a completion row opens the task; Copy session puts the lines on the clipboard', (tester) async {
    final ws = Workspace(Session());
    final log = LogState(Session())..watch(ws);
    addTearDown(() {
      log.dispose();
      ws.dispose();
    });
    ws.autoStatus.value = const AutoStatus('TASK-9', 'Needs Test', 'Done');
    String? opened;
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LogView(log: log, onOpenTask: (id) => opened = id))));
    await tester.tap(find.text('TASK-9 completed'));
    await tester.pump();
    expect(find.textContaining('every box was ticked'), findsOneWidget);
    await tester.tap(find.text('Open TASK-9'));
    expect(opened, 'TASK-9');
    await tester.tap(find.byIcon(Icons.copy));
    expect(copied, contains('TASK-9 completed (status: Needs Test -> Done)'));
    await expectTooltipsInSemantics(tester);
  });

  // DeepSeek's review, 2026-12-10: the queue keeps 200 reports; the Log read by count and stopped.
  test('actions past the queue\'s 200 still reach the Log; a failed one is one line, not two', () {
    final session = Session();
    final log = LogState(session);
    addTearDown(log.dispose);
    final q = session.actions;
    void report(ActionResult r) {
      q.reports.add(r);
      if (q.reports.length > 200) q.reports.removeAt(0);
      q.reportsChanged.value++;
    }

    for (var i = 0; i < 205; i++) {
      report(ActionResult('stage $i', null));
    }
    expect(log.entries.first.title, 'stage 204: done');
    expect(log.entries.where((e) => e.title.startsWith('stage ')).length, 200); // the Log keeps 200
    report(const ActionResult('commit', 'nothing to commit',
        failure: ActionFailure(summary: 'nothing to commit', detail: 'nothing to commit\ncommand: git commit')));
    session.notices.show('nothing to commit', detail: 'nothing to commit');
    expect(log.entries.where((e) => e.title == 'nothing to commit').length, 1);
    session.notices.show('Folder not found');
    expect(log.entries.first.title, 'Folder not found');
  });

  // The user, 2026-12-10: every message the UI shows is in the Log too, and the verify runs read it.
  test('a notice and a note shown at the bottom are both in the Log, a repeat twice', () {
    final session = Session();
    final log = LogState(session);
    addTearDown(log.dispose);
    session.notices.show('Folder not found: C:/gone', detail: 'trace');
    session.notices.show('Folder not found: C:/gone', detail: 'trace');
    session.notices.record('Rebased feature onto main');
    expect(log.entries.map((e) => e.title), ['Rebased feature onto main', 'Folder not found: C:/gone', 'Folder not found: C:/gone']);
    expect(log.entries.last.error, isTrue);
    expect(log.entries.last.detail, 'trace');
    expect(log.entries.first.error, isFalse);
  });
}
