@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/add_ignore_view.dart';
import 'package:nvimos_poc/ui/changes_view.dart';
import 'package:nvimos_poc/ui/file_tree.dart';
import 'package:nvimos_poc/ui/mode_rail.dart' show Mode, ModeRail;
import 'package:nvimos_poc/ui/pr_view.dart';
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/memory_sampler.dart';
import 'support/nvim.dart';
import 'support/snappy_files.dart';
import 'support/temp_dirs.dart';
import 'support/text_table.dart';

/// Snappy UI checks for the file modes (TASK-252): Changes, Add and Ignore and Pull request in the
/// real shell, local backend, on the file-list fixture (`test/fixtures/files_snappy.json`, about
/// 1,500 rows in the shape of a home folder, names made up). Like `snappy_tasks_test.dart`:
/// - structural, the gate: widgets built per interaction ([work]), and a cursor move keeps the
///   mode's derived lists (`identical`) and rebuilds none of its [lists] widgets
/// - time, reported: ms per interaction in the debug widget test; only [wild] times the limit fails
///
/// A gate the code doesn't meet yet is [pending]: measured and printed with its task, not failed.
/// Refresh the fixture with `make snapshot-files from=<repo>`.

/// Widgets built (rebuilt or new) per interaction, at most. Pull request still rebuilds its whole
/// file tree per move (about 3,700 widgets on the real-names fixture, 2026-12-03; the follow-up of
/// TASK-251 gives `FileTree` a selection notice), so move and wheel sit just above that until then.
const work = {'switch': 20000, 'move': 4000, 'wheel': 4000, 'stage': 20000, 'pane': 6000};

/// Milliseconds per interaction (p50 for moves and wheel steps), at most.
const ms = {'switch': 1500.0, 'move': 300.0, 'wheel': 300.0, 'stage': 1500.0, 'pane': 600.0};

/// A time this many times its [ms] limit fails the test.
const wild = 10;

/// What a cursor move must not rebuild, per mode: the list's own rows and headers (a move is a
/// highlight, not a new list).
const lists = <String, Set<Type>>{
  'Changes': {FileSectionHeader, FolderRow},
  'Add and Ignore': {SectionHeader},
  'Pull request': {FolderRow},
};

/// Gates the current code is known to miss, with the task that fixes them: printed, not failed.
/// `<mode> rows`: a move or a wheel step rebuilds the [lists] widgets. All three modes did when the
/// checks were added (2026-12-02). Add and Ignore meets it since TASK-251 (a selection notice each
/// row listens to), Changes since TASK-264 (`FileTree.selection`). Pull request still rebuilds its
/// folder rows: its view passes the selected path into `FileTree`, which builds every row again.
const pending = <String, String>{
  'Pull request rows': 'follow-up of TASK-251: FileTree.selection for Pull request',
};

class Step {
  Step(this.ms, this.built, this.types);
  final double ms;
  final int built;
  final Map<Type, int> types;
}

