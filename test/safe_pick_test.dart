@Tags(['integration'])
library;

// A conflict pick keeps the file's bytes and drops the diff3 base; a hunk discard takes only the
// lines that were on screen.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/state/changes.dart';
import 'package:nvimos_poc/state/session.dart';

import 'session_test.dart' show until;
import 'support/local_temp_repo.dart';

const _bom = [0xEF, 0xBB, 0xBF];

String _conflict({bool base = false}) =>
    '<<<<<<< HEAD\r\nours\r\n${base ? '||||||| 1a2b3c4\r\nbase\r\n' : ''}=======\r\ntheirs\r\n>>>>>>> feature\r\ntail';

Future<(TempRepo, LocalBackend)> _open() async {
  final temp = await TempRepo.make();
  final backend = await LocalBackend.open(temp.path);
  addTearDown(backend.close);
  return (temp, backend);
}

void main() {
  test('a conflict pick keeps CRLF, the BOM and a missing final newline', () async {
    final (temp, backend) = await _open();
    final file = File('${temp.path}/c.txt');
    await file.writeAsBytes([..._bom, ...utf8.encode(_conflict())]);
    await backend.mergePick(temp.path, 'c.txt', 0, 'theirs');
    expect(await file.readAsBytes(), [..._bom, ...utf8.encode('theirs\r\ntail')]);
  });

  test('a pick drops the diff3 base section, and a left-over base marker stops the add', () async {
    final (temp, backend) = await _open();
    final file = await temp.write('c.txt', _conflict(base: true));
    final hunk = (await backend.mergeHunks(temp.path, 'c.txt')).single;
    expect(hunk.ours, ['ours']);
    expect(hunk.theirs, ['theirs']);
    await backend.mergePick(temp.path, 'c.txt', 0, 'ours');
    expect(await file.readAsString(), 'ours\r\ntail');
    await temp.write('c.txt', 'x\n||||||| 1a2b3c4\ny\n');
    await expectLater(backend.mergeAdd(temp.path, 'c.txt'), throwsA(predicate((e) => '$e'.contains('conflict marker'))));
  });

  test('a pick keeps a missing final newline on the line after the hunk', () async {
    final (temp, backend) = await _open();
    final file = await temp.write('c.txt', '<<<<<<< HEAD\nours\n=======\ntheirs\n>>>>>>> feature\ntail');
    await backend.mergePick(temp.path, 'c.txt', 0, 'theirs');
    expect(await file.readAsBytes(), utf8.encode('theirs\ntail'));
  });

  test('a pick leaves an unterminated conflict with a base section as it was', () async {
    final (temp, backend) = await _open();
    final text = 'before\n<<<<<<< HEAD\nours\n||||||| 1a2b3c4\nbase\n=======\ntheirs\nafter\n';
    final file = await temp.write('c.txt', text);
    final before = await file.readAsBytes();

    await backend.mergePick(temp.path, 'c.txt', 0, 'theirs');

    expect(await file.readAsBytes(), before, reason: 'a hunk whose end marker is missing is kept whole');
    expect(await file.readAsString(), text);
  });

  test('a hunk that gained lines since it was shown is not discarded', () async {
    final (temp, backend) = await _open();
    await temp.write('a.txt', 'one\ntwo\n');
    await temp.git(['add', 'a.txt']);
    await temp.git(['commit', '-q', '-m', 'a']);
    await temp.write('a.txt', 'one\nTWO\n');
    final session = Session()..backend = backend;
    final st = ChangesState(session);
    addTearDown(st.dispose);
    st.select('a.txt', staged: false);
    await until(() => st.diff != null);
    final shown = st.diff!.hunks.single;
    // somebody writes into the same hunk before the question is asked
    final file = await temp.write('a.txt', 'one\nTWO and more\n');

    // the patch is made of the shown lines, so git refuses it
    expect(await st.discard(st.discardTarget(hunk: shown)!), contains('git apply failed'));
    expect(await file.readAsString(), 'one\nTWO and more\n');
  });
}
