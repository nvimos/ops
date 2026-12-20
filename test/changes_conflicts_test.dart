@Tags(['integration'])
library;

// The CONFLICTS group of Changes (TASK-150): the files git marks unmerged in this checkout, after a
// merge run in a terminal stopped on a conflict. Both backends: local and Neovim (the relay's status).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/changes.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/changes_view.dart' show ConflictsGroup;
import 'package:nvimos_poc/ui/theme.dart';

import 'local_changes_test.dart' show openLocal;
import 'session_test.dart' show until;
import 'support/nvim.dart';
import 'support/tooltip_semantics.dart';

/// A repository whose `git merge feature` stopped on a conflict in b.txt; a.txt has an ordinary
/// edit besides.
Future<Directory> _midMerge() async {
  final repo = await makeRepo();
  await git(repo, ['checkout', '-q', '-b', 'feature']);
  await File('${repo.path}/b.txt').writeAsString('feature\n');
  await git(repo, ['commit', '-q', '-am', 'feature']);
  await git(repo, ['checkout', '-q', 'main']);
  await File('${repo.path}/b.txt').writeAsString('main\n');
  await git(repo, ['commit', '-q', '-am', 'main']);
  final r = await Process.run('git', ['-c', 'core.fsmonitor=false', 'merge', 'feature'], workingDirectory: repo.path);
  expect(r.exitCode, isNot(0), reason: 'the merge stops on the conflict');
  await File('${repo.path}/a.txt').writeAsString('my edit\n');
  return repo;
}

/// What both backends must show and do.
Future<void> _checks(ChangesState st, Directory repo) async {
  await until(() => st.conflicted.isNotEmpty && st.unstaged.isNotEmpty);
  expect([for (final f in st.conflicted) f.path], ['b.txt']);
  expect([for (final f in st.unstaged) f.path], ['a.txt'], reason: 'the conflict is out of CHANGES');
  expect(st.staged.where((f) => f.path == 'b.txt'), isEmpty);

  // the motion order: branch switcher, CONFLICTS, CHANGES (no STAGED here), commit message
  expect(st.panes, [ChangesPane.branch, ChangesPane.conflicts, ChangesPane.unstaged, ChangesPane.diff]);
  st.goTo(ChangesPane.conflicts);
  expect((st.pane, st.selected), (ChangesPane.conflicts, 'b.txt'));
  expect(st.moveCursor(1), isFalse);
  expect((st.pane, st.selected), (ChangesPane.unstaged, 'a.txt'), reason: 'Down past the last conflict');
  expect(st.moveCursor(-1), isFalse);
  expect((st.pane, st.selected), (ChangesPane.conflicts, 'b.txt'), reason: 'Up past the first change');
  st.moveCursor(-1);
  expect(st.pane, ChangesPane.branch);

  // stage, unstage and discard skip it
  st.pick('b.txt', staged: false);
  expect(st.pane, ChangesPane.conflicts);
  expect(await st.stageCurrent(), isNull);
  expect(await st.moveFile('b.txt', staged: false), isNull);
  expect(await st.discardFile('b.txt'), isNull);
  expect(await File('${repo.path}/b.txt').readAsString(), contains('<<<<<<<'), reason: 'the file is untouched');
  expect((await git(repo, ['diff', '--name-only', '--diff-filter=U'])).trim(), 'b.txt', reason: 'still unmerged');

  // resolved and added in a terminal: the group goes, the file is staged
  await File('${repo.path}/b.txt').writeAsString('both\n');
  await git(repo, ['add', 'b.txt']);
  await st.refresh();
  await until(() => st.conflicted.isEmpty);
  expect(st.panes, isNot(contains(ChangesPane.conflicts)));
  expect([for (final f in st.staged) f.path], ['b.txt']);
}

void main() {
  testWidgets('the group: a row per file, the active title lit, a tooltip, a click selects', (t) async {
    String? picked;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ConflictsGroup(files: const ['b.txt', 'lib/c.dart'], active: true, selected: 'b.txt', onSelect: (p) => picked = p),
        ),
      ),
    );
    expect(find.text('CONFLICTS  2'), findsOneWidget);
    await t.tap(find.text('lib/c.dart'));
    expect(picked, 'lib/c.dart');
    await expectTooltipsInSemantics(t);
  });

  test('local: unmerged files are their own group, skipped by the actions', () async {
    final repo = await _midMerge();
    final s = await openLocal(repo);
    final st = ChangesState(s);
    addTearDown(st.dispose);
    await _checks(st, repo);
  });

  test('Neovim: unmerged files are their own group, skipped by the actions', () async {
    final repo = await _midMerge();
    final nvim = await TestNvim.start(cwd: repo);
    await nvim.connect().then((r) => r.close());
    final s = Session(port: nvim.port);
    addTearDown(s.dispose);
    await s.connect();
    final st = ChangesState(s);
    addTearDown(st.dispose);
    await _checks(st, repo);
  });
}
