// The Directories view with data: every tooltip of its header, crawl line, filter and row menus has
// its bubble in the semantics tree.
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/local/project_hints.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/repos.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/dirs_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'local_browser_test.dart' show BlockingLister, dir;
import 'support/tooltip_semantics.dart';

/// Two drives besides the made-up tree.
class _Drives extends BlockingLister {
  _Drives(super.tree, {super.repos});

  @override
  Future<bool> exists(String path) async => path == 'C:/' || path == 'D:/' || await super.exists(path);
}

/// An editor that is only there: the view offers "New Neovim per directory" for it.
class _Editor implements EditorSession {
  @override
  dynamic noSuchMethod(Invocation i) => Future<Never>.error(UnimplementedError('${i.memberName}'));
}

/// The view over a stale hint and two repositories the crawl finds.
/// [kind] local matches a folder session (it still has an ExternalEditor for "Open"); the New
/// Neovim switch must stay hidden then. [kind] nvim with [withEditor] shows the switch.
Future<ReposState> _show(WidgetTester t, {bool withEditor = true, BackendKind kind = BackendKind.nvim}) async {
  final prefs = Prefs.memory()..rememberProject('C:/no/longer/here');
  final fake = _Drives({
    'C:/fake': [dir('C:/fake/webshop'), dir('C:/fake/invoices')],
  }, repos: {'C:/fake/webshop', 'C:/fake/invoices'});
  final s = Session(prefs: prefs)..kind = kind;
  if (withEditor) s.editor = _Editor();
  final st = (await t.runAsync(() async {
    final st = ReposState(s, browser: fake.browser('C:/fake'), hints: ProjectHints(prefs: prefs));
    for (var i = 0; i < 100 && (st.loading || st.browser.scanning || st.entries.length < 3); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    return st;
  }))!;
  addTearDown(s.dispose);
  addTearDown(st.dispose);
  await t.binding.setSurfaceSize(const Size(1400, 900));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    SessionScope(
      session: s,
      child: MaterialApp(theme: buildTheme(), home: Scaffold(body: DirsView(state: st))),
    ),
  );
  await t.pump();
  expect(find.byType(DirRow), findsNWidgets(3));
  return st;
}

