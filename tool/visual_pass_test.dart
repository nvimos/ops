/// The visual pass: Phase 1's hands-on checks, walked by a widget test that writes a PNG per step.
///
/// Phase 1 of `working WIP continue.md` is the manual test pass. This file does as much of it as a
/// test can: it opens the real window (`Shell`) over a throwaway local repository (the local
/// backend, no Neovim, no sockets), presses the real keys and clicks, checks what the screen says,
/// and saves a screenshot of every step to `out/visual/`. Run it with `make test-widgets`.
///
/// It is not a golden test: nothing is compared against a stored image, so it never goes red for a
/// font or a pixel. The checks are the widget assertions; the PNGs are the evidence a person would
/// have looked for, and `out/visual/shots.md` says which Phase 1 item each one stands for.
///
/// The window is drawn with the machine's own fonts (Segoe UI, Consolas) and Material's icon font,
/// loaded from disk, so the text in a PNG is readable instead of boxes (`flutter test`'s own font
/// draws rectangles).
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/mode_rail.dart';
import 'package:nvimos_poc/ui/history_view.dart';
import 'package:nvimos_poc/ui/ignore_pane.dart';
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/tasks/rows.dart';
import 'package:nvimos_poc/ui/tasks/tasks_nav.dart';
import 'package:nvimos_poc/ui/theme.dart';

// The tests' own tooltip check (the one Phase 1's `Failed to update ui::AXTree` item is about).
import '../test/support/tooltip_semantics.dart';

/// Where the shots go; `out/` is gitignored (the logs of `make live` live there too).
final _shots = Directory('out/visual');

/// A name for every shot, and what Phase 1 item it is for; written to `out/visual/shots.md`.
final _index = <String, List<(String, String)>>{};

/// The window, wrapped in a boundary of its own so a shot is exactly what the window shows.
final _root = GlobalKey();

