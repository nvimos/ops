// The fields `make test-interactive`'s verify cases read from the status file: a dialog's words and
// the button with the keyboard, the focused field's text, and the repository status.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/ui/confirm_dialog.dart';
import 'package:nvimos_poc/ui/interactive_snapshot.dart';

void main() {
  testWidgets('a dialog: its words, and the button with the keyboard', (t) async {
    late BuildContext context;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      context = c;
      return const Scaffold(body: Text('behind'));
    })));
    expect(interactiveSnapshot(null)['dialogOpen'], isFalse);

    confirm(context, title: 'Switch to feature?', text: 'local.cfg', okLabel: 'Switch', keep: true);
    await t.pumpAndSettle();
    final open = interactiveSnapshot(null);
    expect(open['dialogOpen'], isTrue);
    expect(open['dialog'], containsAll(<String>['Switch to feature?', 'local.cfg', 'Cancel', 'Switch']));
    expect(open['dialog'], isNot(contains('behind')));
    expect(open['focusLabel'], 'Cancel');
  });

  testWidgets('a dialog without a default button names none', (t) async {
    late BuildContext context;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    })));
    confirm(context, title: 'Drop?', text: 'a.txt', okLabel: 'Drop');
    await t.pumpAndSettle();
    expect(interactiveSnapshot(null)['focusLabel'], '');
  });

  testWidgets('the focused field and the status', (t) async {
    final controller = TextEditingController(text: 'why?');
    addTearDown(controller.dispose);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: TextField(controller: controller, autofocus: true))));
    await t.pump();
    final status = Status({
      'branch': 'main',
      'files': [
        {'path': 'a.txt', 'staged': true},
      ],
    });
    final s = interactiveSnapshot(status);
    expect(s['probe'], interactiveProbeVersion);
    expect(s['input'], 'why?');
    expect(s['branch'], 'main');
    expect(s['statusRead'], isTrue);
    expect(s['files'], [
      {'path': 'a.txt', 'staged': true, 'unstaged': false, 'untracked': false},
    ]);
    expect(interactiveSnapshot(null)['statusRead'], isFalse);
    expect(s['tasks'], isEmpty);
    final withTasks = interactiveSnapshot(null, tasks: [
      {'id': 'TASK-1', 'verify': [1, 2]},
    ]);
    expect(withTasks['tasks'], [
      {'id': 'TASK-1', 'verify': [1, 2]},
    ]);
    expect(s['notice'], '');
    expect(interactiveSnapshot(null, notice: 'Could not start X')['notice'], 'Could not start X');
    expect(s['log'], isEmpty);
    final line = {'time': '12:00:00', 'title': 'Folder not found', 'error': true, 'detail': ''};
    expect(interactiveSnapshot(null, log: [line])['log'], [line]);
  });

  testWidgets('the words on screen, Text and SelectableText', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          Text('detached at origin/feature'),
          SelectableText('no Neovim listening on 127.0.0.1:1'),
        ]),
      ),
    ));
    final texts = (interactiveSnapshot(null)['texts'] as List).cast<String>();
    expect(texts, contains('detached at origin/feature'));
    expect(texts, contains('no Neovim listening on 127.0.0.1:1'));
  });

  testWidgets('an offstage child is not on screen', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Stack(children: [
        Text('shown'),
        Offstage(offstage: true, child: Text('hidden')),
      ]),
    ));
    final texts = (interactiveSnapshot(null)['texts'] as List).cast<String>();
    expect(texts, contains('shown'));
    expect(texts, isNot(contains('hidden')));
  });

  testWidgets('a word on screen carries the box the pointer clicks', (t) async {
    await t.pumpWidget(const MaterialApp(home: Center(child: Text('Click me'))));
    final boxes = (interactiveSnapshot(null)['boxes'] as List).cast<Map>();
    final box = boxes.firstWhere((b) => b['t'] == 'Click me');
    expect(box['w'], greaterThan(0));
    expect(box['h'], greaterThan(0));
    expect(box['x'], greaterThanOrEqualTo(0));
    expect(box['y'], greaterThanOrEqualTo(0));
  });
}
