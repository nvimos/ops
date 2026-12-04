import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/view_backend.dart';

/// Counts the queries a git hint sets off: the Pull request log and the Changes diff.
class CountingBackend extends ViewBackend {
  int logs = 0, diffs = 0, statuses = 0, branchCalls = 0;

  @override
  Future<List<Commit>> log(String base, String head) {
    logs++;
    return super.log(base, head);
  }

  @override
  Future<DiffFile?> diffFile(String path, {required bool staged, bool? untracked}) {
    diffs++;
    return super.diffFile(path, staged: staged, untracked: untracked);
  }

  @override
  Future<Status> status() {
    statuses++;
    return super.status();
  }

  @override
  Future<Branches> branches() {
    branchCalls++;
    return super.branches();
  }
}

Future<void> alt(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await t.sendKeyEvent(key);
  await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await t.pump(const Duration(milliseconds: 600));
}

/// A git hint as the backend sends it: refs moved (history and git state both bump).
void hint(Session s) {
  s.gitHint = {'refs': true};
  s.gitChanged.value++;
  s.historyChanged.value++;
}

void main() {
  testWidgets('a hidden mode makes no query on a git hint; showing it refreshes once', (t) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final b = CountingBackend();
    final s = Session(port: 1, prefs: Prefs.memory())
      ..conn = Conn.connected
      ..backend = b
      ..repo = RepoInfo({'cwd': '/repo', 'root': '/repo'});
    addTearDown(s.dispose);
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await t.pump(const Duration(milliseconds: 600));
    expect(s.shownMode.value, 'pullRequest');

    // In Pull request: a hint refreshes it, Changes (hidden) reads no diff.
    final diffs0 = b.diffs;
    final logs0 = b.logs;
    hint(s);
    await t.pump(const Duration(milliseconds: 600));
    expect(b.logs, greaterThan(logs0), reason: 'the shown mode refreshes on a hint');
    expect(b.diffs, diffs0, reason: 'Changes is hidden: the store reloads, its diff does not');

    // In Changes: a hint reloads the store, not the Pull request log.
    await alt(t, LogicalKeyboardKey.digit2);
    final logs1 = b.logs;
    final statuses1 = b.statuses;
    hint(s);
    await t.pump(const Duration(milliseconds: 600));
    expect(b.statuses, greaterThan(statuses1), reason: 'the shared status store stays live');
    expect(b.logs, logs1, reason: 'Pull request is hidden');

    // Back in Pull request: exactly one refresh of what was missed; and none without a hint.
    await alt(t, LogicalKeyboardKey.digit1);
    expect(b.logs, logs1 + 1);
    await alt(t, LogicalKeyboardKey.digit2);
    await alt(t, LogicalKeyboardKey.digit1);
    expect(b.logs, logs1 + 1, reason: 'not stale: no call at all');

    // In Pull request: a hint while Changes is hidden, then show Changes: one diff read.
    final diffs2 = b.diffs;
    hint(s);
    await t.pump(const Duration(milliseconds: 600));
    expect(b.diffs, diffs2);
    await alt(t, LogicalKeyboardKey.digit2);
    expect(b.diffs, diffs2 + 1);
    await alt(t, LogicalKeyboardKey.digit1);
    await alt(t, LogicalKeyboardKey.digit2);
    expect(b.diffs, diffs2 + 1, reason: 'not stale: no call at all');
  });
}
