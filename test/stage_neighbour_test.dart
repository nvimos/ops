@Tags(['integration'])
library;

// TASK-246: staging (or adding, ignoring) the selected file keeps the selection in its list, on the
// next file, else the one above; only a list left empty lets it follow the file.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/state/add_ignore.dart';
import 'package:nvimos_poc/state/changes.dart';
import 'package:nvimos_poc/state/session.dart';

import 'local_changes_test.dart' show openLocal;
import 'session_test.dart' show until;
import 'support/local_temp_repo.dart';
import 'support/nvim.dart';

void main() {
  test('Changes: the selection stays in its list on the next file, the one above at the end', () async {
    final repo = await makeRepo();
    await File('${repo.path}/a.txt').writeAsString('changed\n');
    await File('${repo.path}/b.txt').writeAsString('changed\n');
    await File('${repo.path}/c.txt').writeAsString('new\n');
    final s = await openLocal(repo);
    final st = ChangesState(s);
    addTearDown(st.dispose);
    await until(() => st.unstaged.length == 3);
    String at() => '${st.selectedStaged ? 'staged' : 'changes'}:${st.selected}';

    st.pick('a.txt', staged: false);
    final staging = st.moveFile('a.txt', staged: false);
    expect(at(), 'changes:b.txt', reason: 'at once, before git answers');
    expect(await staging, isNull);
    await until(() => st.staged.length == 1);
    expect(at(), 'changes:b.txt', reason: 'the refresh keeps it');
    await until(() => st.diff?.path == 'b.txt');

    st.pick('c.txt', staged: false);
    expect(await st.moveFile('c.txt', staged: false), isNull);
    expect(at(), 'changes:b.txt', reason: 'the last file: the one above');

    st.pick('a.txt', staged: true);
    expect(await st.moveFile('b.txt', staged: false), isNull);
    expect(at(), 'staged:a.txt', reason: 'another file moved: the selection stays');

    st.pick('b.txt', staged: true);
    expect(await st.moveFile('b.txt', staged: true), isNull);
    expect(at(), 'staged:c.txt', reason: 'unstaging: the next staged file');

    st.pick('b.txt', staged: false);
    expect(await st.moveFile('b.txt', staged: false), isNull);
    expect(at(), 'staged:b.txt', reason: 'CHANGES left empty: the selection follows the file');
  });

  test('Add and Ignore: the cursor goes to the next row still there, the one above at the end', () async {
    final temp = await TempRepo.make();
    for (final n in ['a', 'b', 'c']) {
      await temp.write('$n.txt', '$n\n');
    }
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);
    final session = Session()..backend = backend;
    addTearDown(session.dispose);
    final state = AddIgnoreState(session);
    addTearDown(state.dispose);
    await until(() => state.visible.length == 3);
    String at() => '${state.selected?.section.name}:${state.selected?.path}';
    List<String> highlighted() => [for (final r in state.selectedRows) r.path];

    state.click(0);
    final adding = state.trackSelected();
    expect(at(), 'untracked:b.txt', reason: 'at once, before git answers');
    expect(highlighted(), ['b.txt']);
    await adding;
    await until(() => state.visible.first.section == AddIgnoreSection.staged);
    expect(at(), 'untracked:b.txt', reason: 'the refresh keeps it');

    state.click(state.visible.indexWhere((r) => r.path == 'c.txt'));
    final ignoring = state.ignoreSelected(const IgnoreFileRef.gitignore('.gitignore'));
    expect(at(), 'untracked:b.txt', reason: 'the last row: the one above');
    await ignoring;

    // Space: adds an untracked row, untracks a staged one
    state.click(state.visible.indexWhere((r) => r.section == AddIgnoreSection.staged));
    await state.addOrUntrackSelected();
    await until(() => !state.visible.any((r) => r.section == AddIgnoreSection.staged));
    state.click(state.visible.indexWhere((r) => r.path == 'b.txt'));
    await state.addOrUntrackSelected();
    await until(() => state.visible.any((r) => r.path == 'b.txt' && r.section == AddIgnoreSection.staged));
  });
}