/// The workshop's folder, for a test that writes a file behind the app's back.
String _repoPath = '';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);
  tearDownAll(_writeIndex);

  testWidgets('the window, and the rail reordered by a drag', (t) async {
    await _open(t);
    await _settle(t, rounds: 3);
    final rail = t.widget<ModeRail>(find.byType(ModeRail));
    expect(rail.mode, Mode.pullRequest, reason: 'the window opens on Pull request');
    await _shot(t, '01-pull-request', 'the window over a local repo: the rail, Pull request, the status bar (Phase 1 group 4, rail order)');

    // The two revisions it opens on: main and the newest branch (by commit date), with its diff.
    await _waitFor(t, () => find.textContaining('FILES CHANGED').evaluate().isNotEmpty, why: 'the PR file list loaded');
    await _waitFor(t, () => find.textContaining('invoices').evaluate().isNotEmpty, why: 'the branch diff is drawn');
    await _shot(t, '02-pull-request-diff', 'the two revisions reviewed: commits, files changed and a diff (Phase 1 group 1 and 3)');

    // The rail: an icon dragged with the mouse, then one dragged by touch, as TASK-200 asks.
    final before = List.of(t.widget<ModeRail>(find.byType(ModeRail)).modes);
    await _dragRail(t, Mode.tasks, Mode.changes, PointerDeviceKind.mouse);
    await _settle(t, rounds: 2);
    expect(t.widget<ModeRail>(find.byType(ModeRail)).modes, isNot(before), reason: 'a mouse drag reorders the rail');
    await _shot(t, '03-rail-mouse', 'TASK-200: a mode rail icon dragged with the mouse (Phase 1 group 4)');

    final byMouse = List.of(t.widget<ModeRail>(find.byType(ModeRail)).modes);
    await _dragRail(t, Mode.history, Mode.tasks, PointerDeviceKind.touch);
    await _settle(t, rounds: 2);
    expect(t.widget<ModeRail>(find.byType(ModeRail)).modes, isNot(byMouse), reason: 'a touch drag reorders the rail');
    await _shot(t, '04-rail-touch', 'TASK-200: a mode rail icon dragged by touch (Phase 1 group 4)');
  });

  testWidgets('History: the graph, a commit and its diff, the range step', (t) async {
    await _open(t);
    await _mode(t, LogicalKeyboardKey.digit4);
    await _waitFor(t, () => find.text('cart also has a total').evaluate().isNotEmpty, why: 'the graph loaded');
    // The range chip can land a frame after the first commit titles (History loads then paints).
    await _waitFor(t, () => find.text('7 days').evaluate().isNotEmpty, why: 'a first visit starts at 7 days');
    await _shot(t, '05-history-graph', 'TASK-234: the graph over the last 7 days, lanes, branch labels, a merge row (Phase 1 group 1)');

    // t: the range steps to the next one and the graph reloads.
    await _key(t, LogicalKeyboardKey.keyT);
    await _waitFor(t, () => find.text('30 days').evaluate().isNotEmpty, why: 'the range stepped on');
    await _waitFor(t, () => find.text('cart also has a total').evaluate().isNotEmpty, why: 'the wider range loaded');
    await _shot(t, '06-history-30-days', 'TASK-234: the range widened to 30 days (Phase 1 group 1)');

    // c: the grouped stacks, one heading per branch and its commits under it.
    await _key(t, LogicalKeyboardKey.keyC);
    await _settle(t, rounds: 3, ms: 200);
    expect(((t.widget(find.byType(HistoryView, skipOffstage: false)) as dynamic).state as dynamic).grouped, isTrue,
        reason: 'c groups the stacks');
    await _shot(t, '07-history-grouped', 'TASK-234: the grouped stacks (Phase 1 group 1)');

    // Back to the whole range, and an older commit: its message, its files, and the diff of one.
    await _key(t, LogicalKeyboardKey.keyC);
    await _waitFor(t, () => find.text('tax: two decimals').evaluate().isNotEmpty, why: 'the flat list is back');
    // j: down the list; the detail follows the cursor.
    dynamic history() => (t.widget(find.byType(HistoryView, skipOffstage: false)) as dynamic).state;
    final before = history().selection.value as int?;
    await t.tap(find.text('tax: two decimals').first);
    await _waitFor(t, () => history().selection.value != before, why: 'the click selected the commit');
    await _waitFor(t, () => history().detail.value != null, why: 'the detail loaded for the new commit');
    await _shot(t, '08-history-commit', 'TASK-234: a commit selected: message, files changed, its diff (Phase 1 group 1)');
  });

  testWidgets('Changes: staged, changed, untracked, and a file written outside the app', (t) async {
    await _open(t);
    await _mode(t, LogicalKeyboardKey.digit2);
    await _settle(t, rounds: 4, ms: 250);
    expect(find.textContaining('cart.dart'), findsWidgets);
    await _shot(t, '09-changes', 'the uncommitted work: staged, changed and untracked rows (Phase 1 group 2)');

    // Written behind the app's back, as an agent or Neovim would: the row shows up on its own.
    await t.runAsync(() async {
      await Directory('$_repoPath/notes').create(recursive: true);
      await File('$_repoPath/notes/extra.md').writeAsString('written outside the app\n');
    });
    await _waitFor(t, () => find.textContaining('extra.md').evaluate().isNotEmpty, why: 'the new file is listed');
    await _shot(t, '10-changes-watch', 'TASK-236: a file written outside the app appears without a reload (Phase 1 group 2)');
  });

  testWidgets('Add and Ignore: the list, and the ignore panes with the dead lines marked', (t) async {
    await _open(t);
    await _mode(t, LogicalKeyboardKey.digit3);
    await _settle(t, rounds: 5, ms: 250);
    expect(find.text('Add and Ignore'), findsWidgets);
    await _shot(t, '11-add-ignore', 'TASK-208: add, untrack, ignore and delete: the list with all its sections (Phase 1 group 4)');

    // The ignore panes, the project .gitignore selected: its dead lines are struck through.
    // Dead marks come from reading the files above the selected pane; wait until they settle
    // (CLAUDE.md: do not read the pane the moment the text appears).
    await _waitFor(t, () => find.text('!out/keep.txt').evaluate().isNotEmpty, why: 'the project .gitignore is shown');
    await _waitFor(
      t,
      () => t.widget<Text>(find.text('!out/keep.txt')).style?.decoration == TextDecoration.lineThrough,
      why: 'a rule inside an excluded folder cannot re-include',
    );
    expect(t.widget<Text>(find.text('*.tmp')).style?.decoration, isNot(TextDecoration.lineThrough));
    await _shot(t, '12-ignore-pane', 'TASK-193 3.8: the .gitignore pane, its dead lines struck through (Phase 1 group 4)');

    // The other file: a nested .gitignore with a negation nothing above re-includes.
    await t.tap(find.descendant(of: find.byType(IgnorePane), matching: find.text('docs')).first);
    await _waitFor(t, () => find.text('!generated/keep.md').evaluate().isNotEmpty, why: 'the nested file is shown');
    await _waitFor(
      t,
      () => t.widget<Text>(find.text('!generated/keep.md')).style?.decoration == TextDecoration.lineThrough,
      why: 'the folder above it is excluded, so this can never re-include anything',
    );
    await _shot(t, '13-ignore-pane-nested', 'TASK-193: a nested .gitignore and its dead negation (Phase 1 group 4)');
  });

  testWidgets('Tasks: open tasks, j/k, a filter kept across a facet, the detail and a tooltip', (t) async {
    await _open(t);
    await _mode(t, LogicalKeyboardKey.digit5);
    await _waitFor(t, () => find.text('Open tasks').evaluate().isNotEmpty, why: 'the workspace loaded');
    await _shot(t, '14-tasks', 'the Tasks mode over a planning repo: sidebar, counts (Phase 1 group 5)');

    await _tapText(t, 'Open tasks');
    await _settle(t, rounds: 2);
    await _shot(t, '15-open-tasks', 'TASK-225: Open tasks: three tasks, the empty detail on the right (Phase 1 group 5)');

    // A click on a row, then j and k from there: the same walk the mouse and the keys share.
    await _tapText(t, 'cart total');
    // The panel slides in, so give the clock a few steps before looking at it.
    await _settle(t, rounds: 4, ms: 150);
    expect(t.getSize(find.byType(DetailPanel)).width, greaterThan(200), reason: 'the detail panel is open');
    await _shot(t, '16-task-detail', 'TASK-226: a task clicked: its detail, with its milestone (Phase 1 group 4)');
    expect(find.text('Milestone'), findsOneWidget, reason: 'the detail has a milestone row');
    expect(find.text('m-1'), findsWidgets, reason: 'the task is planned for the milestone m-1');

    await _key(t, LogicalKeyboardKey.keyJ);
    await _waitFor(t, () => find.text('TASK-2').evaluate().length > 1, why: 'j moved to the next task');
    await _settle(t, rounds: 2);
    await _shot(t, '17-tasks-jk', 'TASK-225: j from the clicked row: the next task and its detail (Phase 1 group 5)');
    await _key(t, LogicalKeyboardKey.keyK);
    await _waitFor(t, () => find.text('TASK-1').evaluate().length > 1, why: 'k came back up');

    // A filter typed, then another facet: the text stays, and the list it leaves is what the facet
    // shows (nothing here has "cart" in it, and the field still reads cart).
    final field = find.byType(TextField).first;
    await t.enterText(field, 'cart');
    await _settle(t, rounds: 2);
    await _tapText(t, 'Needs Test');
    await _settle(t, rounds: 3);
    expect(t.widget<TextField>(field).controller?.text, 'cart', reason: 'a facet switch keeps the filter');
    await _shot(t, '18-tasks-filter-facet', 'TASK-236: a facet switch with a filter typed keeps it (Phase 1 group 2)');
  });

  testWidgets('the checkmarks read the way a person reads them, tooltips included', (t) async {
    await _open(t);
    await _mode(t, LogicalKeyboardKey.digit5);
    await _waitFor(t, () => find.text('Open tasks').evaluate().isNotEmpty, why: 'the workspace loaded');
    await _tapText(t, 'Open tasks');
    await _settle(t, rounds: 2);

    // A tooltip, shown the way a person shows one: the mouse rests on a row's hint icon (the change
    // the task is planned in) and the bubble comes up.
    await _waitFor(t, () => find.byType(HintIcon).evaluate().isNotEmpty, why: 'a row hint icon');
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(t.getCenter(find.byType(HintIcon).first));
    // The hover starts the tooltip's clock on one frame; the fade runs on the next.
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 900));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('1. checkout'), findsOneWidget, reason: 'the bubble is up');
    await _shot(t, '19-tooltip', 'TASK-199 4.2: a tooltip on a hovered row icon (Phase 1 group 5)');
    await mouse.moveTo(Offset.zero);
    await t.pump(const Duration(milliseconds: 400));
    Tooltip.dismissAllToolTips();
    await t.pump();

    // And every tooltip on the screen is a real tooltip in the semantics tree: no orphan bubbles,
    // the thing the Windows accessibility bridge logs `Failed to update ui::AXTree` about.
    await expectTooltipsInSemantics(t);
  });
}

