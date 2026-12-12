import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/theme.dart';
import 'package:nvimos_poc/ui/ui_dump.dart';

void main() {
  testWidgets('panes, columns and what is on screen only', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              const SizedBox(width: 200, child: UiRegion('facets', child: Column(children: [Text('Inbox'), Icon(Icons.add)]))),
              Expanded(
                child: UiRegion(
                  'list',
                  child: ListView(
                    children: [
                      for (var i = 0; i < 200; i++)
                        SizedBox(height: 40, child: Row(children: [Text('TASK-$i'), const SizedBox(width: 100), Text('title $i')])),
                    ],
                  ),
                ),
              ),
              const Offstage(child: Text('hidden')),
              const UiDumpSkip(child: Text('skipped')),
            ],
          ),
        ),
      ),
    );
    final text = dumpUi(header: ['Mode: Tasks']);
    expect(text, startsWith('Mode: Tasks\n'));
    expect(text, contains('[facets]\n  Inbox\n'));
    expect(text, contains('TASK-0  |  title 0'));
    expect(text, contains('TASK-14  |  title 14')); // the last row in the 600 px window
    expect(text, isNot(contains('TASK-15'))); // built below the fold, not on screen
    expect(text, isNot(contains('hidden')));
    expect(text, isNot(contains('skipped')));
    expect(text.runes.where((c) => c >= 0xE000 && c <= 0xF8FF), isEmpty);
  });

  testWidgets('a widget inside a sentence keeps its place', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: 'a script ('),
                WidgetSpan(child: Padding(padding: EdgeInsets.all(2), child: Text('tool/x.dart'))),
                TextSpan(text: ') writes'),
              ],
            ),
          ),
        ),
      ),
    );
    expect(dumpUi(), '[screen]\n  a script (tool/x.dart) writes');
  });

  testWidgets('the status bar button copies the header and the screen', (t) async {
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    // never connected: no sockets on the fake clock
    final s = Session(port: 1, prefs: Prefs.memory());
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await t.pump();
    await t.tap(find.byIcon(Icons.content_copy));
    await t.pump();
    expect(copied, contains('Focus: '));
    expect(copied, contains('Mode: Pull request'));
    expect(copied, contains('[status bar]'));
    expect(copied, contains('not connected'));
    expect(find.textContaining('Copied the UI state'), findsOneWidget);
    expect(s.notices.toString(), isNotEmpty);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 4));
    s.dispose();
  });
}
