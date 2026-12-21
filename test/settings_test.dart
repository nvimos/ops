import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/local/browser.dart';
import 'package:nvimos_poc/local/editors.dart';
import 'package:nvimos_poc/local/external_editor.dart';
import 'package:nvimos_poc/local/system.dart';
import 'package:nvimos_poc/local/terminals.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/state/settings.dart';
import 'package:nvimos_poc/ui/settings_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/fake_system.dart';
import 'support/semantics_focus.dart';
import 'support/tooltip_semantics.dart';

/// A machine with VS Code and Windows Terminal on PATH and nothing else.
({Session session, Prefs prefs, FakeRunner runner, SettingsState state, Editors editors}) setUpSettings() {
  final prefs = Prefs.memory();
  final runner = FakeRunner();
  final path = {'code': 'C:\\bin\\code.cmd', 'wt.exe': 'C:\\bin\\wt.exe'};
  final session = Session(prefs: prefs);
  final editors = Editors(
    savedCommand: () => prefs.text(Settings.editorKey),
    which: (exe) async => path[exe],
    exists: (_) async => false,
    gitEditor: () async => null,
    nvimQtCandidates: () async => const [],
    runner: runner,
    shell: FakeLauncher(),
    env: const Env({}),
  );
  final terminals = TerminalLauncher(runner: runner, shell: FakeLauncher(), which: (exe) async => path[exe]);
  final state = SettingsState(session, editors: editors, terminals: terminals);
  return (session: session, prefs: prefs, runner: runner, state: state, editors: editors);
}

