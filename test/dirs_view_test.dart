// The Directories view with data: every tooltip of its header, crawl line, filter and row menus has
// its bubble in the semantics tree.
import 'package:flutter/gestures.dart' show kSecondaryButton;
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
Future<void> _show(WidgetTester t) async {
  final prefs = Prefs.memory()..rememberProject('C:/no/longer/here');
  final fake = _Drives({
    'C:/fake': [dir('C:/fake/webshop'), dir('C:/fake/invoices')],
  }, repos: {'C:/fake/webshop', 'C:/fake/invoices'});
  final s = Session(prefs: prefs)..editor = _Editor();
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
  await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: DirsView(state: st))));
  await t.pump();
  expect(find.byType(DirRow), findsNWidgets(3));
}

void main() {
  testWidgets('tooltips: the header, the Neovim switch, the drives and the filter\'s clear button', (t) async {
    await _show(t);
    await t.enterText(find.byType(TextField), 'fake');
    await t.pump();
    expect(find.byTooltip('Clear'), findsOneWidget);
    expect(find.byTooltip('Crawl the whole drive D:/'), findsOneWidget);
    expect(find.textContaining('New Neovim per directory'), findsOneWidget);
    await expectTooltipsInSemantics(t);
    await t.pump(const Duration(seconds: 1)); // the filter's pause before it picks the one hit left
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
        'Picking a dir starts a new Neovim there instead of moving this one (n)',
        'The crawl walks from here, 4 levels down',
        'Crawl the whole drive C:/',
        'Crawl the whole drive D:/',
      });
    });
  }
}
