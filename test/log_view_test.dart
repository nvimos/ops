import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/local/browser.dart';
import 'package:nvimos_poc/state/log_state.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/auto_status.dart';
import 'package:nvimos_poc/tasks/workspace.dart';
import 'package:nvimos_poc/ui/log_view.dart';
import 'support/tooltip_semantics.dart';

void main() {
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
}