void main() {
  test('detection finds the editor and terminal; an unset choice falls back to the detected one', () async {
    final m = setUpSettings();
    addTearDown(m.session.dispose);
    addTearDown(m.state.dispose);
    await m.state.detect();

    expect(m.state.savedEditor, isNull);
    expect(m.state.editorInUse!.id, 'code');
    expect(m.state.terminalInUse!.id, 'wt');
    expect(m.state.scanDepth, RepoBrowser.depthDefault);
  });

  test('the choices are saved, lead the next detection, and survive a restart', () async {
    final m = setUpSettings();
    addTearDown(m.session.dispose);
    addTearDown(m.state.dispose);
    await m.state.detect();

    await m.state.chooseEditor('"C:\\Tools\\mine.exe" --line {line} {file}');
    expect(m.state.editorInUse!.id, 'saved');
    expect(m.prefs.text(Settings.editorKey), '"C:\\Tools\\mine.exe" --line {line} {file}');

    m.state.chooseTerminal('cmd');
    m.state.setFolderInEditor(true);
    int? told;
    final withDepth = SettingsState(m.session, onDepth: (d) => told = d, editors: m.state.session.editors);
    addTearDown(withDepth.dispose);
    withDepth.setScanDepth(8);
    expect(told, 8);
    withDepth.setScanDepth(99);
    expect(withDepth.scanDepth, 99, reason: 'no upper limit');
    withDepth.setScanDepth(-3);
    expect(withDepth.scanDepth, 0, reason: '0 means no limit');
    withDepth.setScanDepth(99);

    // a new state over the same saved prefs sees the same choices
    final again = SettingsState(m.session, editors: m.state.session.editors);
    addTearDown(again.dispose);
    expect(again.savedEditor, '"C:\\Tools\\mine.exe" --line {line} {file}');
    expect(again.savedTerminal, 'cmd');
    expect(again.folderInEditor, isTrue);
    expect(again.scanDepth, 99);

    await m.state.chooseEditor(null);
    expect(m.state.savedEditor, isNull);
    expect(m.state.editorInUse!.id, 'code');
  });

  test('the crawl limit is saved, told to the crawl, and kept inside its range', () async {
    final m = setUpSettings();
    addTearDown(m.session.dispose);
    addTearDown(m.state.dispose);
    int? told;
    final state = SettingsState(m.session, onFolderLimit: (n) => told = n, editors: m.state.session.editors);
    addTearDown(state.dispose);
    expect(state.scanFolderLimit, RepoBrowser.folderLimitDefault);

    state.typeScanFolderLimit('50000');
    expect(state.scanFolderLimit, 50000);
    expect(told, 50000);
    state.typeScanFolderLimit('-5');
    expect(state.scanFolderLimit, 50000, reason: 'not a number of 0 or more: the field flags it, nothing is saved');
    state.typeScanFolderLimit('');
    expect(state.scanFolderLimit, 50000);
    state.typeScanFolderLimit('99999999');
    expect(state.scanFolderLimit, 99999999, reason: 'no upper limit');
    state.typeScanFolderLimit('0');
    expect(state.scanFolderLimit, 0, reason: '0 means no limit');
    expect(told, 0);

    final again = SettingsState(m.session, editors: m.state.session.editors);
    addTearDown(again.dispose);
    expect(again.scanFolderLimit, 0, reason: 'saved in the prefs');
  });

  test('a local session opens a file in the editor at its line; a missing editor is a message', () async {
    final m = setUpSettings();
    addTearDown(m.session.dispose);
    addTearDown(m.state.dispose);
    final editor = ExternalEditor(m.editors, root: 'C:/work/app');
    await m.state.chooseEditor('"C:\\Tools\\mine.exe" --line {line} {file}');

    await editor.open('src/a.dart', 12);
    final call = m.runner.calls.last;
    expect(call.detached, isTrue);
    expect(call.exe, 'C:\\Tools\\mine.exe');
    expect(call.args, ['--line', '12', 'C:/work/app/src/a.dart']);

    await editor.open('C:/elsewhere/b.txt', 3); // an absolute path stays as it is
    expect(m.runner.calls.last.args.last, 'C:/elsewhere/b.txt');

    await expectLater(editor.show('main', 'a.dart', 1), throwsA(isA<EditorException>()));

    final nothing = Editors(
      which: (_) async => null,
      exists: (_) async => false,
      gitEditor: () async => null,
      nvimQtCandidates: () async => const [],
      runner: m.runner,
      env: const Env({}),
    );
    final found = await nothing.detect();
    expect(found.single.id, 'notepad', reason: 'Notepad is the last resort, never a crash');
  });

  testWidgets('the view lists the editor and terminal in use, and the depth stepper changes the depth', (t) async {
    final m = (await t.runAsync(() async => setUpSettings()))!;
    addTearDown(m.session.dispose);
    addTearDown(m.state.dispose);
    await t.runAsync(() => m.state.detect());
    await t.binding.setSurfaceSize(const Size(1000, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SettingsView(state: m.state))));
    await t.pump();

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('VS Code'), findsOneWidget);
    expect(find.text('Windows Terminal'), findsOneWidget);
    expect(m.state.scanDepth, RepoBrowser.depthDefault);
    expect(m.state.wheelStep, Settings.wheelStepDefault, reason: 'the wheel moves 5 rows until changed');

    await t.tap(find.byTooltip('One level more'));
    await t.pump();
    expect(m.state.scanDepth, RepoBrowser.depthDefault + 1);
    expect(find.text('${RepoBrowser.depthDefault + 1}'), findsOneWidget);

    await t.tap(find.text('The editor'));
    await t.pump();
    expect(m.state.folderInEditor, isTrue);

    await openTab(t, 'Window');
    // The wheel step field (first of two on Window): a number in range is saved; one out of it says so and is not.
    final wheelField = find.byType(TextField).at(1);
    await t.enterText(wheelField, '7');
    await t.pump();
    expect(m.state.wheelStep, 7);
    await t.enterText(wheelField, '1');
    await t.pump();
    expect(m.state.wheelStep, 7, reason: '1 is below the 2 to 1000 range');
    expect(find.text('2 to 1000'), findsOneWidget, reason: 'the field says why it is not taken');
    expect(find.text('range 2 to 1000'), findsOneWidget);

    // Tooltip distance: Automatic by default; a typed number becomes the fixed override.
    expect(m.state.tooltipDistanceAutomatic, isTrue);
    await t.enterText(find.byType(TextField).last, '48');
    await t.pump();
    expect(m.state.tooltipDistanceOverride, 48);
    await t.tap(find.text('Automatic'));
    await t.pump();
    expect(m.state.tooltipDistanceAutomatic, isTrue);

    await openTab(t, 'Files');
    // Delete: the trash by default; asking first is off until chosen, as in Purrage.
    expect(m.state.deleteToTrash, isTrue);
    expect(m.state.confirmDelete, isFalse);
    await t.tap(find.text('For good'));
    await t.pump();
    expect(m.state.deleteToTrash, isFalse);
    expect(m.prefs.flag(Settings.deleteToTrashFlag, fallback: true), isFalse);
    await t.tap(find.text('Ask first'));
    await t.pump();
    expect(m.state.confirmDelete, isTrue);
    expect(m.prefs.flag(Settings.confirmDeleteFlag, fallback: false), isTrue);
    for (final tab in SettingsTab.values) {
      await openTab(t, tab.label);
      await expectTooltipsInSemantics(t);
    }
  });

  group('tabs:', () {
    testWidgets('Settings opens on Opening, with the editor and without the delete rows', (t) async {
      await mountSettings(t);
      expect(sections(t), ['EDITOR', 'TERMINAL', 'FOLDERS', 'CRAWL', 'CRAWL LIMIT']);
      expect(find.text('VS Code'), findsOneWidget);
      expect(find.text('To the trash'), findsNothing);
      await openTab(t, 'Files');
      expect(sections(t), ['DELETE', 'CONFIRM', 'PREVIEW']);
      await openTab(t, 'Window');
      expect(sections(t), ['WHEEL', 'TOOLTIPS', 'MODES']);
      expect(find.text('Automatic'), findsOneWidget);
      expect(find.text('Reset the rail'), findsOneWidget);
      expect(find.byTooltip('Look for editors and terminals again'), findsOneWidget);
    });

    testWidgets('a half-typed command survives a switch, unsaved; Save still writes it', (t) async {
      final m = await mountSettings(t);
      await t.enterText(find.byType(TextField).at(1), 'code -g {file}:{line}');
      await openTab(t, 'Files');
      expect(m.state.savedEditor, isNull);
      await openTab(t, 'Opening');
      expect(find.widgetWithText(TextField, 'code -g {file}:{line}'), findsOneWidget);
      expect(m.state.savedEditor, isNull);
      await t.tap(find.text('Save'));
      await t.pump();
      expect(m.state.savedEditor, 'code -g {file}:{line}');
    });

    testWidgets('a refused wheel step stays, with its error, and is still not saved', (t) async {
      final m = await mountSettings(t);
      await openTab(t, 'Window');
      await t.enterText(find.byType(TextField).at(1), '5000');
      await openTab(t, 'Files');
      await openTab(t, 'Window');
      expect(find.widgetWithText(TextField, '5000'), findsOneWidget);
      expect(find.text('2 to 1000'), findsOneWidget);
      expect(m.state.wheelStep, Settings.wheelStepDefault);
    });

    testWidgets('the open tab is saved; a new state opens on it, an unknown one opens Opening', (t) async {
      final m = await mountSettings(t);
      await openTab(t, 'Files');
      expect(m.prefs.text(Settings.tabKey), 'files');
      final again = SettingsState(m.session);
      addTearDown(again.dispose);
      await t.pumpWidget(_app(SettingsView(key: UniqueKey(), state: again)));
      expect(sections(t), ['DELETE', 'CONFIRM', 'PREVIEW']);
      m.prefs.setText(Settings.tabKey, 'gone');
      expect(again.tab, SettingsTab.opening);
    });

    testWidgets('each tab has the hand and says what it holds', (t) async {
      await mountSettings(t);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      for (final tab in SettingsTab.values) {
        expect(find.byTooltip(tab.holds), findsOneWidget);
        await mouse.moveTo(t.getCenter(find.text(tab.label)));
        await t.pump();
        expect(RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1), SystemMouseCursors.click);
      }
    });

    testWidgets('Left and Right step the tabs on the tab row only, and stop at the ends', (t) async {
      var rail = 0;
      final m = await mountSettings(t, onRail: () => rail++);
      final view = t.state<SettingsViewState>(find.byType(SettingsView));
      Future<void> key(LogicalKeyboardKey k, {String? character}) async {
        await t.sendKeyEvent(k, character: character);
        await t.pump();
      }

      view.enterFromRail(forward: true);
      await t.pump();
      expect(view.tabsFocus.hasPrimaryFocus, isTrue);
      await key(LogicalKeyboardKey.arrowLeft);
      expect((m.state.tab, rail), (SettingsTab.opening, 0));
      for (var i = 0; i < 3; i++) {
        await key(LogicalKeyboardKey.arrowRight);
      }
      expect(m.state.tab, SettingsTab.window);

      await key(LogicalKeyboardKey.tab); // on to the page: Right is nothing there, Left is the rail
      expect(view.focus.hasPrimaryFocus, isTrue);
      await key(LogicalKeyboardKey.arrowRight);
      expect((m.state.tab, rail), (SettingsTab.window, 0));
      await key(LogicalKeyboardKey.arrowLeft);
      expect((m.state.tab, rail), (SettingsTab.window, 1));

      // In the command field Left moves the caret, and a letter that is a direction key types.
      await openTab(t, 'Opening');
      await t.enterText(find.byType(TextField).at(1), 'code');
      final text = t.widget<TextField>(find.byType(TextField).at(1)).controller!;
      expect(text.selection.baseOffset, 4);
      await key(LogicalKeyboardKey.arrowLeft);
      expect(text.selection.baseOffset, 3);
      await key(LogicalKeyboardKey.arrowRight);
      expect(text.selection.baseOffset, 4);
      await key(LogicalKeyboardKey.keyA, character: 'a');
      expect((m.state.tab, rail), (SettingsTab.opening, 1));
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  group('search:', () {
    List<String> found(String q) {
      final s = setUpSettings().state..setQuery(q);
      return [for (final e in s.matches) e.id.name];
    }

    test('words in any order, as word starts, over label, description, choices, extra words and tab', () {
      expect(found('pdf'), ['preview']);
      expect(found('Dist TOOL'), ['tooltips'], reason: 'any order, prefixes, any case');
      expect(found('scroll'), ['wheel'], reason: 'an extra word');
      expect(found('detach'), ['remotePick'], reason: 'a choice');
      expect(found('remote'), ['remotePick', 'fetchRemotes'], reason: 'the description and the label');
      expect(found('files delete'), ['delete', 'confirm'], reason: 'the tab name counts');
      expect(found('zzz'), isEmpty);
      expect(found('---'), isEmpty, reason: 'a punctuation-only query tokenizes to no words and returns nothing');
      expect(found('///'), isEmpty);
    });

    test('every setting is found by its own title, and every id has an entry', () {
      expect({for (final e in settingEntries) e.id}, SettingId.values.toSet());
      for (final e in settingEntries) {
        expect(found(e.title), contains(e.id.name), reason: e.title);
      }
    });

    testWidgets('typing filters across tabs, a control in the results works, Escape brings the tab back', (t) async {
      final m = await mountSettings(t);
      await openTab(t, 'Window');
      await t.sendKeyEvent(LogicalKeyboardKey.slash);
      await t.pump();
      final view = t.state<SettingsViewState>(find.byType(SettingsView));
      expect(view.searchFocus.hasPrimaryFocus, isTrue);
      await typeInto(t, 'pdf');
      expect(find.text('FILES'), findsOneWidget, reason: 'the tab heading');
      expect(find.text('Draw the first pages of a PDF', findRichText: true), findsOneWidget);
      expect(find.text('Wheel'), findsNothing);
      expect(find.byTooltip(SettingsTab.files.holds), findsNothing, reason: 'the tabs step aside');

      await t.tap(find.textContaining('Draw the first', findRichText: true));
      await t.pump();
      expect(m.state.renderPdf, isTrue, reason: 'the control works in place');

      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(m.state.query, '');
      expect(m.state.tab, SettingsTab.window);
      expect(sections(t), ['WHEEL', 'TOOLTIPS', 'MODES']);
    });

    testWidgets('no match says so and keeps the text; the clear button brings the tabs back', (t) async {
      final m = await mountSettings(t);
      await t.enterText(find.byType(TextField).first, 'zzz');
      await t.pump();
      expect(find.text('No setting matches zzz'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'zzz'), findsOneWidget);
      await t.tap(find.byTooltip('Clear'));
      await t.pump();
      expect(m.state.searching, isFalse);
      expect(sections(t), ['EDITOR', 'TERMINAL', 'FOLDERS', 'CRAWL', 'CRAWL LIMIT']);
    });

    testWidgets('typing in the field keeps the keyboard', (t) async {
      final handle = t.ensureSemantics();
      await mountSettings(t);
      final view = t.state<SettingsViewState>(find.byType(SettingsView));
      view.searchFocus.requestFocus();
      await t.pump(const Duration(milliseconds: 300)); // the semantics of the focus lag a frame behind here
      await expectStableFocusWhileTyping(t, view.searchFocus, text: 'r');
      handle.dispose();
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}

Widget _app(Widget child) => MaterialApp(theme: buildTheme(), home: Scaffold(body: child));

/// The Settings view on the machine of [setUpSettings], in memory (no state file).
Future<({Session session, Prefs prefs, FakeRunner runner, SettingsState state, Editors editors})> mountSettings(
  WidgetTester t, {
  VoidCallback? onRail,
}) async {
  final m = (await t.runAsync(() async => setUpSettings()))!;
  addTearDown(m.session.dispose);
  addTearDown(m.state.dispose);
  await t.runAsync(() => m.state.detect());
  await t.binding.setSurfaceSize(const Size(1000, 900));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(_app(SettingsView(state: m.state, onRail: onRail)));
  await t.pump();
  return m;
}

Future<void> openTab(WidgetTester t, String label) async {
  await t.tap(find.text(label));
  await t.pump();
}

/// The section headings on screen, top to bottom.
List<String> sections(WidgetTester t) => [
  for (final w in t.widgetList<Text>(find.byType(Text)))
    if (w.style == T.section) w.data!,
];