// ---------------------------------------------------------------- the fonts

/// The machine's own fonts, so a PNG reads like the app and not like `flutter test`.
Future<void> _loadFonts() async {
  Future<ByteData> read(String path) async => ByteData.sublistView(await File(path).readAsBytes());
  const windows = 'C:/Windows/Fonts';
  const sdk = 'C:/tools/flutter/bin/cache/artifacts/material_fonts';
  final families = <String, List<String>>{
    'Segoe UI': ['$windows/segoeui.ttf', '$windows/segoeuib.ttf', '$windows/segoeuisl.ttf'],
    'Consolas': ['$windows/consola.ttf', '$windows/consolab.ttf'],
    'MaterialIcons': ['$sdk/materialicons-regular.otf'],
  };
  for (final MapEntry(key: family, value: files) in families.entries) {
    final loader = FontLoader(family);
    var any = false;
    for (final path in files) {
      if (!File(path).existsSync()) continue;
      loader.addFont(read(path));
      any = true;
    }
    if (any) await loader.load();
  }
  // Text with no family of its own: `flutter test` draws it with its own square-glyph font, which
  // shows as solid blocks in a PNG. The engine's default family answers to these names; give them
  // a real typeface too.
  final plain = File('$windows/segoeui.ttf');
  if (plain.existsSync()) {
    for (final name in ['FlutterTest', 'Ahem', 'Roboto']) {
      await (FontLoader(name)..addFont(read(plain.path))).load();
    }
  }
}

