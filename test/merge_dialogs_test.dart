// The questions around a merge (lib/ui/merge_dialogs.dart): my edits in merged files, an unsaved
// buffer, base moved meanwhile, a conflict. The backend is stubbed: the flow only asks and reports.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/state/diff_prefs.dart';
import 'package:nvimos_poc/state/merge_conflict.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/ui/merge_dialogs.dart';
import 'package:nvimos_poc/ui/merge_waiting_dialog.dart';
import 'package:nvimos_poc/ui/pr_view.dart' show ConflictCheckFailed;
import 'package:nvimos_poc/ui/theme.dart';

import 'support/tooltip_semantics.dart';

class _Stub {
  MergeCheck check = const MergeCheck();
  final runs = <MergeHow>[];
  final agains = <MergeHow>[];
  var rebases = 0;
  var backendCalls = 0;
  List<MergeResult> results = [const MergeResult(note: 'Merged feature into main')];

  late final controller = ConflictController((_) async {
    backendCalls++;
    return null;
  }, DiffPrefs(Prefs.memory()));

  MergeFlow get flow => MergeFlow(
    base: 'main',
    head: 'feature',
    controller: controller,
    check: () async => check,
    run: (how) async {
      runs.add(how);
      return results.removeAt(0);
    },
    rebase: () async {
      rebases++;
      return null;
    },
    again: (how) async {
      agains.add(how);
      return const MergeResult(note: 'Merged feature into main');
    },
  );
}

Future<void> _pumpMerge(WidgetTester t, _Stub s) async {
  await t.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(onPressed: () => mergeWithChoices(context, s.flow), child: const Text('go')),
        ),
      ),
    ),
  );
  await t.tap(find.text('go'));
  await t.pump();
  await t.pump();
}

void main() {
  testWidgets('nothing in the way: the merge runs at once and says so', (t) async {
    final s = _Stub();
    await _pumpMerge(t, s);
    expect(s.runs, [MergeHow.refuse]);
    expect(find.text('Merged feature into main'), findsOneWidget);
  });

  testWidgets('my edits in merged files: the files and four choices; the pick goes to the merge', (t) async {
    final s = _Stub()..check = const MergeCheck(here: true, files: ['lib/client.dart']);
    await _pumpMerge(t, s);
    expect(find.text('lib/client.dart'), findsOneWidget);
    for (final label in ['Stash, apply, pop', 'Discard my edits', 'Move base only', 'Refuse']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await expectTooltipsInSemantics(t);
    await t.tap(find.text('Discard my edits'));
    await t.pump();
    await t.pump();
    expect(s.runs, [MergeHow.discard]);
  });

  testWidgets('stash, apply, pop is the default: Enter picks it; Refuse merges nothing', (t) async {
    final s = _Stub()..check = const MergeCheck(here: true, files: ['b.txt']);
    await _pumpMerge(t, s);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    await t.pump();
    expect(s.runs, [MergeHow.stash]);

    final r = _Stub()..check = const MergeCheck(here: true, files: ['b.txt']);
    await _pumpMerge(t, r);
    await t.tap(find.text('Refuse'));
    await t.pump();
    expect(r.runs, isEmpty);
  });

  testWidgets('an unsaved buffer stops the merge up front and offers to open it in a new tab', (t) async {
    final s = _Stub()..check = const MergeCheck(here: true, unsaved: [UnsavedBuffer('lib/client.dart', 7)]);
    await _pumpMerge(t, s);
    expect(find.textContaining('lib/client.dart (buffer 7) has unsaved changes, and the merge changes it'), findsOneWidget);
    await t.tap(find.text('Open in a new tab'));
    await t.pump();
    expect(s.runs, isEmpty);
    expect(s.backendCalls, 1, reason: 'openBuffer went to the backend');
  });

  testWidgets('base moved: a rebase beside the checkout is offered, then the merge runs again', (t) async {
    final s = _Stub()..results = [const MergeResult(error: 'nvimos: $baseMovedText: main is at a new commit')];
    await _pumpMerge(t, s);
    expect(find.text('Rebase feature onto main, then merge?'), findsOneWidget);
    expect(find.textContaining('beside your checkout'), findsOneWidget);
    await t.tap(find.text('Rebase and merge'));
    await t.pump();
    await t.pump();
    expect(s.rebases, 1);
    expect(s.agains, [MergeHow.refuse]);
    expect(find.textContaining('Rebased feature onto main'), findsOneWidget);
  });

  testWidgets('a conflict says where the merge waits, with open and throw away', (t) async {
    final c = MergeConflict(base: 'main', head: 'feature', path: 'C:/Temp/nvimos-ops/merge.r.feature', files: ['b.txt']);
    final s = _Stub()..results = [MergeResult(note: conflictNote(c), conflict: c)];
    await _pumpMerge(t, s);
    expect(find.textContaining('stopped on a conflict in b.txt'), findsOneWidget);
    expect(find.textContaining('waits in C:/Temp/nvimos-ops/merge.r.feature'), findsOneWidget);
    expect(find.text('open'), findsOneWidget);
    expect(find.text('throw away'), findsOneWidget);
    await expectTooltipsInSemantics(t);
  });

  testWidgets('a waiting merge is asked about first; Enter cancels and nothing happens', (t) async {
    const w = MergeWaiting(path: 'C:/Temp/m', files: ['a.txt', 'b.txt'], unresolved: ['b.txt'], canGoOn: true);
    final s = _Stub()..results = [const MergeResult(waiting: w)];
    await _pumpMerge(t, s);
    expect(find.text('A merge of feature is already waiting'), findsOneWidget);
    expect(find.textContaining('Resolved: a.txt\nUnresolved: b.txt'), findsOneWidget);
    expect(find.text('Go on with it'), findsOneWidget);
    expect(find.text('Start over'), findsOneWidget);
    await expectTooltipsInSemantics(t);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump(const Duration(milliseconds: 400));
    expect(s.backendCalls, 0);

    // an older relay: nothing to go on with, and the words say what may be lost
    expect(waitingText('main', 'feature', const MergeWaiting.unknown()), contains('too old to say'));
  });

  testWidgets('a failed conflict check shows its short text, with details', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(body: ConflictCheckFailed(error: 'nvimos: git merge-tree: fatal: refusing to merge unrelated histories')),
      ),
    );
    expect(find.textContaining('Conflict check failed:'), findsOneWidget);
    expect(find.text('details'), findsOneWidget);
    await expectTooltipsInSemantics(t);
  });

  test('the notes say what happened to the folder and my edits', () {
    expect(mergedNote('f', 'main', const MergeOutcome('x')), 'Merged f into main');
    expect(mergedNote('f', 'main', const MergeOutcome('x', behind: true)), contains('left behind'));
    expect(mergedNote('f', 'main', const MergeOutcome('x', stash: 'kept')), contains('"ops: merge f" is kept'));
    expect(mergedNote('f', 'main', const MergeOutcome('x', stash: 'dropped')), contains('back on top'));
  });
}
