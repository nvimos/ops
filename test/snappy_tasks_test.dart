import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/workspace.dart';
import 'package:nvimos_poc/timing/ui_timing.dart';
import 'package:nvimos_poc/ui/tasks/rows.dart';
import 'package:nvimos_poc/ui/tasks/task_detail.dart';
import 'package:nvimos_poc/ui/tasks/tasks_nav.dart';
import 'package:nvimos_poc/ui/tasks/tasks_view.dart';
import 'package:nvimos_poc/ui/theme.dart';
import 'package:nvimos_poc/ui/widgets.dart';

import 'session_test.dart' show until;
import 'support/memory_sampler.dart';
import 'support/nvim.dart';
import 'support/snappy.dart';
import 'support/temp_dirs.dart';
import 'support/text_table.dart';

/// Snappy UI checks (OpenSpec change `ops-snappy-ui-checks`): the Tasks mode on a snapshot of a real
/// project (`test/fixtures/tasks_snappy.json`), every view, every interaction, from the input to
/// the painted frame.
///
/// Two kinds of limits:
/// - structural, the gate: what an interaction is allowed to set off. A cursor move or a row click
///   rebuilds no sidebar, no list header, no row content, recomputes no rows or counts and parses
///   nothing; no interaction builds more widgets than [work]; and what is parsed out of a task or a
///   change is parsed once (see [parsedPerRead]). Deterministic on any machine.
/// - time, reported: [ms] per interaction, p50 in the debug widget test (JIT, several times the
///   release cost). Over the limit is printed as slow, not failed: a busy machine (`make test` runs
///   two files at once) made every time 2-3x and failed runs with no code change. Only [wild] times
///   the limit fails, a hang or a large regression. Real frame budgets belong to a profile-mode run
///   of the app (`make snappy-app`, proposal item 1.7).
///
/// Tighten the limits as the code gets faster; refresh the fixture with `make snapshot`.

const views = [
  'Inbox',
  'Open tasks',
  'To Do',
  'In Progress',
  'Needs Test',
  'Done',
  'Dropped',
  'All tasks',
  'Changes',
  'Milestones',
];

/// Widgets built (rebuilt or new) per interaction, at most.
const work = {'switch': 3000, 'open': 3100, 'move': 1600, 'click': 1600, 'detail': 3000};

/// Milliseconds per interaction (p50 for the moves), at most.
const ms = {'switch': 1200.0, 'open': 1600.0, 'move': 400.0, 'click': 500.0, 'detail': 600.0};

/// A time this many times its [ms] limit fails the test; anything less over the limit is reported.
const wild = 10;

/// What a cursor move or a click must not rebuild.
const untouched = {TasksNav, NavItem, TaskListHeader, TaskRow, ChangeRow, InboxRow, MilestoneRow};

/// The fields parsed out of a task or a change that give a new object on a second read: parsed on
/// every read, which the counts above don't see (it rebuilds no widget more). The rows, the sidebar
/// counts and the inbox read them for every item, several times per key.
List<String> parsedPerRead(Workspace ws) {
  List<Object? Function()> of<E>(Iterable<E> items, Object? Function(E) read) =>
      [for (final item in items) () => read(item)];
  final tasks = ws.tasks, changes = ws.allChanges;
  final fields = {
    'Task.labels': of(tasks, (t) => t.labels),
    'Task.dependencies': of(tasks, (t) => t.dependencies),
    'Task.searchText': of(tasks, (t) => t.searchText),
    'Task.acceptance': of(tasks, (t) => t.acceptance),
    'Task.verify': of(tasks, (t) => t.verify),
    'Task.definitionOfDone': of(tasks, (t) => t.definitionOfDone),
    'Change.status': of(changes, (c) => c.status),
    'Change.taskId': of(changes, (c) => c.taskId),
    'Change.searchText': of(changes, (c) => c.searchText),
    'Change.allChecks': of(changes, (c) => c.allChecks),
  };
  return [
    for (final MapEntry(key: name, value: reads) in fields.entries)
      if (reads.any((read) => !identical(read(), read()))) '$name is parsed again on every read',
  ];
}

class Step {
  Step(this.ms, this.built, this.types);
  final double ms;
  final int built;
  final Map<Type, int> types;
}

