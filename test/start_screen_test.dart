import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/local/project_hints.dart';
import 'package:nvimos_poc/state/nvim_launcher.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/connect.dart';
import 'package:nvimos_poc/ui/dirs_view.dart';
import 'package:nvimos_poc/ui/mode_rail.dart' show Mode, ModeRail;
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'local_browser_test.dart' show BlockingLister, dir;
import 'repos_view_test.dart' show FixedRepos;
import 'support/tooltip_semantics.dart';

/// Records what is opened instead of opening it.
class RecordingSession extends Session {
  RecordingSession(Prefs prefs) : super(prefs: prefs, port: 1);

  final opened = <String>[];

  @override
  Future<void> openRecent(Recent r) async => opened.add(r.target);

  @override
  Future<void> connect({String? address, Duration? timeout}) async => opened.add('connect $address');

  @override
  Future<void> startNeovim({NvimKind kind = NvimKind.console, String? dir}) async => opened.add('start ${kind.name}');
}

RecordingSession recording() {
  final prefs = Prefs.memory()
    ..addRecent(const Recent(BackendKind.local, 'C:/two'))
    ..addRecent(const Recent(BackendKind.local, 'C:/one'));
  final s = RecordingSession(prefs);
  addTearDown(s.dispose);
  return s;
}

String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

Future<void> key(WidgetTester t, LogicalKeyboardKey k, {String? character}) async {
  await t.sendKeyEvent(k, character: character);
  await t.pump();
  await t.pump();
}

Future<void> shiftTab(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await key(t, LogicalKeyboardKey.tab);
  await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
}

Future<void> size(WidgetTester t) async {
  await t.binding.setSurfaceSize(const Size(1000, 900));
  addTearDown(() => t.binding.setSurfaceSize(null));
}

