import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/add_ignore.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/preview.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/add_ignore_view.dart';
import 'package:nvimos_poc/ui/preview_pane.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/temp_dirs.dart';

/// [ms] of time in 3 ms slices: real time for the disk, then the same on the fake clock for the
/// timers and the code waiting on the disk (each await on a read resumes only on a pump, so one
/// long slice would let a read ahead take one step per wait).
Future<void> wait(WidgetTester t, int ms) async {
  for (var done = 0; done < ms; done += 3) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 3)));
    await t.pump(const Duration(milliseconds: 3));
  }
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await wait(t, 50);
  }
}

/// Gone from the screen, and the reads still under way finished: an open file would keep the
/// temp folder from being deleted.
Future<void> unmount(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await wait(t, 150);
  await t.pump(const Duration(seconds: 1));
}

/// Add and Ignore's preview while the cursor moves (TASK-251, the user's finding of 2026-12-04:
/// "the delay is too much"): real files on disk, a held key as steps 33 ms apart.
void main() {
  late Session session;
  late AddIgnoreState state;
  late Directory root;
  const files = 40;

  Future<void> mount(WidgetTester t) async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_aiprev_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    root = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_aiprev_repo_'));
    await t.runAsync(() async {
      for (var i = 0; i < files; i++) {
        await File('${root.path}/f${i.toString().padLeft(2, '0')}.txt').writeAsString('file $i\n');
      }
    });
    session = Session();
    session.repo = RepoInfo({'cwd': root.path, 'root': root.path});
    session.prefs.setText(Settings.sideViewKey, 'preview');
    session.store.status = Status({
      'branch': 'main',
      'files': [
        for (var i = 0; i < files; i++)
          {
            'path': 'f${i.toString().padLeft(2, '0')}.txt',
            'index': '?',
            'worktree': '?',
            'unstaged': true,
            'untracked': true,
          },
      ],
    });
    state = AddIgnoreState(session);
    addTearDown(() {
      state.dispose();
      session.dispose();
    });
    await t.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(SessionScope(
      session: session,
      child: MaterialApp(theme: buildTheme(), home: Scaffold(body: AddIgnoreView(state: state))),
    ));
    t.state<AddIgnoreViewState>(find.byType(AddIgnoreView)).focus.requestFocus();
    await settle(t);
  }

  String text(List<PreviewItem> items) => [
    for (final i in items)
      if (i is PreviewLine) i.text else if (i is PreviewDocument) i.text,
  ].join('\n');

  List<String> shown(WidgetTester t) => t.widget<PreviewPane>(find.byType(PreviewPane)).state.paths;
  String at() => state.visible[state.cursor].path;

  /// How the preview follows a held key: the steps whose own file showed before the next step, and
  /// the time after the last step until the file the cursor rests on shows.
  Future<({int fresh, int restMs})> hold(WidgetTester t, int steps) async {
    var fresh = 0;
    for (var i = 0; i < steps; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await wait(t, 33);
      if (shown(t).single == at()) fresh++;
    }
    var rest = 0;
    while (shown(t).single != at() && rest < 1000) {
      await wait(t, 10);
      rest += 10;
    }
    return (fresh: fresh, restMs: rest);
  }

  testWidgets('a held key: the preview keeps up with the cursor', (t) async {
    await mount(t);
    // the first pass reads ahead as it goes; the way back is stored
    final down = await hold(t, 20);
    // ignore: avoid_print
    print('held Down x20: ${down.fresh}/20 steps showed their own file; the resting file after ${down.restMs} ms');
    expect(down.fresh, greaterThanOrEqualTo(15), reason: 'most steps show their file before the next step');
    expect(down.restMs, lessThanOrEqualTo(40));
    await unmount(t);
  });

  testWidgets('a step onto a stored file draws in the step; a miss keeps the old file dimmed', (t) async {
    await mount(t);
    final first = shown(t).single;
    expect(first, at());
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(t); // the next ones are read ahead meanwhile
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(shown(t).single, first, reason: 'stored: drawn in the same step, no wait');

    // far away, past what was read ahead: the last stored file stays, dimmed and not clickable
    for (var i = 0; i < 30; i++) {
      state.move(1);
    }
    await t.pump();
    expect(shown(t).single, isNot(at()));
    final dim = t.widget<Opacity>(find.ancestor(of: find.byType(PreviewPane), matching: find.byType(Opacity)).first);
    expect(dim.opacity, lessThan(1));
    await settle(t);
    expect(shown(t).single, at());
    expect(t.widget<Opacity>(find.ancestor(of: find.byType(PreviewPane), matching: find.byType(Opacity)).first).opacity, 1);
    await unmount(t);
  });

  testWidgets('an edited file is read again, never shown from the store as it was', (t) async {
    await mount(t);
    final path = at();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(t);
    await t.runAsync(() async {
      final f = File('${root.path}/$path');
      await f.writeAsString('edited, and longer than before\n');
      // a different size is enough; also move the time in case the clock is coarse
      await f.setLastModified(DateTime.now().add(const Duration(seconds: 5)));
    });
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    final pane = t.widget<PreviewPane>(find.byType(PreviewPane)).state;
    expect(text(pane.items).contains('file 0') && pane.paths.single == path, isFalse,
        reason: 'the stored text of before the edit is not drawn for it');
    await settle(t);
    expect(text(t.widget<PreviewPane>(find.byType(PreviewPane)).state.items), contains('edited'));
    await unmount(t);
  });
}
