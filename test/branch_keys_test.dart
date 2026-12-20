@Tags(['integration'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/pr_view.dart';
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/shown_stack.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/nvim.dart';
import 'support/pump_until.dart';

/// Shift+C in the whole window: Changes mode, the branch switcher focused, its list open.
/// Neovim runs in real time (runAsync); the widgets on the test clock.
void main() {
  testWidgets('Shift+C (also from Help) opens the branch switcher of Changes; gi goes to its input', (t) async {
    requireBackendPlugin();

    final (nvim, s) = (await t.runAsync(() async {
      final repo = await makeRepo();
      await git(repo, ['branch', 'dev']);
      final nvim = await TestNvim.start(cwd: repo);
      await nvim.connect().then((r) => r.close());
      final s = Session(port: nvim.port);
      await s.connect();
      return (nvim, s);
    }))!;
    await t.binding.setSurfaceSize(const Size(1400, 900));
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    // A fixed time, only before a check that something did not happen: waiting for it would pass early.
    Future<void> settle() async {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 100)); // the post-frame callbacks and the list chain over frames
      await t.pump(const Duration(milliseconds: 100));
    }

    Future<void> shiftC() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyC, character: 'C');
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }

    int shown() => t.widget<ShownStack>(find.byType(ShownStack)).index;
    String? focused() => FocusManager.instance.primaryFocus?.debugLabel;
    bool listOpen() => find.text('dev').evaluate().isNotEmpty;

    await t.pump();
    final pr = t.widget<PrView>(find.byType(PrView, skipOffstage: false)).state!;
    await pumpUntil(t, () => !pr.loading && pr.branches != null && focused() != null);
    await t.sendKeyEvent(LogicalKeyboardKey.slash, character: '?');
    await t.pump();
    expect(shown(), Mode.help.index);

    await shiftC(); // from Help too
    await pumpUntil(t, () => shown() == Mode.changes.index && focused() == 'branch switcher' && listOpen());
    expect(shown(), Mode.changes.index);
    expect(focused(), 'branch switcher');
    expect(find.text('dev'), findsOneWidget); // the list is open

    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft); // Alt+2: Changes again, the keyboard on its list
    await t.sendKeyEvent(LogicalKeyboardKey.digit2);
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await pumpUntil(t, () => focused() != 'branch switcher' && !listOpen());
    await settle();
    expect(focused(), isNot('branch switcher'));
    expect(find.text('dev'), findsNothing); // the focus loss closed the list

    await t.sendKeyEvent(LogicalKeyboardKey.keyG, character: 'g'); // gi: go to the input, as in Pull request
    await t.sendKeyEvent(LogicalKeyboardKey.keyI, character: 'i');
    await pumpUntil(t, () => focused() == 'branch switcher');
    await settle();
    expect(focused(), 'branch switcher');
    expect(find.text('dev'), findsNothing); // the input, not the list

    // Escape with the list already closed: labelled Changes list, not the unlabeled modal scope.
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await pumpUntil(t, () => focused() == 'changes');
    expect(focused(), 'changes');
    final afterEscape = shown();
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.bracketRight);
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await pumpUntil(t, () => shown() != afterEscape);
    expect(shown(), isNot(afterEscape)); // Alt+] still switches modes

    await t.pumpWidget(const SizedBox());
    await t.runAsync(() async {
      s.dispose();
      await nvim.stop();
    });
  });
}