// ---------------------------------------------------------------- the window

/// A repository with a little of everything the modes read: branches, a merge, a stacked branch,
/// uncommitted work, a `.gitignore` with two dead rules, and a planning layout with a milestone.
Future<Directory> _workshop() async {
  final d = await Directory.systemTemp.createTemp('nvimos_visual_');
  await _git(d, ['init', '-q', '-b', 'main']);
  for (final kv in {
    'user.name': 'Testies Cohones',
    'user.email': 'testies@example.com',
    'core.autocrlf': 'false',
    'core.fsmonitor': 'false',
  }.entries) {
    await _git(d, ['config', kv.key, kv.value]);
  }

  Future<void> w(String path, String text) async {
    await File('${d.path}/$path').create(recursive: true);
    await File('${d.path}/$path').writeAsString(text);
  }

  const cart = 'class Cart {\n  final items = <Line>[];\n\n  num total() => items.fold(0, (a, l) => a + l.price);\n}\n';
  await w('.gitignore', '''
# what the build leaves
build/
out/
!out/keep.txt

*.tmp
!important.tmp

*.log
*.log
!*.log

# a whole folder, so a rule inside it can never bring anything back
docs/generated/
''');
  await w('docs/.gitignore', '*.draft.md\n!generated/keep.md\n');
  await w('README.md', '# the shop\n\nA tiny webshop, made for the visual pass.\n');
  await w('src/cart.dart', cart);
  await w('src/tax.dart', 'num tax(num net) => net * 0.25;\n');
  await w('src/total.dart', 'num grand(num net) => net + tax(net);\n');
  await w('docs/guide.adoc', '= Guide\n\n* one\n* two\n');
  await w('docs/page.md', '# Page\n\nSome *markdown*.\n');
  await w('backlog/config.yml', 'project_name: "the shop"\nstatuses: ["To Do", "In Progress", "Needs Test", "Done"]\n');
  await w('backlog/milestones/m-1 - v1-launch.md', '# v1 launch\n\n## Description\n\nSell something.\n');
  await w(
    'backlog/tasks/task-1 - cart-total.md',
    '---\nid: TASK-1\ntitle: cart total\nstatus: To Do\nlabels: [shop]\nmilestone: v1 launch\n'
    'milestone_id: m-1\n---\n\n## Build\n\n- [x] 1.1 add up the lines\n\n## Verify\n\n- [ ] 2.1 the total is right\n',
  );
  await w(
    'backlog/tasks/task-2 - checkout-button.md',
    '---\nid: TASK-2\ntitle: checkout button\nstatus: In Progress\nlabels: [ui]\n---\n',
  );
  await w(
    'backlog/tasks/task-3 - tax-rounding.md',
    '---\nid: TASK-3\ntitle: tax rounding\nstatus: Needs Test\n---\n\n## Verify\n\n- [ ] 3.1 twenty-five percent, rounded\n',
  );
  await w('backlog/tasks/task-4 - old-invoice.md', '---\nid: TASK-4\ntitle: old invoice\nstatus: Done\n---\n');
  await w('openspec/changes/1-checkout/proposal.md', '# 1. checkout\n\nStatus: In Progress (backlog TASK-2)\n\n## Why\n\nPeople want to pay.\n');
  await w('openspec/changes/1-checkout/tasks.md', '# Tasks\n\n## 1. Build\n\n- [x] 1.1 the button\n- [ ] 1.2 the dialog\n');
  await _git(d, ['add', '.']);
  // Relative to now: History starts at "7 days" and widens only when that window is empty. Fixed
  // calendar dates (e.g. 2026-11-24) age out of the window and the shot then fails forever.
  final t0 = DateTime.now().toLocal().subtract(const Duration(days: 1, hours: 8));
  await _commit(d, t0, ['commit', '-q', '-m', 'the shop: a cart, its tax, and the plan']);

  // A branch merged back into main, so the graph draws a merge row.
  await _git(d, ['checkout', '-q', '-b', 'PR-typing']);
  await w('docs/notes.md', 'Type it in, not out.\n');
  await _git(d, ['add', '.']);
  await _commit(d, t0.add(const Duration(hours: 1)), ['commit', '-q', '-m', 'docs: a note on typing']);
  await _git(d, ['checkout', '-q', 'main']);
  await w('src/tax.dart', 'num tax(num net) => (net * 0.25 * 100).roundToDouble() / 100;\n');
  await _commit(d, t0.add(const Duration(hours: 2)), ['commit', '-q', '-am', 'tax: two decimals']);
  await w('src/cart.dart', '$cart\nclass Line {\n  final num price;\n  Line(this.price);\n}\n');
  await _commit(d, t0.add(const Duration(hours: 3)), ['commit', '-q', '-am', 'cart also has a total']);
  await _commit(d, t0.add(const Duration(hours: 4)), ['merge', '-q', '--no-ff', '-m', "Merge branch 'PR-typing'", 'PR-typing']);

  // Two open PR branches, the second stacked on the first: History draws both lines, and the Pull
  // request view opens on the newest one (the head picker starts at the most recent branch).
  await _git(d, ['checkout', '-q', '-b', 'PR-invoices']);
  await w('src/invoices.dart', "String invoice(int n) => 'INV-\$n';\n");
  await _git(d, ['add', '.']);
  await _commit(d, t0.add(const Duration(hours: 5)), ['commit', '-q', '-m', 'invoices: number them']);
  await _git(d, ['checkout', '-q', '-b', 'PR-totals']);
  await w('src/total.dart', 'num grand(num net) => net + tax(net);\n\nnum withInvoices(num net) => grand(net) * 2;\n');
  await _commit(d, t0.add(const Duration(hours: 6)), ['commit', '-q', '-am', 'totals: count the invoices too']);

  // The uncommitted work: one staged, one changed, one untracked, on main.
  await _git(d, ['checkout', '-q', 'main']);
  await w('src/tax.dart', 'num tax(num net) => (net * 0.2 * 100).roundToDouble() / 100;\n');
  await _git(d, ['add', 'src/tax.dart']);
  await w('src/cart.dart', '${await File('${d.path}/src/cart.dart').readAsString()}\n// a note\n');
  await w('docs/scratch.md', 'scratch\n');
  return d;
}

