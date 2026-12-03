import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/add_ignore.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/add_ignore_view.dart';
import 'package:nvimos_poc/ui/preview_pane.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/temp_dirs.dart';

/// About 1,500 rows in the shape of a home folder: deep folders, many files per folder, every
/// section (TASK-251).
Status bigStatus({int n = 1500}) {
  final files = <Map<String, Object?>>[];
  for (var i = 0; i < n; i++) {
    final depth = 1 + i % 5;
    final path = [for (var d = 0; d < depth; d++) 'd${(i ~/ (7 + d)) % (3 + d * 2)}x$d', 'f$i.${['md', 'txt', 'json', 'dart'][i % 4]}'].join('/');
    final kind = i % 50 == 0 ? 'staged' : (i % 9 == 0 ? 'changed' : 'untracked');
    files.add({
      'path': path,
      'index': kind == 'staged' ? 'M' : (kind == 'untracked' ? '?' : ' '),
      'worktree': kind == 'changed' ? 'M' : (kind == 'untracked' ? '?' : ' '),
      'staged': kind == 'staged',
      'unstaged': kind == 'changed' || kind == 'untracked',
      'untracked': kind == 'untracked',
    });
  }
  return Status({'branch': 'main', 'files': files});
}

/// Rebuilds per widget type while [body] runs.
Future<Map<String, int>> rebuildsDuring(Future<void> Function() body) async {
  final counts = <String, int>{};
  debugOnRebuildDirtyWidget = (e, _) => counts.update('${e.widget.runtimeType}', (v) => v + 1, ifAbsent: () => 1);
  try {
    await body();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return counts;
}

void main() {
  late Session session;
  late AddIgnoreState state;

  Future<AddIgnoreViewState> mount(WidgetTester t, String side) async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_aimove_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    session = Session();
    session.prefs.setText(Settings.sideViewKey, side);
    session.store.status = bigStatus();
    state = AddIgnoreState(session);
    addTearDown(() {
      state.dispose();
      session.dispose();
    });
    await t.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(SessionScope(
      session: session,
      child: MaterialApp(theme: buildTheme(), home: Scaffold(body: AddIgnoreView(state: state))),
    ));
    final view = t.state<AddIgnoreViewState>(find.byType(AddIgnoreView));
    view.focus.requestFocus();
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    return view;
  }

  Future<void> unmount(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  for (final side in ['ignore', 'preview']) {
    // Before TASK-251: about 1,690 rebuilds per move (every row on screen, with its buttons and
    // tooltips, plus the header and the filter); 62-84 ms per move in debug.
    testWidgets('a cursor move over 1,500 rows rebuilds two rows, not the list ($side pane)', (t) async {
      await mount(t, side);
      final items = state.items, rows = state.visible;
      const moves = 40;
      final watch = Stopwatch()..start();
      final counts = await rebuildsDuring(() async {
        for (var i = 0; i < moves; i++) {
          await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await t.pump();
        }
      });
      watch.stop();
      final total = counts.values.fold(0, (a, b) => a + b);
      // ignore: avoid_print
      print('[$side] per move: ${(total / moves).toStringAsFixed(1)} rebuilds, '
          '${(watch.elapsedMicroseconds / moves / 1000).toStringAsFixed(2)} ms (debug)');
      expect(state.cursor, moves);
      expect(identical(state.items, items) && identical(state.visible, rows), isTrue, reason: 'a move keeps the derived lists');
      expect(counts['TextField'], isNull, reason: 'the filter does not rebuild');
      expect(counts['SectionHeader'] ?? 0, lessThanOrEqualTo(2), reason: 'headers only as they scroll in');
      expect(total / moves, lessThan(200), reason: 'two rows and the count, not every row on screen');
      await unmount(t);
    });
  }

  testWidgets('the preview loads the row the cursor rests on, not every row it passes', (t) async {
    final view = await mount(t, 'preview');
    for (var i = 0; i < 10; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump(const Duration(milliseconds: 16)); // a held key: quicker than the rest time
    }
    await t.pump(AddIgnoreViewState.previewRest * 2);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump();
    final pane = t.widget<PreviewPane>(find.byType(PreviewPane));
    expect(pane.state.paths, [state.visible[10].path]);
    expect(view.mounted, isTrue);
    await unmount(t);
  });
}