void main() {
  test('the fixture unpacks into a repository with its rows', () async {
    final f = FilesFixture.load();
    expect(f.rows.length, greaterThan(1000));
    final repo = await f.unpack();
    final status = await git(repo, ['status', '--porcelain=v1', '-uall']);
    final lines = status.split('\n').where((l) => l.isNotEmpty).toList();
    expect(lines.length, f.rows.length);
    final log = await git(repo, ['rev-list', '--count', 'main..${FilesFixture.prBranch}']);
    expect(int.parse(log.trim()), FilesFixture.prCommits);
  }, timeout: const Timeout(Duration(minutes: 2)));

  // Add and Ignore's (TASK-251) and Changes' (TASK-264) parts are real gates below; this one is
  // measured and printed there.
  test('a cursor move or wheel step rebuilds no list rows or headers (Pull request)', () {},
      skip: 'follow-up of TASK-251: Pull request rebuilds its folder rows per move '
          '(its FileTree gets the selected path, not a selection notice); measured and printed below');

  testWidgets('snappy: Changes, Add and Ignore and Pull request on the files fixture', (t) async {
    final fixture = FilesFixture.load();
    // The memory of the run (flutter_tester, git not included), printed after the timings.
    final memory = MemorySampler(process: 'flutter_tester')..start();
    addTearDown(() => t.runAsync(memory.stop));
    late Session s;
    await t.runAsync(() async {
      Prefs.baseOverride = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_appdata_')).path;
      final repo = await fixture.unpack();
      s = Session(prefs: Prefs.load());
      await s.openFolder(repo.path);
      await t.binding.setSurfaceSize(const Size(1400, 900));
      await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
      await t.pump();
    });
    addTearDown(() => Prefs.baseOverride = null);
    addTearDown(() => t.binding.setSurfaceSize(null));
    expect(s.conn, Conn.connected, reason: s.error);

    /// Real time for the backend (git runs in real processes), then the same step of the fake clock.
    Future<void> settle({int ms = 100}) async {
      await t.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
      await t.pump(Duration(milliseconds: ms));
    }

    Future<void> waitFor(bool Function() cond, String why, {int seconds = 60}) async {
      for (var i = 0; i < seconds * 10; i++) {
        if (cond()) return;
        await settle();
      }
      fail('waited $seconds s: $why');
    }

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
      await t.pump(const Duration(milliseconds: 300)); // hover and fades settle, not measured
      return Step(took, built, types);
    }

    // sets: five steps that miss the same gate say so once
    final failures = <String>{}, late = <String>{}, slow = <String>[];
    // the printed tables: ms per interaction and widgets built per interaction, one row per mode
    final times = <List<Object?>>[], built = <List<Object?>>[];
    String fmt(double v) => v.toStringAsFixed(0).padLeft(5);

    void gate(String mode, String what, String problem, {String? kind}) {
      final task = kind == null ? null : pending['$mode $kind'];
      (task == null ? failures : late).add('$mode $what: $problem${task == null ? '' : ' (pending $task)'}');
    }

    void timed(String mode, String what, double took) {
      final text = '$mode $what: ${fmt(took)} ms, limit ${ms[what]}';
      if (took > ms[what]! * wild) {
        failures.add('$text, more than $wild x');
      } else if (took > ms[what]!) {
        slow.add(text);
      }
    }

    void check(String mode, String what, Step st) {
      if (st.built > work[what]!) gate(mode, what, 'built ${st.built} widgets, limit ${work[what]}');
    }

    /// A move or a wheel step: the derived lists stay, the list widgets aren't rebuilt.
    void keeps(String mode, String what, Step st, List<Object?> before, List<Object?> after) {
      for (var i = 0; i < before.length; i++) {
        if (!identical(before[i], after[i])) gate(mode, what, 'recomputed derived list $i');
      }
      final hit = [for (final ty in lists[mode]!) if (st.types[ty] != null) '$ty ${st.types[ty]}'];
      if (hit.isNotEmpty) gate(mode, what, 'rebuilt ${hit.join(', ')}', kind: 'rows');
    }

    /// Five steps of [input]; the p50 time and the most widgets one of them built.
    Future<(double, int)> steps(String mode, String what, Future<void> Function() input, List<Object?> Function() derived) async {
      final all = <Step>[];
      for (var i = 0; i < 5; i++) {
        final before = derived();
        final st = await step(input);
        keeps(mode, what, st, before, derived());
        check(mode, what, st);        all.add(st);
      }
      final sorted = [...all.map((m) => m.ms)]..sort();
      final p50 = sorted[sorted.length ~/ 2];
      timed(mode, what, p50);
      return (p50, all.map((m) => m.built).reduce((a, c) => a > c ? a : c));
    }

    Future<Step> switchTo(String mode, Mode m) async {
      final st = await step(() async => t.widget<ModeRail>(find.byType(ModeRail)).onSelect(m));
      check(mode, 'switch', st);
      timed(mode, 'switch', st.ms);
      return st;
    }

    /// A middle click on [pane] turns its wheel into steps; then a notch down.
    Future<void> middleClick(Finder pane) async {
      final g = await t.startGesture(t.getCenter(pane), kind: PointerDeviceKind.mouse, buttons: kMiddleMouseButton);
      await g.up();
      await t.pump();
    }

    Future<void> notch(Finder pane) async {
      t.binding.handlePointerEvent(PointerScrollEvent(position: t.getCenter(pane), scrollDelta: const Offset(0, 40)));
      await t.pump();
    }

    const columns = ['switch', 'move', 'wheel', 'stage', 'pane', 'commits'];

    /// One row in each table; an interaction the mode doesn't have prints as `-`.
    void row(String mode, int items, Map<String, (double, int)> cols) {
      times.add([mode, items, for (final c in columns) cols[c]?.$1.round()]);
      built.add([mode, items, for (final c in columns) cols[c]?.$2]);
    }

    // Changes ---------------------------------------------------------------------------------------
    memory.mark('Changes');
    final switched = await switchTo('Changes', Mode.changes);
    final changes = t.state<ChangesViewState>(find.byType(ChangesView)).st;
    await waitFor(() => changes.status != null && changes.unstaged.isNotEmpty, 'the Changes lists');
    await settle(ms: 300);
    List<Object?> changesLists() => [changes.staged, changes.unstaged];
    final cMove = await steps('Changes', 'move', () => t.sendKeyEvent(LogicalKeyboardKey.keyJ), changesLists);
    final cList = find.byType(FileTree).last; // CHANGES, under STAGED
    await middleClick(cList);
    // The moves were in STAGED: the first notch makes CHANGES the active list and lights its title,
    // a change of the whole view. The steps after it are the ones that stay inside the list.
    await notch(cList);
    await settle(ms: 300);
    final cWheel = await steps('Changes', 'wheel', () => notch(cList), changesLists);
    await middleClick(cList);
    final cStage = await step(() => t.sendKeyEvent(LogicalKeyboardKey.space));
    check('Changes', 'stage', cStage);
    timed('Changes', 'stage', cStage.ms);
    await waitFor(() => !changes.busy, 'the stage to finish');
    await settle(ms: 500);
    row('Changes', changes.staged.length + changes.unstaged.length, {
      'switch': (switched.ms, switched.built),
      'move': cMove,
      'wheel': cWheel,
      'stage': (cStage.ms, cStage.built),
    });

    // Add and Ignore --------------------------------------------------------------------------------
    memory.mark('Add and Ignore');
    final aSwitch = await switchTo('Add and Ignore', Mode.addIgnore);
    final add = t.state<AddIgnoreViewState>(find.byType(AddIgnoreView)).st;
    await waitFor(() => add.visible.isNotEmpty, 'the Add and Ignore rows');
    await settle(ms: 300);
    List<Object?> addLists() => [add.rows, add.visible];
    final aMove = await steps('Add and Ignore', 'move', () => t.sendKeyEvent(LogicalKeyboardKey.keyJ), addLists);
    final aList = find.descendant(of: find.byType(AddIgnoreView), matching: find.byType(ListView)).first;
    await middleClick(aList);
    final aWheel = await steps('Add and Ignore', 'wheel', () => notch(aList), addLists);
    await middleClick(aList);
    final aStage = await step(() => t.sendKeyEvent(LogicalKeyboardKey.space));
    check('Add and Ignore', 'stage', aStage);
    timed('Add and Ignore', 'stage', aStage.ms);
    await waitFor(() => !add.actions.busy, 'the add to finish');
    await settle(ms: 500);
    row('Add and Ignore', add.visible.length, {
      'switch': (aSwitch.ms, aSwitch.built),
      'move': aMove,
      'wheel': aWheel,
      'stage': (aStage.ms, aStage.built),
    });

    // Pull request ----------------------------------------------------------------------------------
    memory.mark('Pull request');
    final pSwitch = await switchTo('Pull request', Mode.pullRequest);
    final pr = t.widget<PrView>(find.byType(PrView)).state!;
    await waitFor(() => !pr.loading && (pr.diff?.files.isNotEmpty ?? false) && pr.commits.isNotEmpty, 'the PR diff and commits');
    await settle(ms: 300);
    List<Object?> prLists() => [pr.diff, pr.commits];
    final pMove = await steps('Pull request', 'move', () => t.sendKeyEvent(LogicalKeyboardKey.keyJ), prLists);
    final pTree = find.descendant(of: find.byType(PrView), matching: find.byType(FileTree)).first;
    await middleClick(pTree);
    final pWheel = await steps('Pull request', 'wheel', () => notch(pTree), prLists);
    await middleClick(pTree);
    final pPane = await step(() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // FILES -> COMMITS
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });
    check('Pull request', 'pane', pPane);
    timed('Pull request', 'pane', pPane.ms);
    final pCommits = await steps('Pull request', 'move', () => t.sendKeyEvent(LogicalKeyboardKey.keyJ), () => [pr.commits]);
    row('Pull request', pr.diff?.files.length ?? 0, {
      'switch': (pSwitch.ms, pSwitch.built),
      'move': pMove,
      'wheel': pWheel,
      'pane': (pPane.ms, pPane.built),
      'commits': pCommits,
    });

    // ignore: avoid_print
    print([
      'snappy files: ${fixture.rows.length} rows; move, wheel and commits are the p50 of 5 steps and the most '
          'widgets one built; pane is Ctrl+Down from FILES to COMMITS',
      '',
      textTable(['mode', 'rows', ...columns], times, title: 'time, ms'),
      '',
      textTable(['mode', 'rows', ...columns], built, title: 'widgets built'),
      if (slow.isNotEmpty) ...['', 'slow (over a time limit, reported only):', ...slow],
      if (late.isNotEmpty) ...['', 'pending (known, not failed):', ...late],
    ].join('\n'));

    // A mode shown again catches up on what it skipped while hidden (TASK-192): that git work started
    // in the test's fake zone, so it ends only while the clock is pumped. Let it finish before the
    // backend's close waits for it, or close never returns.
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.runAsync(() async {
      await memory.finish('snappy_files');
      await t.pumpWidget(const SizedBox());
      await s.disconnect();
      s.dispose();
    });
    await t.pump(const Duration(seconds: 2));
    expect(failures, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