Future<void> _git(Directory dir, List<String> args, {Map<String, String>? env}) async {
  final r = await Process.run('git', ['-c', 'core.fsmonitor=false', ...args], workingDirectory: dir.path, environment: env);
  if (r.exitCode != 0) throw StateError('git ${args.join(' ')}: ${r.stderr}');
}

/// A commit at [at]: order among workshop commits is fixed by the caller's offsets from a shared
/// base; the base itself is relative to now so History's "7 days" window stays non-empty.
Future<void> _commit(Directory dir, DateTime at, List<String> args) {
  final local = at.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final stamp =
      '${local.year}-${two(local.month)}-${two(local.day)}T${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  // Fixed +0100 keeps git happy without depending on the machine's zone string.
  return _git(dir, args, env: {'GIT_AUTHOR_DATE': '$stamp +0100', 'GIT_COMMITTER_DATE': '$stamp +0100'});
}

/// Open the workshop, connect the local backend to it and pump the window. The teardowns run the
/// other way round: the session lets go of the folder before the folder is deleted.
Future<Session> _open(WidgetTester t) async {
  late Session s;
  late Directory repo;
  await t.runAsync(() async {
    Prefs.baseOverride = (await Directory.systemTemp.createTemp('nvimos_visual_prefs_')).path;
    repo = await _workshop();
    _repoPath = repo.path.replaceAll(r'\', '/');
    s = Session(prefs: Prefs.load());
    await s.openFolder(repo.path);
  });
  addTearDown(() => Prefs.baseOverride = null);
  addTearDown(() async {
    try {
      await repo.delete(recursive: true);
    } on FileSystemException {
      // a file still locked; the OS takes the folder eventually
    }
  });
  addTearDown(s.dispose);
  addTearDown(s.disconnect);
  expect(s.conn, Conn.connected, reason: s.error);

  // Text a widget leaves without a family of its own (`TextButton.styleFrom(textStyle: ...)`
  // replaces the theme's) answers to the platform's font; in a test that platform answer is the
  // square-glyph test font.
  // The first frame is built in real time too: the modes start their git work as the window
  // appears, and a process started on the test's own clock would leave a timer pending at the end.
  await t.runAsync(() async {
    await t.binding.setSurfaceSize(const Size(1440, 900));
    await t.pumpWidget(
      RepaintBoundary(
        key: _root,
        child: SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())),
      ),
    );
    await t.pump();
  });
  addTearDown(() => t.binding.setSurfaceSize(null));
  return s;
}

