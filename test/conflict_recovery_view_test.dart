// The conflict view during `ops-merge-view-recovery`: an abort that fails stays in the view with
// retry and leave it, and an outside resolution refreshes the view and hides add.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/local/git_repo.dart';
import 'package:nvimos_poc/state/diff_prefs.dart';
import 'package:nvimos_poc/state/merge_conflict.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/ui/conflict_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/tooltip_semantics.dart';

class _MergeBackend implements RepoBackend {
  List<String> unresolved = ['a.txt'];
  String result = '<<<<<<< ours\nours\n=======\ntheirs\n>>>>>>> theirs\n';
  int abortCalls = 0;

  @override
  Future<List<String>> mergePreflight(String base, String head) async => ['a.txt'];

  @override
  Future<List<String>> mergeUnmerged(String path) async => unresolved;

  @override
  Future<List<String>?> mergeWork(String path) async => unresolved;

  @override
  Future<List<ConflictHunk>> mergeHunks(String path, String file) async =>
      result.contains('<<<<<<<') ? [ConflictHunk({'ours': ['ours'], 'theirs': ['theirs']})] : const [];

  @override
  Future<MergeSides> mergeSides(String path, String file) async =>
      MergeSides(base: 'base\n', ours: 'ours\n', theirs: 'theirs\n', result: result);

  @override
  Future<void> mergeWrite(String path, String file, String text) async => result = text;

  @override
  Future<void> mergeAbort(String path) async {
    abortCalls++;
    throw GitException(
      'nvimos: cannot remove merge worktree C:/Temp/merge-view-recovery: Permission denied; '
      'close any program using it and retry',
    );
  }

  @override
  Stream<NvimEvent> get events => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

RunAction _runOn(_MergeBackend b) => (action) async {
  try {
    await action(b);
    return null;
  } catch (e) {
    return '$e';
  }
};

ConflictController _controller(_MergeBackend b) {
  final prefs = DiffPrefs(Prefs.memory());
  addTearDown(prefs.dispose);
  final c = ConflictController(_runOn(b), prefs);
  addTearDown(c.dispose);
  return c;
}

Future<void> _pump(WidgetTester t, ConflictController c) async {
  await t.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: ConflictPane(controller: c)),
    ),
  );
  await t.pump();
  await t.pump();
}

void main() {
  testWidgets('a failed abort stays in the view with retry and leave it, and the view stays usable', (t) async {
    final b = _MergeBackend();
    final c = _controller(b);
    c.current = MergeConflict(base: 'main', head: 'feature', path: 'C:/Temp/merge-view-recovery', files: ['a.txt']);
    await c.openFile('a.txt');
    await _pump(t, c);
    expect(find.text('abort'), findsOneWidget);

    await t.tap(find.text('abort'));
    await t.pump();
    await t.pump();
    expect(find.textContaining('cannot remove merge worktree'), findsOneWidget);
    expect(find.text('retry'), findsOneWidget);
    expect(find.text('leave it'), findsOneWidget);
    expect(find.text('abort'), findsOneWidget, reason: 'the merge can still be aborted later');
    await expectTooltipsInSemantics(t);

    await t.tap(find.text('leave it'));
    await t.pump();
    expect(find.text('leave it'), findsNothing);
    expect(find.text('abort'), findsOneWidget);
    expect(find.text('a.txt'), findsWidgets);

    await t.tap(find.text('abort'));
    await t.pump();
    await t.pump();
    expect(b.abortCalls, 2);
    expect(find.text('leave it'), findsOneWidget);
    await t.tap(find.text('retry'));
    await t.pump();
    await t.pump();
    expect(b.abortCalls, 3);
    expect(find.text('leave it'), findsOneWidget);
  });

  testWidgets('an outside resolution refreshes the view and hides add', (t) async {
    final b = _MergeBackend();
    final c = _controller(b);
    c.current = MergeConflict(base: 'main', head: 'feature', path: 'C:/Temp/merge-view-recovery', files: ['a.txt']);
    await c.openFile('a.txt');
    await _pump(t, c);
    expect(find.text('add'), findsOneWidget);

    b.unresolved = [];
    b.result = 'resolved outside\n';
    await c.refreshExternal();
    expect(c.current!.revision, 1);
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('add'), findsNothing);
    expect(find.textContaining('resolved outside this view'), findsOneWidget);
  });
}
