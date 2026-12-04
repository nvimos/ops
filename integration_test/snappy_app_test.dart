import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/workspace.dart';
import 'package:nvimos_poc/ui/add_ignore_view.dart';
import 'package:nvimos_poc/ui/changes_view.dart';
import 'package:nvimos_poc/ui/file_tree.dart';
import 'package:nvimos_poc/ui/mode_rail.dart' show Mode, ModeRail;
import 'package:nvimos_poc/ui/pr_view.dart';
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/tasks/rows.dart';
import 'package:nvimos_poc/ui/tasks/tasks_nav.dart';
import 'package:nvimos_poc/ui/tasks/tasks_view.dart';
import 'package:nvimos_poc/ui/theme.dart';
import 'package:nvimos_poc/ui/widgets.dart';

import '../test/support/memory_sampler.dart';
import '../test/support/snappy.dart';
import '../test/support/snappy_files.dart';
import '../test/support/temp_dirs.dart';
import '../tool/planning_churn.dart' show PlanningChurn;

/// Snappy UI checks on the real app (`make snappy-app`, OpenSpec change `ops-snappy-ui-checks`):
/// the Tasks mode in a profile build on Windows, on the project snapshot, with the frame timings
/// the engine reports (build and raster time per frame). Each view and interaction is one key,
/// `<view>/<interaction>`; the driver (`test_driver/integration_test.dart`) records the run and
/// compares it with the baseline. The widget-count checks stay in `test/snappy_tasks_test.dart`.
///
/// Local mode (no Neovim): the folder is opened with the local backend, as `ops.exe <folder>` does.

const views = ['Inbox', 'Open tasks', 'To Do', 'In Progress', 'Needs Test', 'Done', 'Dropped', 'All tasks', 'Changes', 'Milestones'];

/// TASK-266: the planning churn ticks boxes in the fixture while the Tasks mode is measured, as an
/// agent at work would; `make snappy-app churn=0` builds with it off.
const churnOn = String.fromEnvironment('SNAPPY_CHURN', defaultValue: '1') != '0';