void main() {
  testWidgets('snappy: every Tasks view on the fixture', (t) async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_appdata_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    final fixture = SnappyFixture.load();
    final (nvim, s, ws) = (await t.runAsync(() async {
      final repo = await fixture.unpack();
      final nvim = await TestNvim.start(cwd: repo);
      await nvim.connect().then((r) => r.close());
      final s = Session(port: nvim.port);
      await s.connect();
      final ws = Workspace(s);
      await until(() => ws.loaded && !ws.loading, timeout: const Duration(seconds: 30));
      return (nvim, s, ws);
    }))!;
    // The memory of the run (flutter_tester, Neovim not included), printed after the timings.
    final memory = MemorySampler(process: 'flutter_tester')..start();
    addTearDown(() => t.runAsync(memory.stop));
    final key = GlobalKey<TasksViewState>();
    await t.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      SessionScope(
        session: s,
        child: MaterialApp(theme: buildTheme(), home: Scaffold(body: TasksView(key: key, ws: ws))),
      ),
    );
    await t.pump();
    final b = key.currentState!.browser;

    Future<Step> step(Future<void> Function() input) async {
      final types = <Type, int>{};
      var built = 0;
      debugOnRebuildDirtyWidget = (e, _) {
        built++;
        types.update(e.widget.runtimeType, (n) => n + 1, ifAbsent: () => 1);
      };
      final sw = Stopwatch()..start();
      await input();
      await t.pump();
      final took = sw.elapsedMicroseconds / 1000;
      debugOnRebuildDirtyWidget = null;
      await t.pump(const Duration(milliseconds: 300)); // let hover and fades settle, not measured
      return Step(took, built, types);
    }

    expect((ws.tasks.isEmpty, ws.allChanges.any((c) => c.taskId != null)), (false, true), reason: 'there is something to read');
    final failures = parsedPerRead(ws);
    final slow = <String>[]; // over a time limit: reported, not failed (see [wild])
    // the printed tables: ms per interaction, widgets built per interaction, switches with a query
    final times = <List<Object?>>[], built = <List<Object?>>[], queried = <List<Object?>>[];

    void timed(String what, double took, String text) {
      if (took > ms[what]! * wild) {
        failures.add('$text, more than $wild x the limit');
      } else if (took > ms[what]!) {
        slow.add(text);
      }
    }

    // A layout overflow on the real data is a bug of its own, not a slow interaction: listed with the
    // view and step it showed up in, printed, and not failing the timing gate.
    var where = 'start';
    final overflows = <String>{};
    final flutterError = FlutterError.onError;
    FlutterError.onError = (d) {
      final text = d.exceptionAsString();
      if (text.contains('overflowed')) {
        // The widget that overflowed, by its place in the source (`file:///…/lib/…dart:line:col`).
        final at = RegExp(r'lib/[\w/]+\.dart:\d+').firstMatch(d.toString())?.group(0);
        overflows.add('$where: ${text.split('\n').first}${at == null ? '' : ' ($at)'}');
      } else {
        flutterError?.call(d);
      }
    };
    addTearDown(() => FlutterError.onError = flutterError);
    String fmt(double v) => v.toStringAsFixed(0).padLeft(4);

    void check(String view, String what, Step st) {
      if (st.built > work[what]!) failures.add('$view $what: built ${st.built} widgets, limit ${work[what]}');
      if (what != 'move') timed(what, st.ms, '$view $what: ${fmt(st.ms)} ms, limit ${ms[what]}');
    }

    /// A cursor move or a click: the cascade stays in the rows' highlight and the detail.
    void keepsTheRest(String view, String what, Step st, (Object, Object, int) before) {
      final hit = [for (final ty in untouched) if (st.types[ty] != null) '$ty ${st.types[ty]}'];
      if (hit.isNotEmpty) failures.add('$view $what rebuilt ${hit.join(', ')}');
      if (!identical(b.rows(), before.$1)) failures.add('$view $what recomputed the rows');
      if (!identical(b.navTasks(), before.$2)) failures.add('$view $what recomputed the sidebar counts');
      if ((UiTiming.instance.samples['tasks.rebuild']?.length ?? 0) != before.$3) failures.add('$view $what parsed files');
    }

    (Object, Object, int) snapshot() => (b.rows(), b.navTasks(), UiTiming.instance.samples['tasks.rebuild']?.length ?? 0);

    final rowFinder = find.descendant(of: find.byType(TaskRows), matching: find.byType(HoverRow));
    for (final view in views) {
      final entry = find.byWidgetPredicate((w) => w is NavItem && w.label == view);
      if (entry.evaluate().isEmpty) {
        failures.add('$view: no sidebar entry');
        continue;
      }
      where = '$view switch';
      memory.mark(view);
      final switched = await step(() => t.tap(entry.first));
      check(view, 'switch', switched);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight); // from the sidebar into the list
      await t.pump();
      final items = b.rows().where((r) => !r.isHeader).length;
      if (items == 0) {
        times.add([view, items, switched.ms.round()]);
        built.add([view, items, switched.built]);
        continue;
      }

      // The first j opens the detail panel: the list gets narrower and every row is laid out, and
      // built, again. Measured on its own; the moves after it keep the rows.
      where = '$view open';
      final opened = await step(() => t.sendKeyEvent(LogicalKeyboardKey.keyJ));
      check(view, 'open', opened);
      where = '$view move';
      final moves = <Step>[];
      for (var i = 0; i < 5; i++) {
        final before = snapshot();
        // The next task updates the detail panel in place (no new tree), and its scroll starts at
        // the top; checked from a scrolled panel on the first move.
        final panel = find.byType(TaskDetail).evaluate().firstOrNull;
        final scroll = find.descendant(of: find.byType(TaskDetail), matching: find.byType(Scrollable));
        final scrolled = i == 0 && panel != null && scroll.evaluate().isNotEmpty;
        if (scrolled) {
          t.state<ScrollableState>(scroll.first).position.jumpTo(200);
          await t.pump();
        }
        final st = await step(() => t.sendKeyEvent(LogicalKeyboardKey.keyJ));
        final next = find.byType(TaskDetail).evaluate().firstOrNull;
        if (panel != null && next != null && !identical(panel, next)) failures.add('$view move remounted the detail');
        if (scrolled && next != null && t.state<ScrollableState>(scroll.first).position.pixels != 0) {
          failures.add('$view move: the next task does not start at the top');
        }
        keepsTheRest(view, 'move', st, before);
        check(view, 'move', st);
        moves.add(st);
      }
      final sorted = [...moves.map((m) => m.ms)]..sort();
      final p50 = sorted[sorted.length ~/ 2];
      timed('move', p50, '$view move: p50 ${fmt(p50)} ms, limit ${ms['move']}');

      where = '$view click';
      final before = snapshot();
      final rowCount = rowFinder.evaluate().length;
      final clicked = await step(() => t.tap(rowFinder.at(rowCount > 1 ? 1 : 0)));
      keepsTheRest(view, 'click', clicked, before);
      check(view, 'click', clicked);
      if (b.selected == null) await t.sendKeyEvent(LogicalKeyboardKey.keyJ); // the click closed it

      where = '$view detail';
      final detail = await step(() => t.sendKeyEvent(LogicalKeyboardKey.arrowRight));
      check(view, 'detail', detail);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft); // back to the list
      await t.pump();

      final mostMove = moves.map((m) => m.built).reduce((a, c) => a > c ? a : c);
      times.add([view, items, for (final v in [switched.ms, opened.ms, p50, clicked.ms, detail.ms]) v.round()]);
      built.add([view, items, switched.built, opened.built, mostMove, clicked.built, detail.built]);
    }
    // Facet switches with a query typed (OpenSpec change ops-tasks-incremental-reload): the switch
    // filters what is in memory; it reads no file, parses nothing, starts no load.
    where = 'query';
    memory.mark('query');
    await t.enterText(find.descendant(of: find.byType(TaskListHeader), matching: find.byType(EditableText)), 'ops');
    await t.pump(const Duration(milliseconds: 300));
    final count = UiTiming.instance.samples;
    int n(String name) => count[name]?.length ?? 0;
    for (final view in ['Open tasks', 'In Progress', 'All tasks', 'Inbox', 'Changes']) {
      final entry = find.byWidgetPredicate((w) => w is NavItem && w.label == view);
      if (entry.evaluate().isEmpty) continue;
      where = '$view switch, query';
      final (loads, parses, partial) = (n('tasks.load'), n('tasks.rebuild'), n('tasks.loadPaths'));
      final st = await step(() => t.tap(entry.first));
      check('$view, query', 'switch', st);
      if (n('tasks.load') != loads || n('tasks.loadPaths') != partial) failures.add('$view switch with a query read files');
      if (n('tasks.rebuild') != parses) failures.add('$view switch with a query parsed files');
      queried.add([view, b.rows().where((r) => !r.isHeader).length, st.ms.round(), st.built]);
    }

    const columns = ['tasks', 'switch', 'open', 'move', 'click', 'detail'];
    // ignore: avoid_print
    print([
      'snappy tasks: ${fixture.source}, ${ws.tasks.length} tasks; move is the p50 of 5 moves and the most widgets one built',
      '',
      textTable(['view', ...columns], times, title: 'time, ms'),
      '',
      textTable(['view', ...columns], built, title: 'widgets built'),
      '',
      textTable(['view', 'tasks', 'ms', 'widgets'], queried, title: 'switch with the query "ops" typed'),
      if (slow.isNotEmpty) ...['', 'slow (over a time limit, reported only):', ...slow],
      if (overflows.isNotEmpty) ...['', 'layout overflows (not timing failures):', ...overflows],
    ].join('\n'));

    await t.runAsync(() async {
      await memory.finish('snappy_tasks');
      ws.dispose();
      s.dispose();
      await nvim.stop();
    });
    expect(failures, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