void main() {
  testWidgets('tooltips: the header, the Neovim switch, the drives and the filter\'s clear button', (t) async {
    await _show(t);
    await t.enterText(find.byType(TextField), 'fake');
    await t.pump();
    expect(find.byTooltip('Clear'), findsOneWidget);
    expect(find.byTooltip('Crawl the whole drive D:/'), findsOneWidget);
    expect(find.text('Up'), findsOneWidget);
    expect(find.text('Refresh'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    expect(find.byTooltip('Crawl from the parent folder'), findsOneWidget);
    expect(find.byTooltip('Look again: the hints and the crawl (r)'), findsOneWidget);
    expect(find.byTooltip('Start screen: recent, open folder, connect (Esc)'), findsOneWidget);
    expect(find.textContaining('New Neovim per directory'), findsOneWidget);
    await expectTooltipsInSemantics(t);
    await t.pump(const Duration(seconds: 1)); // the filter's pause before it picks the one hit left
  });

  testWidgets('local session: New Neovim per directory is hidden even with an ExternalEditor', (t) async {
    // Real openFolder sets editor = ExternalEditor and kind = local; hasEditor is true then.
    await _show(t, withEditor: true, kind: BackendKind.local);
    expect(find.textContaining('New Neovim per directory'), findsNothing);
    expect(find.text('Up'), findsOneWidget);
    expect(find.text('Refresh'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('Start / Repos chip toggles the start screen; toolbar stays', (t) async {
    final st = await _show(t, withEditor: false);
    expect(st.startShown, isFalse);
    await t.tap(find.text('Start'));
    await t.pump();
    expect(st.startShown, isTrue);
    expect(find.text('Repos'), findsWidgets); // title and the chip
    expect(find.text('Up'), findsOneWidget);
    expect(find.text('Refresh'), findsOneWidget);
    expect(find.text('Start'), findsNothing);
    expect(find.byTooltip('Back to the repository list (Esc)'), findsOneWidget);
    await t.tap(find.byTooltip('Back to the repository list (Esc)'));
    await t.pump();
    expect(st.startShown, isFalse);
    expect(find.text('Start'), findsOneWidget);
    expect(find.byType(DirRow), findsNWidgets(3));
  });

  for (final (row, item) in [('webshop', 'Crawl from here'), ('here', 'Remove')]) {
    testWidgets('tooltips: the menu of the row $row', (t) async {
      await _show(t);
      await t.tap(find.text(row), buttons: kSecondaryButton);
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text(item), findsOneWidget);
      // The view's own tooltips are behind the menu's barrier, out of the semantics tree while it is open.
      await expectTooltipsInSemantics(t, skip: {
        'Crawl from the parent folder',
        'Look again: the hints and the crawl (r)',
        'Start screen: recent, open folder, connect (Esc)',
        'Picking a dir starts a new Neovim there instead of moving this one (n)',
        'The crawl walks from here, 4 levels down',
        'Crawl the whole drive C:/',
        'Crawl the whole drive D:/',
      });
    });
  }

  testWidgets('gi from the list focuses the filter; also when character is null', (t) async {
    await _show(t, withEditor: false);
    final state = t.state<DirsViewState>(find.byType(DirsView));
    state.focus.requestFocus();
    await t.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'dirs');

    await t.sendKeyEvent(LogicalKeyboardKey.keyG, character: 'g');
    await t.sendKeyEvent(LogicalKeyboardKey.keyI, character: 'i');
    await t.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'dirs filter');

    state.focus.requestFocus();
    await t.pump();
    // Live-app path: KeyDown without character (widget tests normally set it).
    await t.sendKeyEvent(LogicalKeyboardKey.keyG);
    await t.sendKeyEvent(LogicalKeyboardKey.keyI);
    await t.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'dirs filter');
  });

  testWidgets('Ctrl, Alt or Meta with a letter does not run the plain letter command; AltGr and plain do', (t) async {
    final st = await _show(t);
    final state = t.state<DirsViewState>(find.byType(DirsView));
    state.focus.requestFocus();
    await t.pump();

    for (final modifier in [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.metaLeft]) {
      await t.sendKeyDownEvent(modifier);
      // No character, as a held modifier sends on Windows; sendKeyEvent would fill one in.
      const down = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyN,
        logicalKey: LogicalKeyboardKey.keyN,
        timeStamp: Duration.zero,
      );
      state.focus.onKeyEvent!(state.focus, down);
      await t.sendKeyUpEvent(modifier);
      await t.pump();
      expect(st.newNeovim, isFalse, reason: '${modifier.keyLabel} + N');
    }
    for (final modifier in [LogicalKeyboardKey.altLeft, LogicalKeyboardKey.metaLeft]) {
      await t.sendKeyDownEvent(modifier);
      await t.sendKeyDownEvent(LogicalKeyboardKey.keyN, character: 'n');
      await t.sendKeyUpEvent(LogicalKeyboardKey.keyN);
      await t.sendKeyUpEvent(modifier);
      await t.pump();
      expect(st.newNeovim, isFalse, reason: '${modifier.keyLabel} + N with its character');
    }

    await t.sendKeyEvent(LogicalKeyboardKey.keyN, character: 'n');
    await t.pump();
    expect(st.newNeovim, isTrue, reason: 'the plain letter still toggles');
    await t.sendKeyEvent(LogicalKeyboardKey.keyN, character: 'n');
    await t.pump();
    expect(st.newNeovim, isFalse);

    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.altRight);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyN, character: 'n');
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyN);
    await t.sendKeyUpEvent(LogicalKeyboardKey.altRight);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    expect(st.newNeovim, isTrue, reason: 'Ctrl+Alt is AltGr: typing n runs the letter');
  });
}