/// The facets switched again with a filter typed, under the churn (TASK-236's check).
const filtered = ['Open tasks', 'To Do', 'In Progress', 'All tasks', 'Changes'];
const filterQuery = 'ops';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  // The app's memory over both tests, phase by phase; the last test hands the report to the driver
  // as `memory`, which logs it apart from the frame timings.
  final memory = MemorySampler(process: 'ops (profile)');
  setUpAll(memory.start);

  testWidgets('snappy app: frame timings of every Tasks view', (t) async {
    // Cleaned up in tear-downs, so a failing run leaves nothing in %TEMP% either.
    final appData = await Directory.systemTemp.createTemp('nvimos_appdata_');
    Prefs.baseOverride = appData.path;
    addTearDown(() {
      Prefs.baseOverride = null;
      try {
        appData.deleteSync(recursive: true);
      } on FileSystemException {
        // in use: the OS temp cleanup gets it
      }
    });
    addTearDown(removeTempDirs); // the unpacked fixture
    final repo = await SnappyFixture.load().unpack();
    final s = Session(prefs: Prefs.memory());
    addTearDown(s.dispose);
    await s.openFolder(repo.path);
    final ws = Workspace(s);
    addTearDown(ws.dispose);
    for (var i = 0; i < 300 && !(ws.loaded && !ws.loading); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(ws.loaded, isTrue, reason: 'the fixture loads in local mode within 30 s');

    final key = GlobalKey<TasksViewState>();
    await t.pumpWidget(
      SessionScope(
        session: s,
        child: MaterialApp(theme: buildTheme(), home: Scaffold(body: TasksView(key: key, ws: ws))),
      ),
    );
    await settle(t);
    final b = key.currentState!.browser;
    final rows = find.descendant(of: find.byType(TaskRows), matching: find.byType(HoverRow));

    // Started after the first load, stopped before the tear-downs delete the fixture.
    final churn = PlanningChurn(repo.path, seed: 266);
    if (churnOn) churn.start();
    addTearDown(churn.stop);

    /// One measured interaction: its frames, plus the quiet frames after it until the engine has
    /// reported their timings (it sends them in batches).
    Future<void> measure(String name, Future<void> Function() input) =>
        binding.watchPerformance(() async {
          await input();
          await settle(t);
        }, reportKey: name);

    for (final view in views) {
      final entry = find.byWidgetPredicate((w) => w is NavItem && w.label == view);
      if (entry.evaluate().isEmpty) continue;
      memory.mark('Tasks $view');
      await measure('$view/switch', () => t.tap(entry.first));
      await press(t, LogicalKeyboardKey.arrowRight); // from the sidebar into the list
      await settle(t);
      if (b.rows().every((r) => r.isHeader)) continue;
      await measure('$view/open', () => press(t, LogicalKeyboardKey.keyJ));
      await measure('$view/move', () async {
        for (var i = 0; i < 5; i++) {
          await press(t, LogicalKeyboardKey.keyJ);
          await t.pump(const Duration(milliseconds: 60)); // key repeat pace
        }
      });
      final n = rows.evaluate().length;
      if (n > 0) await measure('$view/click', () => t.tap(rows.at(n > 1 ? 1 : 0)));
      if (b.selected == null) {
        await press(t, LogicalKeyboardKey.keyJ);
        await settle(t);
      }
      await measure('$view/detail', () => press(t, LogicalKeyboardKey.arrowRight));
      await press(t, LogicalKeyboardKey.arrowLeft);
      await settle(t);
    }

    // A filter typed, then the facets again: each switch should draw at once while the churn's
    // writes reload their files underneath (TASK-236).
    memory.mark('Tasks filtered');
    await t.enterText(find.descendant(of: find.byType(FilterField), matching: find.byType(TextField)), filterQuery);
    await settle(t);
    for (final view in filtered) {
      final entry = find.byWidgetPredicate((w) => w is NavItem && w.label == view);
      if (entry.evaluate().isEmpty) continue;
      await measure('$view/filtered switch', () => t.tap(entry.first));
    }

    await churn.stop();
    binding.reportData = {
      ...?binding.reportData,
      'churn': {'on': churnOn, 'writes': churn.writes, 'files': churn.touched.length, 'candidates': churn.files.length},
    };
    await t.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(minutes: 5)));

  // TASK-252: the file modes in the real shell on the file-list fixture (~1,500 rows, names made up),
  // the same interactions as `test/snappy_files_test.dart`: `<mode> mode/switch`, `/move`, `/wheel`,
  // `/stage`; Pull request also `/commits`.
  testWidgets('snappy app: frame timings of Changes, Add and Ignore and Pull request', (t) async {
    final appData = await Directory.systemTemp.createTemp('nvimos_appdata_');
    Prefs.baseOverride = appData.path;
    addTearDown(() {
      Prefs.baseOverride = null;
      try {
        appData.deleteSync(recursive: true);
      } on FileSystemException {
        // in use: the OS temp cleanup gets it
      }
    });
    addTearDown(removeTempDirs);
    final repo = await FilesFixture.load().unpack();
    final s = Session(prefs: Prefs.memory());
    addTearDown(s.dispose);
    await s.openFolder(repo.path);
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await settle(t);

    Future<void> measure(String name, Future<void> Function() input) =>
        binding.watchPerformance(() async {
          await input();
          await settle(t);
        }, reportKey: name);

    Future<void> until(bool Function() cond) async {
      for (var i = 0; i < 600 && !cond(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await t.pump();
      }
    }

    Future<void> moves(String key, LogicalKeyboardKey k) => measure(key, () async {
      for (var i = 0; i < 5; i++) {
        await press(t, k);
        await t.pump(const Duration(milliseconds: 60)); // key repeat pace
      }
    });

    /// A middle click turns the pane's wheel into steps; five notches; a middle click turns it back.
    Future<void> wheel(String key, Finder pane) async {
      final at = t.getCenter(pane);
      Future<void> middle() async {
        final g = await t.startGesture(at, kind: PointerDeviceKind.mouse, buttons: kMiddleMouseButton);
        await g.up();
        await t.pump();
      }

      await middle();
      await measure(key, () async {
        for (var i = 0; i < 5; i++) {
          t.binding.handlePointerEvent(PointerScrollEvent(position: at, scrollDelta: const Offset(0, 40)));
          await t.pump(const Duration(milliseconds: 60));
        }
      });
      await middle();
    }

    Future<void> select(Mode m) async => t.widget<ModeRail>(find.byType(ModeRail)).onSelect(m);

    memory.mark('Changes mode');
    await measure('Changes mode/switch', () => select(Mode.changes));
    final changes = t.state<ChangesViewState>(find.byType(ChangesView)).st;
    await until(() => changes.unstaged.isNotEmpty);
    await moves('Changes mode/move', LogicalKeyboardKey.keyJ);
    await wheel('Changes mode/wheel', find.byType(FileTree).last);
    await measure('Changes mode/stage', () => press(t, LogicalKeyboardKey.space));
    await until(() => !changes.busy);

    memory.mark('Add and Ignore mode');
    await measure('Add and Ignore mode/switch', () => select(Mode.addIgnore));
    final add = t.state<AddIgnoreViewState>(find.byType(AddIgnoreView)).st;
    await until(() => add.visible.isNotEmpty);
    await moves('Add and Ignore mode/move', LogicalKeyboardKey.keyJ);
    await wheel('Add and Ignore mode/wheel', find.descendant(of: find.byType(AddIgnoreView), matching: find.byType(ListView)).first);
    await measure('Add and Ignore mode/stage', () => press(t, LogicalKeyboardKey.space));
    await until(() => !add.actions.busy);

    memory.mark('Pull request mode');
    await measure('Pull request mode/switch', () => select(Mode.pullRequest));
    final pr = t.widget<PrView>(find.byType(PrView)).state!;
    await until(() => !pr.loading && (pr.diff?.files.isNotEmpty ?? false) && pr.commits.isNotEmpty);
    await moves('Pull request mode/move', LogicalKeyboardKey.keyJ);
    await wheel('Pull request mode/wheel', find.descendant(of: find.byType(PrView), matching: find.byType(FileTree)).first);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft, physicalKey: PhysicalKeyboardKey.controlLeft);
    await press(t, LogicalKeyboardKey.arrowDown); // FILES -> COMMITS
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft, physicalKey: PhysicalKeyboardKey.controlLeft);
    await settle(t);
    await moves('Pull request mode/commits', LogicalKeyboardKey.keyJ);

    await t.pumpWidget(const SizedBox());
    await s.disconnect();
    binding.reportData = {...?binding.reportData, 'memory': await memory.stop()};
  }, timeout: const Timeout(Duration(minutes: 5)));
}

/// A key press. The physical key is named: in a profile build keys have no debug names, which is
/// how `sendKeyEvent` finds the physical key on its own.
Future<void> press(WidgetTester t, LogicalKeyboardKey key) => t.sendKeyEvent(key, physicalKey: _physical[key]!);

final _physical = {
  LogicalKeyboardKey.keyJ: PhysicalKeyboardKey.keyJ,
  LogicalKeyboardKey.arrowRight: PhysicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.arrowLeft: PhysicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowDown: PhysicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.space: PhysicalKeyboardKey.space,
};

/// Frames until the interaction has drawn and the engine has sent its timings: the engine batches
/// frame timings, so a short real wait and one more frame flush them.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 16));
  }
  await Future<void>.delayed(const Duration(milliseconds: 1100));
  await t.pump();
}
