@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/state/add_ignore.dart';
import 'package:nvimos_poc/state/changes.dart';
import 'package:nvimos_poc/state/session.dart';

import 'session_test.dart' show until;
import 'support/local_temp_repo.dart';

void main() {
  test('repro: a hunk discard confirmed after the selection moved leaves the other file alone', () async {
    final temp = await TempRepo.make();
    await temp.write('a.txt', 'one\n');
    await temp.git(['add', 'a.txt']);
    await temp.git(['commit', '-q', '-m', 'a']);
    await temp.write('a.txt', 'two\n');
    await temp.write('z.txt', 'precious\n');
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);
    final session = Session()..backend = backend;
    final st = ChangesState(session);
    addTearDown(st.dispose);
    st.select('a.txt', staged: false);
    await until(() => st.diff != null);
    final h = st.diff!.hunks.single;

    final target = st.discardTarget(hunk: h)!;
    // the dialog is open; somebody commits a.txt
    await temp.git(['commit', '-q', '-am', 'agent']);
    await session.store.refresh();
    await until(() => st.selected == 'z.txt');
    expect(await st.discard(target), contains('Not discarded'));

    expect(File('${temp.path}/z.txt').existsSync(), isTrue);
  });

  test('repro: a delete confirmed after the row vanished does not delete its neighbour', () async {
    final temp = await TempRepo.make();
    await temp.write('a.txt', 'a\n');
    await temp.write('b.txt', 'b\n');
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);
    final session = Session()..backend = backend;
    final removed = <String>[];
    final state = AddIgnoreState(session, remove: (paths) async => removed.addAll(paths));
    addTearDown(state.dispose);
    await until(() => state.visible.length == 2);
    state.click(0);
    expect(state.actionRows.single.path, 'a.txt');

    final asked = state.deleteTarget();
    await asked.stamps;
    // the dialog is open; a.txt goes away
    await File('${temp.path}/a.txt').delete();
    await session.store.refresh();
    await until(() => state.visible.length == 1);
    expect((await state.deleteSelected(asked)).error, contains('Nothing deleted'));

    expect(removed, isEmpty);
  });

  test('a file written to while the question is open is neither discarded nor deleted', () async {
    final temp = await TempRepo.make();
    await temp.write('a.txt', 'one\n');
    await temp.git(['add', 'a.txt']);
    await temp.git(['commit', '-q', '-m', 'a']);
    await temp.write('a.txt', 'two\n');
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);
    final session = Session()..backend = backend;
    final st = ChangesState(session);
    addTearDown(st.dispose);
    final removed = <String>[];
    final state = AddIgnoreState(session, remove: (paths) async => removed.addAll(paths));
    addTearDown(state.dispose);
    await until(() => state.visible.length == 1 && st.unstaged.length == 1);
    state.click(0);

    final discard = st.discardTarget(path: 'a.txt')!;
    final delete = state.deleteTarget();
    await delete.stamps;
    await Future<void>.delayed(const Duration(milliseconds: 500)); // the diff before is read
    await temp.write('a.txt', 'two\nthree\n');

    expect(await st.discard(discard), contains('Not discarded'));
    expect((await state.deleteSelected(delete)).error, contains('Nothing deleted'));
    expect(File('${temp.path}/a.txt').readAsStringSync(), 'two\nthree\n');
    expect(removed, isEmpty);

    expect(await st.discard(st.discardTarget(path: 'a.txt')!), isNull);
    expect(File('${temp.path}/a.txt').readAsStringSync(), 'one\n');
  });

  test('a binary file rewritten while the question is open is not discarded', () async {
    final temp = await TempRepo.make();
    final file = File('${temp.path}/a.bin')..writeAsBytesSync([0, 1, 2]);
    await temp.git(['add', 'a.bin']);
    await temp.git(['commit', '-q', '-m', 'a']);
    file.writeAsBytesSync([0, 1, 2, 3]);
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);
    final session = Session()..backend = backend;
    final st = ChangesState(session);
    addTearDown(st.dispose);
    await until(() => st.unstaged.length == 1);

    final target = st.discardTarget(path: 'a.bin')!;
    await Future<void>.delayed(const Duration(milliseconds: 500)); // the diff before is read
    file.writeAsBytesSync([0, 9, 9, 9, 9]);

    expect(await st.discard(target), contains('Not discarded'));
    expect(file.readAsBytesSync(), [0, 9, 9, 9, 9]);
  });
}
