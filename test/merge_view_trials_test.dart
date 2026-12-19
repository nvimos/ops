// The merge view's state over conflicts made on purpose (tool/merge_fixtures.dart, OpenSpec change
// ops-merge-view-trials, TASK-310): git merges each fixture, the view loads git's three sides, and
// the hand-written right result must be reachable with the view's buttons alone (take ours, take
// theirs, take both, either order) on the open conflicts, after tier 1 took the safe changes.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/state/merge_chunks.dart' show hasMarkers, splitLines;
import 'package:nvimos_poc/state/merge_view.dart';

import '../tool/merge_fixtures.dart' as fx;
import 'support/temp_dirs.dart';

Future<String> stage(String dir, int n, String file) async {
  final r = await Process.run('git', ['-c', 'core.fsmonitor=false', 'show', ':$n:$file'], workingDirectory: dir);
  return r.exitCode == 0 ? r.stdout as String : '';
}

/// Every way the buttons can resolve [open] conflicts, as choices per conflict.
Iterable<List<int>> choices(int open) sync* {
  if (open == 0) {
    yield const [];
    return;
  }
  for (final rest in choices(open - 1)) {
    for (var c = 0; c < 5; c++) {
      yield [c, ...rest];
    }
  }
}

Future<MergeViewState> load(MergeSides s) async {
  final state = MergeViewState((action) async {
    await action(_Sides(s));
    return null;
  }, path: 'p', file: 'f', saveDelay: const Duration(days: 1));
  await state.load();
  return state;
}

void main() {
  late String root;
  setUpAll(() async {
    root = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_merge_trials_')).path.replaceAll('\\', '/');
    for (final f in fx.fixtures) {
      await fx.build(f, root);
      await Process.run('git', ['-c', 'core.fsmonitor=false', 'merge', '-q', 'feature'], workingDirectory: '$root/${f.name}');
    }
  });

  for (final f in fx.fixtures) {
    for (final file in f.expected.keys) {
      test('${f.name} $file: the right result is reachable with the buttons', () async {
        final dir = '$root/${f.name}';
        final sides = MergeSides(
          base: await stage(dir, 1, file),
          ours: await stage(dir, 2, file),
          theirs: await stage(dir, 3, file),
          result: await File('$dir/$file').readAsString(),
        );
        final unmerged = (await Process.run('git', ['diff', '--name-only', '--diff-filter=U'], workingDirectory: dir)).stdout as String;
        if (!unmerged.split('\n').contains(file)) {
          // git merged this file itself; the view never sees it.
          expect(await File('$dir/$file').readAsString(), f.expected[file], reason: 'git merged ${f.name}/$file');
          return;
        }
        final first = await load(sides);
        final open = [for (var i = 0; i < first.results.length; i++) if (first.results[i].open) i];
        // task 2.1: the result column shows an open conflict without git's markers (the base's
        // lines); the file still gets them while nothing was picked
        for (final i in open) {
          expect(hasMarkers(first.shownLines(i)), isFalse, reason: '${f.name}: markers on screen');
          expect(first.shownLines(i), first.results[i].chunk.base);
        }
        if (open.isNotEmpty) expect(hasMarkers(splitLines(first.text)), isTrue, reason: '${f.name}: the file lost its markers');
        first.dispose();
        final got = <String>{};
        for (final pick in choices(open.length)) {
          final s = await load(sides);
          for (var k = 0; k < open.length; k++) {
            switch (pick[k]) {
              case 0: s.takeOurs(open[k]);
              case 1: s.takeTheirs(open[k]);
              case 2: s.takeBoth(open[k]);
              case 3: s.takeBoth(open[k], theirsFirst: true);
              default: s.takeCombined(open[k]);
            }
          }
          got.add(s.text);
          s.dispose();
          if (s.text == f.expected[file]) {
            expect(f.needs, isEmpty, reason: '${f.name} is marked "${f.needs}" but the buttons reach it');
            return;
          }
        }
        if (f.needs.isNotEmpty) return;
        fail('${f.what}: no way to reach the right result; open conflicts ${open.length}; '
            'expected ${_show(f.expected[file]!)}, reachable: ${got.map(_show).join(' | ')}');
      });
    }
  }
}

String _show(String s) => s.replaceAll('\r', r'\r').replaceAll('\n', r'\n');

class _Sides implements RepoBackend {
  _Sides(this.sides);

  final MergeSides sides;

  @override
  Future<MergeSides> mergeSides(String path, String file) async => sides;

  @override
  Future<void> mergeWrite(String path, String file, String text) async {}

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