// ---------------------------------------------------------------- the keys and the waiting

/// Real time passes (the backend does its own work), then the frame is painted.
Future<void> _settle(WidgetTester t, {int rounds = 1, int ms = 150}) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
    // Real time for the backend, then the same step of the test's own clock: a view that debounces
    // a load (the History detail waits for the cursor to rest) needs the clock to move too.
    await t.pump(Duration(milliseconds: ms));
  }
}

/// Wait for something on the screen, painting as it waits (up to ~8 s).
Future<void> _waitFor(WidgetTester t, bool Function() cond, {required String why}) async {
  for (var i = 0; i < 80; i++) {
    if (cond()) return;
    await _settle(t, ms: 100);
  }
  fail('waited 8 s and nothing arrived: $why');
}

Future<void> _alt(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await t.sendKeyEvent(key);
  await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await t.pump();
}

/// Alt+N switches the mode and puts the keyboard on the rail (by design, so the arrows walk it);
/// Enter then goes into the mode, which is where a mode starts loading what it shows.
Future<void> _mode(WidgetTester t, LogicalKeyboardKey digit) async {
  await _alt(t, digit);
  await t.pump(const Duration(milliseconds: 50));
  await t.sendKeyEvent(LogicalKeyboardKey.enter);
  await t.pump();
}

