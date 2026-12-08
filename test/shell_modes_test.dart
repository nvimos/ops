import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind, kBackMouseButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/pr.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/debug_bar.dart' show debugBarVisible;
import 'package:nvimos_poc/ui/history_view.dart';
import 'package:nvimos_poc/ui/mode_rail.dart' show Mode, ModeRail, RailState;
import 'package:nvimos_poc/ui/pr_view.dart';
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/temp_dirs.dart';

Widget shell(Session s) =>
    SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell()));

ModeRail rail(WidgetTester t) => t.widget<ModeRail>(find.byType(ModeRail));

Future<void> alt(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await t.sendKeyEvent(key);
  await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await t.pump();
}

void main() {
  testWidgets('a hidden mode is skipped at startup, by Alt+1..9 and by a step', (t) async {
    final s = Session(port: 1); // never connected: no sockets and no Neovim
    addTearDown(s.dispose);
    s.prefs.setStrings(RailState.hiddenKey, [Mode.pullRequest.name]);
    await t.pumpWidget(shell(s));
    await t.pump();

    expect(rail(t).modes, isNot(contains(Mode.pullRequest)));
    expect(rail(t).mode, Mode.changes, reason: 'the startup mode falls to the nearest visible one');

    await alt(t, LogicalKeyboardKey.digit1);
    expect(rail(t).mode, Mode.changes, reason: 'the first visible mode');
    await alt(t, LogicalKeyboardKey.digit2);
    expect(rail(t).mode, Mode.addIgnore, reason: 'Alt+2 is the second visible mode');
    await alt(t, LogicalKeyboardKey.bracketRight);
    expect(rail(t).mode, Mode.history, reason: 'the step skips the hidden mode too');
  });

  testWidgets('a mode switch dismisses a shown tooltip of the mode it leaves', (t) async {
    final s = Session(port: 1);
    addTearDown(s.dispose);
    await t.pumpWidget(shell(s));
    await t.pump();
    rail(t).onSelect(Mode.settings); // a mode with tooltips while not connected
    await t.pump();

    // A tooltip inside the shown mode, not in the rail (the rail stays on screen).
    final inMode = find.byType(Tooltip).evaluate().where((e) => e.findAncestorWidgetOfExactType<ModeRail>() == null);
    expect(inMode, isNotEmpty);
    final element = inMode.first as StatefulElement;
    final message = (element.widget as Tooltip).message!;
    (element.state as TooltipState).ensureTooltipVisible();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text(message), findsOneWidget, reason: 'the bubble shows');

    await alt(t, LogicalKeyboardKey.digit1);
    expect(rail(t).mode, Mode.pullRequest);
    expect(
      find.text(message, skipOffstage: false),
      findsNothing,
      reason: "the bubble went with its mode: left behind, its semantics node can lose its parent",
    );
  });

  testWidgets('? opens Help and remembers where it came from; ? in Help goes back there', (t) async {
    final s = Session(port: 1);
    addTearDown(s.dispose);
    await t.pumpWidget(shell(s));
    await t.pump();
    await alt(t, LogicalKeyboardKey.digit3);
    expect(rail(t).mode, Mode.addIgnore);
    // a place to come back to that is not the mode's default: the rail has the keyboard
    final place = t
        .widget<Focus>(find.byWidgetPredicate((w) => w is Focus && w.focusNode?.debugLabel == 'rail'))
        .focusNode!;
    place.requestFocus();
    await t.pump();

    Future<void> question() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.slash, character: '?');
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump();
      await t.pump();
    }

    expect(rail(t).mode, Mode.addIgnore);
    await question();
    expect(rail(t).mode, Mode.help);
    await question();
    expect(rail(t).mode, Mode.addIgnore, reason: 'back to the mode ? came from');
    expect(place.hasPrimaryFocus, isTrue, reason: 'and to the element that had the keyboard');
    await question();
    expect(rail(t).mode, Mode.help, reason: 'and again to Help');
  });

  testWidgets('hiding the shown mode goes to its nearest visible neighbour', (t) async {
    final s = Session(port: 1);
    addTearDown(s.dispose);
    await t.pumpWidget(shell(s));
    await t.pump();
    expect(rail(t).mode, Mode.pullRequest);

    rail(t).onHide!(Mode.pullRequest);
    await t.pump();

    expect(rail(t).mode, Mode.changes, reason: 'the next mode in the rail');
    expect(rail(t).modes, isNot(contains(Mode.pullRequest)));
    expect(s.prefs.strings(RailState.hiddenKey), [Mode.pullRequest.name]);
  });

  testWidgets('the debug bar shows the place the back button would show, and back uses it', (t) async {
    debugBarVisible.value = false;
    addTearDown(() => debugBarVisible.value = false);
    final s = Session(port: 1);
    addTearDown(s.dispose);
    await t.pumpWidget(shell(s));
    await t.pump();

    await t.sendKeyEvent(LogicalKeyboardKey.keyB);
    await t.pump();
    expect(find.text('Back:'), findsOneWidget);
    expect(find.text('Back to Pull request'), findsNothing);

    await alt(t, LogicalKeyboardKey.digit2); // Pull request -> Changes records a place
    expect(find.text('Back to Pull request'), findsOneWidget);

    // The mouse's back button: any hit test under the shell still passes the root Listener.
    await t.sendEventToBinding(
      const PointerDownEvent(buttons: kBackMouseButton, position: Offset(20, 20), kind: PointerDeviceKind.mouse),
    );
    await t.pump();
    expect(rail(t).mode, Mode.pullRequest);
    expect(find.text('Back to Pull request'), findsNothing);

    debugBarVisible.value = false;
    await t.pump(const Duration(milliseconds: 1)); // flush the debug bar's zero-delay refresh
  });

  testWidgets('History\'s commit menu pre-fills Pull request; head records the way back', (t) async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_shell_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    final s = Session(prefs: Prefs.load())
      ..backend = _HistoryBackend()
      ..repo = RepoInfo({'cwd': '/repo', 'root': '/repo', 'head': 'main'})
      ..conn = Conn.connected;
    addTearDown(s.dispose);
    await t.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(shell(s));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    rail(t).onSelect(Mode.history);
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    PrState pr() => t.widget<PrView>(find.byType(PrView, skipOffstage: false)).state!;

    final view = t.widget<HistoryView>(find.byType(HistoryView, skipOffstage: false));
    view.onPutInBase!('m0');
    await t.pump();
    expect(rail(t).mode, Mode.history, reason: 'base stays in History');
    expect(pr().base, 'm0');

    view.onPutInHead!('m0');
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(rail(t).mode, Mode.pullRequest);
    expect(pr().head, 'm0');

    await t.tapAt(const Offset(700, 850), buttons: kBackMouseButton);
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(rail(t).mode, Mode.history, reason: 'the back button returns to History');
  });
}

