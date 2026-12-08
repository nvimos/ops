import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/add_ignore_view.dart';
import 'package:nvimos_poc/ui/changes_view.dart';
import 'package:nvimos_poc/ui/dirs_view.dart';
import 'package:nvimos_poc/ui/history_view.dart';
import 'package:nvimos_poc/ui/mode_rail.dart' show Mode, ModeRail;
import 'package:nvimos_poc/ui/pr_view.dart';
import 'package:nvimos_poc/ui/settings_view.dart';
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/tasks/tasks_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/pump_until.dart';
import 'support/snappy_files.dart';
import 'support/temp_dirs.dart';
import 'support/tooltip_semantics.dart';
import 'support/view_backend.dart';

/// A window resize in the real shell with every mode built and loaded (the files fixture, local
/// backend): what one width change costs, in render objects laid out and debug milliseconds.
void main() {
  // The stack that skipped hidden modes in 2026-11 left them dirty and the semantics pass asserted
  // (`!semantics.parentDataDirty`, `!childSemantics.renderObject._needsLayout`) once a hidden mode
  // changed. Here hidden modes change (a git hint reloads the shared status) with semantics on,
  // across resizes and switches.
  testWidgets('hidden modes that change, resizes and switches leave no dirty semantics', (t) async {
    final semantics = t.ensureSemantics();
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = Session(port: 1, prefs: Prefs.memory())
      ..conn = Conn.connected
      ..backend = ViewBackend()
      ..repo = RepoInfo({'cwd': '/repo', 'root': '/repo'});
    addTearDown(s.dispose);
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await t.pump(const Duration(milliseconds: 600));
    void show(Mode m) => t.widget<ModeRail>(find.byType(ModeRail)).onSelect(m);
    for (final m in Mode.values) {
      show(m);
      await t.pump(const Duration(milliseconds: 600));
    }
    for (final (i, m) in [Mode.changes, Mode.help, Mode.pullRequest, Mode.addIgnore].indexed) {
      s.gitHint = {'refs': true};
      s.gitChanged.value++;
      s.historyChanged.value++;
      await t.pump(const Duration(milliseconds: 300));
      t.view.physicalSize = Size(1600 - 40.0 * (i + 1), 1000);
      await t.pump(const Duration(milliseconds: 300));
      show(m);
      await t.pump(const Duration(milliseconds: 600));
      expect(t.takeException(), isNull, reason: 'shown ${m.name}');
    }
    show(Mode.changes);
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('CHANGES'), findsWidgets, reason: 'the shown mode is laid out at the new size and found');
    expect(find.byType(HistoryView), findsNothing, reason: 'hidden modes stay offstage for finders');
    await expectTooltipsInSemantics(t);
    semantics.dispose();
  }, timeout: const Timeout(Duration(seconds: 60)));

  testWidgets('a window resize lays out only the shown mode', (t) async {
    late Session s;
    await t.runAsync(() async {
      Prefs.baseOverride = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_appdata_')).path;
      final repo = await FilesFixture.load().unpack();
      s = Session(prefs: Prefs.load());
      await s.openFolder(repo.path);
      await t.binding.setSurfaceSize(const Size(1400, 900));
      await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
      await t.pump();
    });
    addTearDown(() => Prefs.baseOverride = null);
    addTearDown(() => t.binding.setSurfaceSize(null));
    expect(s.conn, Conn.connected, reason: s.error);

    Future<void> settle() async {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 100));
    }

    // What each mode shows has been read. The modes stay built, so a hidden one answers too.
    W view<W extends Widget>() => t.widget<W>(find.byType(W, skipOffstage: false));
    bool loaded(Mode m) => switch (m) {
      Mode.pullRequest => view<PrView>().state!.branches != null && !view<PrView>().state!.loading,
      Mode.changes => t.state<ChangesViewState>(find.byType(ChangesView, skipOffstage: false)).st.diff != null,
      Mode.addIgnore => view<AddIgnoreView>().state.store.status != null,
      Mode.history => view<HistoryView>().state.detail.value != null && !view<HistoryView>().state.loading,
      Mode.tasks => view<TasksView>().ws.loaded && !view<TasksView>().ws.loading,
      Mode.repos => !view<DirsView>().state.loading && !view<DirsView>().state.browser.scanning,
      Mode.settings => !view<SettingsView>().state.detecting,
      Mode.log || Mode.help => true,
    };

    Future<void> show(Mode m) async {
      t.widget<ModeRail>(find.byType(ModeRail)).onSelect(m);
      await t.pump();
      await pumpUntil(t, () => loaded(m), timeout: const Duration(seconds: 60));
      expect(loaded(m), isTrue, reason: '${m.name} never loaded');
      for (var i = 0; i < 3; i++) {
        await settle(); // what the load sets off: the preview, reading ahead, bringing a row into view
      }
    }

    // Every mode shown once, so each has loaded what it shows.
    for (final m in Mode.values) {
      await show(m);
    }

    /// Five width changes while [m] shows: p50 ms and the most layout calls of one.
    Future<(double, int)> resizes(Mode m) async {
      await show(m);
      final times = <double>[];
      var most = 0;
      for (var i = 0; i < 5; i++) {
        final size = Size(i.isEven ? 1420 : 1400, 900);
        debugProfileLayoutsEnabled = true;
        FlutterTimeline.debugCollectionEnabled = true;
        final sw = Stopwatch()..start();
        await t.binding.setSurfaceSize(size);
        await t.pump();
        times.add(sw.elapsedMicroseconds / 1000);
        final laid = FlutterTimeline.debugCollect().aggregatedBlocks.fold(0, (n, b) => n + b.count);
        FlutterTimeline.debugCollectionEnabled = false;
        debugProfileLayoutsEnabled = false;
        if (laid > most) most = laid;
        await t.pump(const Duration(milliseconds: 300)); // Help's reflow after a width change
      }
      times.sort();
      return (times[2], most);
    }

    // Before TASK-198 (an IndexedStack): about 4,500 layout calls per width change in each of these,
    // 100-160 ms; the hidden modes were nine tenths of it. The shown mode alone: 120-370.
    final rows = <String>[], over = <String>[];
    for (final m in [Mode.help, Mode.changes, Mode.tasks]) {
      final (ms, laid) = await resizes(m);
      rows.add('${m.name.padRight(8)} ${ms.toStringAsFixed(1).padLeft(6)} ms  ${'$laid'.padLeft(6)} layouts');
      if (laid > 1500) over.add('${m.name}: $laid layout calls, at most 1500: are hidden modes laid out again?');
    }
    // ignore: avoid_print
    print('window resize, p50 ms and layout calls per width change:\n${rows.join('\n')}');

    // Nothing left reading the fixture when the session goes.
    await pumpUntil(t, () => Mode.values.every(loaded));
    for (var i = 0; i < 3; i++) {
      await settle();
    }
    await t.runAsync(() async {
      await t.pumpWidget(const SizedBox());
      await s.disconnect();
      s.dispose();
    });
    await t.pump(const Duration(seconds: 2));
    expect(over, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