void main() {
  testWidgets('the motion keys walk Recent into the folder field and back; Enter opens, Delete forgets', (t) async {
    final s = recording();
    await size(t);
    await t.pumpWidget(
      SessionScope(
        session: s,
        child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: ConnectScreen(autofocus: true))),
      ),
    );
    await t.pump();
    expect(focused(), 'recent list');

    await key(t, LogicalKeyboardKey.enter);
    await key(t, LogicalKeyboardKey.keyJ, character: 'j');
    await key(t, LogicalKeyboardKey.enter);
    expect(s.opened, ['C:/one', 'C:/two']);

    await key(t, LogicalKeyboardKey.arrowDown);
    expect(focused(), 'open folder');
    await key(t, LogicalKeyboardKey.arrowUp);
    expect(focused(), 'recent list');

    await key(t, LogicalKeyboardKey.delete);
    expect(find.text('C:/two'), findsNothing);
    await key(t, LogicalKeyboardKey.enter);
    expect(s.opened.last, 'C:/one');
    await expectTooltipsInSemantics(t);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Tab visits every stop and then the rail, Shift+Tab comes back in', (t) async {
    final s = recording();
    await size(t);
    var rail = 0;
    await t.pumpWidget(
      SessionScope(
        session: s,
        child: MaterialApp(
          theme: buildTheme(),
          home: Scaffold(body: ConnectScreen(autofocus: true, onRail: () => rail++)),
        ),
      ),
    );
    await t.pump();

    final seen = <Object>[FocusManager.instance.primaryFocus!];
    while (rail == 0 && seen.length < 20) {
      await key(t, LogicalKeyboardKey.tab);
      if (rail == 0) seen.add(FocusManager.instance.primaryFocus!);
    }
    // list, folder field, Open folder, address field, Retry, three Starts, Stop headless
    expect(seen.toSet(), hasLength(9));
    final labels = [for (final n in seen) (n as FocusNode).debugLabel];
    expect(labels.indexOf('recent list'), 0);
    expect(labels.indexOf('open folder'), 1);
    expect(labels.indexOf('nvim address'), 3);

    await shiftTab(t);
    expect(FocusManager.instance.primaryFocus, seen[seen.length - 2]);
  });

  testWidgets('over an open session the buttons connect and start from the keyboard', (t) async {
    final s = recording()..conn = Conn.connected;
    await size(t);
    await t.pumpWidget(
      SessionScope(
        session: s,
        child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: ConnectScreen(autofocus: true))),
      ),
    );
    await t.pump();
    expect(find.text('Connect'), findsOneWidget);

    // list, folder field, Open folder, address field, Connect
    for (var i = 0; i < 4; i++) {
      await key(t, LogicalKeyboardKey.tab);
    }
    await key(t, LogicalKeyboardKey.enter);
    expect(s.opened, ['connect ${s.address}']);

    await key(t, LogicalKeyboardKey.tab); // Start Neovim
    await key(t, LogicalKeyboardKey.enter);
    expect(s.opened.sublist(1), ['connect ${s.address}', 'start console'], reason: 'the open session gives way');
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Repos: Esc toggles the start screen after the filter steps; leaving shows the list', (t) async {
    final s = recording();
    await size(t);
    final fake = BlockingLister({
      'C:/fake': [dir('C:/fake/a'), dir('C:/fake/b')],
    }, repos: {'C:/fake/a', 'C:/fake/b'});
    final state = FixedRepos(s, browser: fake.browser('C:/fake'), hints: ProjectHints(prefs: s.prefs), fixed: const []);
    addTearDown(state.dispose);
    final view = GlobalKey<DirsViewState>();
    await t.pumpWidget(
      SessionScope(
        session: s,
        child: MaterialApp(theme: buildTheme(), home: Scaffold(body: DirsView(key: view, state: state))),
      ),
    );
    for (var i = 0; i < 20 && state.entries.length < 2; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
    }
    view.currentState!.focusFilter();
    await t.pump();
    await t.enterText(find.byType(TextField), 'fake');
    await t.pump();

    await key(t, LogicalKeyboardKey.escape);
    expect(focused(), 'dirs', reason: 'first: leave the filter');
    await key(t, LogicalKeyboardKey.keyJ, character: 'j');
    final cursor = state.cursor;
    expect(cursor, 1);
    await key(t, LogicalKeyboardKey.escape);
    expect(state.filter, isEmpty, reason: 'second: clear it');
    expect(state.startShown, isFalse);
    final cleared = state.cursor;

    await key(t, LogicalKeyboardKey.escape);
    expect(state.startShown, isTrue);
    expect(focused(), 'recent list');
    await key(t, LogicalKeyboardKey.keyJ, character: 'j');
    expect(state.cursor, cleared, reason: 'the hidden list does not move');
    await key(t, LogicalKeyboardKey.arrowDown);
    expect(focused(), 'open folder');
    await expectTooltipsInSemantics(t);

    await key(t, LogicalKeyboardKey.escape);
    expect(state.startShown, isFalse, reason: 'Esc from a text field too');
    expect(focused(), 'dirs');
    expect(state.cursor, cleared);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Repos start screen: the cursor survives Esc away and back; / and the filter narrow Recent (TASK-241)', (t) async {
    final s = recording(); // Recent: C:/one, C:/two
    await size(t);
    final fake = BlockingLister({
      'C:/fake': [dir('C:/fake/a'), dir('C:/fake/b')],
    }, repos: {'C:/fake/a', 'C:/fake/b'});
    final state = FixedRepos(s, browser: fake.browser('C:/fake'), hints: ProjectHints(prefs: s.prefs), fixed: const []);
    addTearDown(state.dispose);
    final view = GlobalKey<DirsViewState>();
    await t.pumpWidget(
      SessionScope(
        session: s,
        child: MaterialApp(theme: buildTheme(), home: Scaffold(body: DirsView(key: view, state: state))),
      ),
    );
    for (var i = 0; i < 20 && state.entries.length < 2; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
    }
    view.currentState!.focus.requestFocus();
    await t.pump();

    // 1. The cursor: on the second entry, away to the repo list and back, still there.
    await key(t, LogicalKeyboardKey.escape);
    expect(state.startShown, isTrue);
    await key(t, LogicalKeyboardKey.keyJ, character: 'j');
    await key(t, LogicalKeyboardKey.escape);
    expect(state.startShown, isFalse);
    await key(t, LogicalKeyboardKey.escape);
    expect(state.startShown, isTrue);
    expect(focused(), 'recent list');
    await key(t, LogicalKeyboardKey.enter);
    expect(s.opened.last, 'C:/two', reason: 'the cursor was kept');

    // 3. `/` on the start screen: the filter field.
    await key(t, LogicalKeyboardKey.slash, character: '/');
    expect(focused(), 'dirs filter');

    // 2. Typing narrows Recent; Down goes back to it, on the first match.
    await t.enterText(find.byType(TextField).first, 'one');
    await t.pump();
    expect(find.text('C:/two'), findsNothing);
    expect(find.text('C:/one'), findsOneWidget);
    expect(state.startShown, isTrue, reason: 'filtering does not leave the start screen');
    await key(t, LogicalKeyboardKey.arrowDown);
    expect(focused(), 'recent list');
    await key(t, LogicalKeyboardKey.enter);
    expect(s.opened.last, 'C:/one');

    // Enter in the filter opens the match too.
    await key(t, LogicalKeyboardKey.slash, character: '/');
    s.opened.clear();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(s.opened, ['C:/one']);
    expect(focused(), 'recent list');
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('disconnected shell: the list has the keyboard, Left and Tab reach the rail and back', (t) async {
    final s = recording();
    await size(t);
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await t.pump();
    expect(t.widget<ModeRail>(find.byType(ModeRail)).mode, Mode.pullRequest);
    expect(focused(), 'recent list');

    await key(t, LogicalKeyboardKey.arrowLeft);
    expect(focused(), 'rail');
    await key(t, LogicalKeyboardKey.tab);
    expect(focused(), 'recent list');
    await shiftTab(t);
    expect(focused(), 'rail');
  });
}