/// Just enough of a repo for History's graph and the Pull request view's refresh.
class _HistoryBackend implements RepoBackend {
  @override
  Future<Branches> branches() async => Branches({
    'current': 'main',
    'branches': [
      {'name': 'main', 'sha': 'm0'},
    ],
  });

  @override
  Future<List<GraphCommit>> graph({int limit = 500, int skip = 0, String since = '', String path = '', List<String> revs = const []}) async => [
    GraphCommit({'sha': 'm0', 'parents': const [], 'author': 'Mira', 'date': 1764300000, 'subject': 'root', 'refs': ['main']}),
  ];

  @override
  Future<List<Commit>> log(String base, String head) async => [];

  @override
  Future<PrDiff> diff(String base, String head) async => PrDiff({'base': base, 'head': head, 'files': []});

  @override
  Future<Set<String>> merged(String base) async => {};

  @override
  Future<List<String>> mergePreflight(String base, String head) async => [];

  @override
  Future<Status> status() async => Status({'branch': 'main', 'files': []});

  @override
  Future<List<FileEntry>> listFiles(List<String> dirs) async => [];

  @override
  Future<List<FileText>> readFiles(List<String> paths) async => [];

  @override
  Stream<PlanningChange> get planningChanges => const Stream.empty();

  @override
  Stream<NvimEvent> get events => const Stream.empty();

  @override
  Future<void> get done async {}

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation i) => Future<Never>.error(UnimplementedError('${i.memberName}'));
}

