@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/changes.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/changes_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/nvim.dart';
import 'support/temp_dirs.dart';

/// The Changes preview on a real git repository while Down is held (TASK-264): every step shows the
/// selected file's diff at once, in Unified and Split, never the file before it.
void main() {
  testWidgets('Changes: holding Down shows each file\'s diff, Unified and Split', (t) async {
    final prefsDir = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_step_prefs_'));
    Prefs.baseOverride = prefsDir.path;
    addTearDown(() => Prefs.baseOverride = null);

    final s = Session(prefs: Prefs.load());
    var closed = false;
    addTearDown(() async {
      if (closed) return;
      await t.runAsync(() async {
        await s.disconnect();
        s.dispose();
      });
      closed = true;
    });

    const count = 8;
    final paths = [for (var i = 0; i < count; i++) 'f$i.txt'];
    final markers = [for (var i = 0; i < count; i++) 'STEP-MARKER-${i.toString().padLeft(2, '0')}-qzx'];

    await t.runAsync(() async {
      final repo = await makeRepo();
      for (var i = 0; i < count; i++) {
        await File('${repo.path}/${paths[i]}').writeAsString('old $i\n');
      }
      await git(repo, ['add', '.']);
      await git(repo, ['commit', '-q', '-m', 'step files']);
      for (var i = 0; i < count; i++) {
        await File('${repo.path}/${paths[i]}').writeAsString('old $i\n${markers[i]}\n');
      }
      await s.openFolder(repo.path);
    });
    expect(s.conn, Conn.connected, reason: s.error);

    await t.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final key = GlobalKey<ChangesViewState>();
    await t.pumpWidget(SessionScope(
      session: s,
      child: MaterialApp(theme: buildTheme(), home: Scaffold(body: ChangesView(key: key))),
    ));

    Future<void> settle({int ms = 50}) async {
      await t.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
      await t.pump(Duration(milliseconds: ms));
    }

    Future<void> waitFor(bool Function() cond, String why) async {
      for (var i = 0; i < 600; i++) {
        if (cond()) return;
        await settle();
      }
      fail('waited 30 s: $why');
    }

    final st = key.currentState!.st;
    await waitFor(
      () => st.status != null && st.unstaged.length == count && st.diff != null && !st.diffPending && st.selected == paths.first,
      'the Changes list and its first diff',
    );
    // The tracked files' diffs come as one batch: every held step must be a cache hit.
    await waitFor(() => paths.every((p) => st.debugCached(p, staged: false)), 'the diff batch');
    expect(st.staged, isEmpty);
    expect(st.pane, ChangesPane.unstaged);
    expect(st.layout, DiffLayout.unified);

    key.currentState!.focus.requestFocus();
    await t.pump();
    expect(key.currentState!.focus.hasFocus, isTrue);

    void expectShown(int i) {
      final marker = markers[i], previous = i > 0 ? markers[i - 1] : null;
      expect(st.selected, paths[i]);
      expect(st.diff?.path, paths[i]);
      expect(st.diffPending, isFalse);
      expect(t.widget<ChangesDiff>(find.byType(ChangesDiff)).file.path, paths[i]);
      final diff = find.byType(ChangesDiff);
      expect(find.descendant(of: diff, matching: find.textContaining(marker, findRichText: true)), findsOneWidget);
      if (previous != null) {
        expect(find.descendant(of: diff, matching: find.textContaining(previous, findRichText: true)), findsNothing,
            reason: 'the previous file\'s diff is still on screen');
      }
    }

    /// Down held from the first file through the last, 33 ms between steps.
    Future<void> holdThrough() async {
      expectShown(0);
      await t.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
      await t.pump(const Duration(milliseconds: 33));
      expectShown(1);
      for (var i = 2; i < count; i++) {
        await t.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
        await t.pump(const Duration(milliseconds: 33));
        expectShown(i);
      }
      await t.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
      // At rest the last file stays, with no late load of the file before it.
      await settle(ms: 300);
      expectShown(count - 1);
    }

    await holdThrough();

    // v: Split, back to the first file, and hold through again.
    await t.sendKeyEvent(LogicalKeyboardKey.keyV, character: 'v');
    await t.pump();
    expect(st.layout, DiffLayout.sideBySide);
    expectShown(count - 1);
    await t.sendKeyEvent(LogicalKeyboardKey.keyG, character: 'g');
    await t.sendKeyEvent(LogicalKeyboardKey.keyG, character: 'g');
    await t.pump();
    expect(st.selected, paths.first);
    expectShown(0);
    await holdThrough();

    // v again: Unified, still on the last file.
    await t.sendKeyEvent(LogicalKeyboardKey.keyV, character: 'v');
    await t.pump();
    expect(st.layout, DiffLayout.unified);
    expectShown(count - 1);

    await t.pumpWidget(const SizedBox());
    for (var i = 0; i < 10; i++) {
      await settle();
    }
    await t.runAsync(() async {
      await s.disconnect();
      s.dispose();
    });
    closed = true;
    await t.pump(const Duration(seconds: 1));
  }, timeout: const Timeout(Duration(seconds: 90)));
}
