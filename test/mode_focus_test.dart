// TASK-247: a mode switch (Alt+[ / Alt+], Alt+1..9, a rail click, the wheel) gives the keyboard to
// the mode shown, never the rail, and a mode switched back to gets the element it had when it was left.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/changes_view.dart';
import 'package:nvimos_poc/ui/mode_rail.dart' show Mode, ModeRail, ModeText;
import 'package:nvimos_poc/ui/settings_view.dart';
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'pr_task_jump_test.dart' show FakeBackend;
import 'shell_modes_test.dart' show alt;
import 'support/temp_dirs.dart';
import 'support/view_backend.dart';

void main() {
  Mode mode(WidgetTester t) => t.widget<ModeRail>(find.byType(ModeRail)).mode;

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  FocusNode node(String label) =>
      FocusManager.instance.rootScope.descendants.firstWhere((n) => n.debugLabel == label);

  String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

  Future<Session> mount(WidgetTester t, Mode m) async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_mode_focus_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    final s = Session(port: 1)
      ..backend = m == Mode.tasks ? FakeBackend({}) : ViewBackend()
      ..conn = Conn.connected;
    await t.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await settle(t);
    t.widget<ModeRail>(find.byType(ModeRail)).onSelect(m);
    await settle(t);
    return s;
  }

  Future<void> unmount(WidgetTester t, Session s) async {
    await t.pumpWidget(const SizedBox());
    s.dispose();
    await t.pump(const Duration(seconds: 2));
  }

  // an element that is not the mode's default, so coming back to it is memory, not the fallback
  for (final (m, element) in [
    (Mode.changes, 'commit message'),
    (Mode.addIgnore, 'add and ignore filter'),
    (Mode.history, 'history search'),
    (Mode.tasks, 'tasks filter'),
    (Mode.repos, 'dirs'),
  ]) {
    testWidgets('$m: Alt+] goes into the next mode, Alt+[ back to $element', (t) async {
      final s = await mount(t, m);
      node(element).requestFocus();
      await settle(t);

      await alt(t, LogicalKeyboardKey.bracketRight);
      await settle(t);
      expect(mode(t), isNot(m));
      expect(focused(), isNot('rail'), reason: 'the keyboard is in the mode shown');
      expect(focused(), isNotNull);

      await alt(t, LogicalKeyboardKey.bracketLeft);
      await settle(t);
      expect((mode(t), focused()), (m, element));
      await unmount(t, s);
    });
  }

  testWidgets('Alt+N and a rail click remember too; the rail is never kept as the place', (t) async {
    final s = await mount(t, Mode.addIgnore);
    node('add and ignore filter').requestFocus();
    await settle(t);
    await alt(t, LogicalKeyboardKey.digit2); // Changes
    await settle(t);
    expect((mode(t), focused()), (Mode.changes, 'changes'), reason: 'first visit: the mode\'s own pane');
    t.widget<ModeRail>(find.byType(ModeRail)).onSelect(Mode.addIgnore);
    await settle(t);
    expect((mode(t), focused()), (Mode.addIgnore, 'add and ignore filter'));
    await alt(t, LogicalKeyboardKey.digit2);
    await settle(t);
    node('rail').requestFocus(); // Tab to the rail, then Alt+3: the rail is not Changes' place
    await alt(t, LogicalKeyboardKey.digit3);
    await settle(t);
    await alt(t, LogicalKeyboardKey.digit2);
    await settle(t);
    expect((mode(t), focused()), (Mode.changes, 'changes'));
    await unmount(t, s);
  });

  // The user's round of 2026-12-04: a mode switch, then a key, in the modes that failed it.

  Future<void> railTap(WidgetTester t, Mode m) async {
    await t.tap(find.descendant(of: find.byType(ModeRail), matching: find.byIcon(m.icon)));
    await settle(t);
  }

  for (final from in [Mode.repos, Mode.log]) {
    testWidgets('from $from (the crawler) to Tasks: the keys are in Tasks', (t) async {
      final s = await mount(t, from);
      await railTap(t, Mode.tasks);
      expect((mode(t), focused()), (Mode.tasks, 'tasks'), reason: 'a rail click');
      await railTap(t, from);
      await alt(t, LogicalKeyboardKey.digit5);
      await settle(t);
      expect((mode(t), focused()), (Mode.tasks, 'tasks'), reason: 'Alt+5');
      await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await settle(t);
      expect((mode(t), focused()), (Mode.tasks, 'tasks'), reason: 'j acts in Tasks, nothing else takes it');
      await unmount(t, s);
    });
  }

  testWidgets('a rail click into Changes, then j: the selection moves there', (t) async {
    final s = await mount(t, Mode.history);
    await railTap(t, Mode.changes);
    // the same path can be in both lists, so the list counts too
    (String?, bool) selected() {
      final st = t.state<ChangesViewState>(find.byType(ChangesView)).st;
      return (st.selected, st.selectedStaged);
    }

    final before = selected();
    await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await settle(t);
    expect(selected(), isNot(before));
    await unmount(t, s);
  });

  // bugs.md: Escape out of the picker left the keyboard where Alt+[ / Alt+] did nothing
  testWidgets('Pull request: Shift+P, Escape, Escape; Alt+] and Alt+[ still switch modes', (t) async {
    final s = await mount(t, Mode.pullRequest);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyP, character: 'P');
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await settle(t);
    expect(focused(), 'head picker');
    for (var i = 0; i < 2; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.escape); // the list closes, then the field is left
      await settle(t);
    }
    expect(focused(), allOf(isNotNull, isNot('head picker')), reason: 'out of the field, on a labelled place');

    await alt(t, LogicalKeyboardKey.bracketRight);
    await settle(t);
    expect(mode(t), isNot(Mode.pullRequest));
    await alt(t, LogicalKeyboardKey.bracketLeft);
    await settle(t);
    expect(mode(t), Mode.pullRequest);
    await unmount(t, s);
  });

  testWidgets('Settings: j scrolls its page, ? opens Help, / its search', (t) async {
    final s = await mount(t, Mode.tasks);
    await t.binding.setSurfaceSize(const Size(1400, 420)); // a page longer than the view
    await settle(t);
    await railTap(t, Mode.settings);
    expect(focused(), 'settings');
    ScrollPosition page() => t
        .state<ScrollableState>(find.descendant(
          of: find.descendant(of: find.byType(SettingsView), matching: find.byType(ListView)).first,
          matching: find.byType(Scrollable),
        ).first)
        .position;
    expect(page().maxScrollExtent, greaterThan(0));

    await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await settle(t);
    final down = page().pixels;
    expect(down, greaterThan(0), reason: 'j scrolls the page');
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await settle(t);
    expect(page().pixels, 0);
    await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await settle(t);
    expect(page().pixels, greaterThan(down), reason: 'Page Down: a view less one line');

    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.slash, character: '?');
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await settle(t);
    expect(mode(t), Mode.help, reason: '? is Help, not the search');
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.slash, character: '?');
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await settle(t);
    expect((mode(t), focused()), (Mode.settings, 'settings'), reason: '? again: back where it was');

    await t.sendKeyEvent(LogicalKeyboardKey.slash, character: '/');
    await settle(t);
    expect(focused(), 'settings search');
    await unmount(t, s);
  });

  testWidgets('Help: the arrows move between keys in view, Left and Right too', (t) async {
    final s = await mount(t, Mode.tasks);
    await railTap(t, Mode.help);
    String? key() => focused()?.startsWith('help key') == true ? focused() : null;
    void inView(String why) {
      final f = FocusManager.instance.primaryFocus!;
      expect(key(), isNotNull, reason: '$why: a key has the focus, not ${f.debugLabel}');
      final view = t.getRect(find.byElementPredicate((e) => e == Scrollable.of(f.context!).context));
      expect(view.top <= f.rect.top + .5 && f.rect.bottom <= view.bottom + .5, isTrue,
          reason: '$why: ${f.debugLabel} at ${f.rect} is in view $view');
    }

    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle(t);
    inView('Right from the mode');
    expect(key(), 'help key Alt+[]', reason: 'the first key in view, not one far below');
    for (var i = 0; i < 25; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(t);
      inView('Down $i');
    }
    final left = FocusManager.instance.primaryFocus!.rect.left;
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle(t);
    inView('Right');
    expect(FocusManager.instance.primaryFocus!.rect.left, greaterThan(left), reason: 'the next column');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await settle(t);
    inView('Left');
    expect(FocusManager.instance.primaryFocus!.rect.left, left, reason: 'back in the first column');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await settle(t);
    inView('Left at the edge');
    expect(FocusManager.instance.primaryFocus!.rect.left, left, reason: 'nothing to the left: it stays');
    await unmount(t, s);
  });
}
