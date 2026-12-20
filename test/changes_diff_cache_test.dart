@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/state/changes.dart';
import 'package:nvimos_poc/state/diff_cache.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/timing/ui_timing.dart';

import 'session_test.dart' show until;
import 'support/nvim.dart';
import 'support/temp_dirs.dart';

/// A diff as plain data, to compare two of them field by field.
Object? shape(DiffFile? f) => f == null
    ? null
    : [
        f.path,
        f.oldPath,
        f.status,
        f.binary,
        f.additions,
        f.deletions,
        for (final h in f.hunks) ...[
          h.header,
          h.oldStart,
          h.oldCount,
          h.newStart,
          h.newCount,
          h.section,
          for (final l in h.lines) [l.kind, l.text, l.oldLine, l.newLine, l.noEol],
        ],
      ];

int samples(String name) => UiTiming.instance.samples[name]?.length ?? 0;

void main() {
  test('an untracked file\'s diff, read without git, is what git gives', () async {
    final repo = await makeRepo();
    final files = <String, List<int>>{
      'plain.txt': 'one\ntwo\n'.codeUnits,
      'no_eol.txt': 'one\ntwo'.codeUnits,
      'crlf.txt': 'one\r\ntwo\r\n'.codeUnits,
      'one.txt': 'x\n'.codeUnits,
      'blank_lines.txt': '\n\n'.codeUnits,
      'empty.txt': const [],
      'bin.dat': const [1, 2, 0, 3, 10],
      'dir/nested.txt': 'deep\n'.codeUnits,
    };
    for (final MapEntry(:key, :value) in files.entries) {
      final f = File('${repo.path}/$key');
      await f.parent.create(recursive: true);
      await f.writeAsBytes(value);
    }
    await File('${repo.path}/utf.txt').writeAsString('æøå\nnoe\n');
    final b = await LocalBackend.open(repo.path);
    addTearDown(b.close);
    for (final path in [...files.keys, 'utf.txt']) {
      final byGit = await b.diffFile(path, staged: false);
      final read = await b.diffFile(path, staged: false, untracked: true);
      expect(shape(read), shape(byGit), reason: path);
    }
  });

  test('diffAll gives each changed tracked file as diffFile does, on both sides; a rename apart', () async {
    final repo = await makeRepo();
    await File('${repo.path}/a.txt').writeAsString('one\nTWO\nthree\nfour\nfive\n');
    await git(repo, ['add', 'a.txt']);
    await File('${repo.path}/a.txt').writeAsString('one\nTWO\nthree\nfour\nFIVE\n');
    await File('${repo.path}/b.txt').writeAsString('bee\nsting\n');
    await git(repo, ['mv', 'b.txt', 'c.txt']);
    await File('${repo.path}/c.txt').writeAsString('bee\nstinger\n');
    await File('${repo.path}/u.txt').writeAsString('new\n');
    final b = await LocalBackend.open(repo.path);
    addTearDown(b.close);
    for (final staged in [false, true]) {
      final all = {for (final f in (await b.diffAll(staged: staged))!) f.path: f};
      expect(all.keys.toSet(), {'a.txt', 'c.txt'}, reason: 'staged $staged'); // u.txt is untracked
      for (final path in all.keys) {
        // The whole tree pairs b.txt with c.txt; one file alone is an added c.txt. The cache
        // leaves renames out (DiffCache.fill), so only this one differs.
        if (staged && path == 'c.txt') {
          expect((all[path]!.status, all[path]!.oldPath), ('renamed', 'b.txt'));
          continue;
        }
        expect(shape(all[path]), shape(await b.diffFile(path, staged: staged)), reason: '$path staged $staged');
      }
    }
  });

  test('a batch keeps no rename, no unmerged file, and nothing when over its size', () {
    DiffFile file(String path, {String status = 'modified', int lines = 1}) => DiffFile({
      'path': path,
      'status': status,
      'hunks': [
        {
          'lines': [for (var i = 0; i < lines; i++) {'kind': 'add', 'text': '$i'}],
        },
      ],
    });
    final c = DiffCache();
    c.fill(true, [file('a'), file('r', status: 'renamed'), file('m')], since: c.gen, skip: {'m'});
    expect([c.get('a', true) != null, c.get('r', true), c.get('m', true), c.filled(true)], [true, null, null, true]);
    c.fill(false, [file('big', lines: DiffCache.batchLines + 1)], since: c.gen);
    expect([c.get('big', false), c.filled(false)], [null, true]);
    final old = c.gen;
    c.drop(['a']);
    expect([c.get('a', true), c.filled(true)], [null, false]);
    c.put('late', false, file('late'), since: old);
    expect(c.get('late', false), isNull, reason: 'read before the drop: it may be stale');
  });

  group('the Changes diff cache', () {
    late Session session;
    late ChangesState st;
    late Directory repo;

    setUp(() async {
      Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_appdata_')).path;
      addTearDown(() => Prefs.baseOverride = null);
      repo = await makeRepo();
      await File('${repo.path}/a.txt').writeAsString('one\ntwo\nthree\nfour\nFIVE\n');
      await File('${repo.path}/b.txt').writeAsString('bee\nsting\n');
      await git(repo, ['add', 'b.txt']);
      for (var i = 1; i <= 6; i++) {
        await File('${repo.path}/u$i.txt').writeAsString('untracked $i\n');
      }
      session = Session();
      addTearDown(session.dispose);
      addTearDown(session.disconnect);
      await session.openFolder(repo.path);
      expect(session.conn, Conn.connected, reason: session.error);
      // Hints come from the test only, so what drops the cache is known.
      await (session.backend! as LocalBackend).watcher?.close();
      st = ChangesState(session);
      addTearDown(st.dispose);
      await until(() => st.unstaged.length == 7 && st.diff != null);
    });

    /// Each side's batch has been read.
    Future<void> filled() async {
      final before = samples('changes.diffAll');
      await st.refresh();
      await until(() => samples('changes.diffAll') >= before + 2);
    }

    test('a tracked file of either side shows at once from the batch', () async {
      await filled();
      st.select('u3.txt', staged: false);
      await until(() => st.diff != null);
      final hits = samples('changes.diff.hit');
      st.select('a.txt', staged: false);
      expect(st.diff?.hunks.single.lines.last.text, 'FIVE', reason: 'drawn in the same step, no load');
      st.select('b.txt', staged: true);
      expect(st.diff?.hunks.single.lines.last.text, 'sting');
      expect(samples('changes.diff.hit'), hits + 2);
    });

    test('a miss keeps the previous diff, dimmed, until its own comes; the neighbours load ahead', () async {
      st.select('u1.txt', staged: false);
      await until(() => st.diff != null);
      final u1 = st.diff;
      st.select('u6.txt', staged: false); // far from u1: not loaded ahead
      expect(st.diff, isNull);
      expect(st.shownDiff, same(u1));
      expect(st.diffPending, isTrue);
      await until(() => st.diff != null);
      expect(st.diffPending, isFalse);
      expect(st.diff!.hunks.single.lines.single.text, 'untracked 6');
      // u6's neighbours, u5 and u4, were read while it showed
      await until(() => st.debugCached('u5.txt', staged: false));
      st.select('u5.txt', staged: false);
      expect(st.diff?.hunks.single.lines.single.text, 'untracked 5');
    });

    test('an edit drops that file\'s diff; the index moving drops them all', () async {
      await filled();
      await File('${repo.path}/a.txt').writeAsString('one\ntwo\nthree\nfour\nSIX\n');
      session.gitHint = {'paths': ['a.txt'], 'refs': false, 'index': false};
      session.gitChanged.value++;
      st.select('u2.txt', staged: false);
      await until(() => st.diff != null);
      st.select('a.txt', staged: false);
      // drawn at once only when a reload after the hint has read it again
      expect(st.diff?.hunks.single.lines.last.text, anyOf(isNull, 'SIX'), reason: 'never the diff before the edit');
      await until(() => st.diff?.hunks.single.lines.last.text == 'SIX');

      await filled();
      st.select('u2.txt', staged: false);
      await until(() => st.diff != null);
      await git(repo, ['add', 'a.txt']);
      session.gitHint = {'paths': <String>[], 'refs': false, 'index': true};
      session.gitChanged.value++;
      st.select('b.txt', staged: true);
      expect(st.diff, isNull, reason: 'the index moved: every staged diff may have changed');
    });
  });
}