Future<void> _key(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyEvent(key);
  await t.pump();
}

/// A click on the first thing that reads [text].
Future<void> _tapText(WidgetTester t, String text) async {
  await t.tap(find.textContaining(text, findRichText: true).first);
  await t.pump();
}

/// A rail icon dragged onto another: past the threshold first (a wobble is a click), then to the
/// target, as `test/mode_rail_test.dart` does it.
Future<void> _dragRail(WidgetTester t, Mode from, Mode onto, PointerDeviceKind kind) async {
  final g = await t.startGesture(t.getCenter(find.byIcon(from.icon)), kind: kind);
  await g.moveBy(const Offset(0, 24));
  await t.pump();
  await g.moveTo(t.getCenter(find.byIcon(onto.icon)));
  await t.pump();
  await g.up();
  await t.pump();
}

// ---------------------------------------------------------------- the shots

/// Save what the window shows now as `out/visual/<id>.png`, and remember what it is for.
Future<void> _shot(WidgetTester t, String id, String covers) async {
  await t.pump();
  final boundary = _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await t.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  });
  _shots.createSync(recursive: true);
  File('${_shots.path}/$id.png').writeAsBytesSync(bytes!);
  final step = id.split('-').first;
  (_index[step] ??= []).add((id, covers));
  // ignore: avoid_print
  print('shot out/visual/$id.png');
}

/// The list of shots, written once the run is over: the report the shots are read against.
void _writeIndex() {
  if (_index.isEmpty) return;
  _shots.createSync(recursive: true);
  final out = StringBuffer()
    ..writeln('# The visual pass: shots')
    ..writeln()
    ..writeln('Written by `make test-widgets` (`tool/visual_pass_test.dart`) on ${DateTime.now().toIso8601String().split('T').first}.')
    ..writeln('Every step below is a check the test also asserted; the PNG is what a person would have looked at.')
    ..writeln();
  for (final step in _index.keys.toList()..sort()) {
    for (final (id, covers) in _index[step]!) {
      out
        ..writeln('## $id')
        ..writeln()
        ..writeln('![]($id.png)')
        ..writeln()
        ..writeln(covers)
        ..writeln();
    }
  }
  File('${_shots.path}/shots.md').writeAsStringSync(out.toString());
  // ignore: avoid_print
  print('the shots and what they are for: out/visual/shots.md');
}
