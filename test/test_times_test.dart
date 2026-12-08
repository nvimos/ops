import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/test_times.dart';
import 'support/temp_dirs.dart';

/// OpenSpec change ops-test-timings: what tool/test.ps1 records and `make test-times` answers.
/// Reports are made up here in the shape of Flutter's JSON reporter; no test is started.
void main() {
  late Directory root;
  late String folder;

  setUp(() {
    root = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_times_'));
    folder = '${root.path}/store';
  });

  /// The events of one file: loading takes [load] ms, then the cases one after the other.
  /// A case is (name, ms, result), result: success, error or skip.
  List<Map<String, Object?>> suite(int id, String file, List<(String, int, String)> cases,
      {int load = 100, bool loads = true}) {
    var time = 0, testId = id * 100;
    final events = <Map<String, Object?>>[
      {'type': 'suite', 'time': time, 'suite': {'id': id, 'path': '${root.path}/$file'}},
    ];
    void run(String name, int ms, String result, {bool hidden = false}) {
      testId++;
      events.add({'type': 'testStart', 'time': time, 'test': {'id': testId, 'suiteID': id, 'name': name}});
      time += ms;
      events.add({
        'type': 'testDone',
        'time': time,
        'testID': testId,
        'result': result == 'skip' ? 'success' : result,
        'skipped': result == 'skip',
        'hidden': hidden,
      });
    }

    run('loading ${root.path}/$file', load, loads ? 'success' : 'error', hidden: loads);
    for (final (name, ms, result) in cases) {
      run(name, ms, result);
    }
    run('(tearDownAll)', 10, 'success', hidden: true);
    return events;
  }

  /// Record a run of [suites]; [done] false is a killed run, its last line cut off.
  void run(List<List<Map<String, Object?>>> suites,
      {bool done = true, bool partial = false, bool failFast = false, bool success = true, int day = 1}) {
    final lines = [
      for (final s in suites)
        for (final e in s) jsonEncode(e),
      done ? jsonEncode({'type': 'done', 'time': 9000, 'success': success}) : '{"type":"test',
    ];
    final report = File('${root.path}/report.json')..writeAsStringSync(lines.join('\n'));
    record(folder, report.path,
        root: root.path,
        commit: 'abc123',
        workers: 4,
        wall: 12000,
        partial: partial,
        failFast: failFast,
        now: DateTime.utc(2026, 1, day));
    expect(report.existsSync(), isFalse, reason: 'folded, so deleted');
  }

  Map<String, dynamic> file(String name) => loadStore(folder)['files'][name] as Map<String, dynamic>;
  Map<String, dynamic> one(String name, String test) => file(name)['cases'][test] as Map<String, dynamic>;
  List<String> runLines() => File('$folder/runs.tsv').readAsLinesSync();

  final now = DateTime.utc(2026, 1, 3);

  test('a first run records cases, the file with its load time, and a run line', () {
    run([suite(1, 'test/a_test.dart', [('fast', 20, 'success'), ('slow', 400, 'error')], load: 3000)]);
    expect(one('test/a_test.dart', 'slow'), containsPair('result', 'fail'));
    expect(one('test/a_test.dart', 'slow'), allOf(containsPair('runs', 1), containsPair('last', 400)));
    expect(file('test/a_test.dart'), allOf(containsPair('load', 3000), containsPair('last', 3430)));
    expect(file('test/a_test.dart')['result'], 'fail');
    expect(file('test/a_test.dart')['cases'], hasLength(2), reason: 'loading and tearDownAll are no cases');
    expect(runLines(), hasLength(2));
    final values = runLines().last.split('\t');
    expect(values[1], 'abc123');
    expect(values.sublist(3), ['4', '2', '12000']);
  });

  test('the average takes 30% of the newest run, and other files stay as they were', () {
    run([suite(1, 'test/a_test.dart', [('x', 1000, 'success')]), suite(2, 'test/b_test.dart', [('y', 50, 'success')])]);
    final b = jsonEncode(file('test/b_test.dart'));
    run([suite(1, 'test/a_test.dart', [('x', 2000, 'success')])], day: 2);
    expect(one('test/a_test.dart', 'x'), allOf(containsPair('avg', 1300), containsPair('last', 2000)));
    expect(one('test/a_test.dart', 'x')['runs'], 2);
    expect(file('test/a_test.dart')['history'], hasLength(2));
    expect(jsonEncode(file('test/b_test.dart')), b);
  });

  test('a skipped case records no time', () {
    run([suite(1, 'test/a_test.dart', [('x', 1000, 'success'), ('never', 0, 'skip')])]);
    expect(file('test/a_test.dart')['cases'].keys, ['x']);
    run([suite(1, 'test/a_test.dart', [('x', 5, 'skip'), ('y', 10, 'success')])], day: 2);
    expect(one('test/a_test.dart', 'x'), allOf(containsPair('last', 1000), containsPair('runs', 1)));
    expect(one('test/a_test.dart', 'x')['result'], 'skip');
  });

  test('a renamed case goes after a whole run, but not after a filtered or killed one', () {
    run([suite(1, 'test/a_test.dart', [('old', 10, 'success'), ('kept', 20, 'success')])]);
    final time = file('test/a_test.dart')['last'];
    run([suite(1, 'test/a_test.dart', [('kept', 30, 'success')])], partial: true);
    run([suite(1, 'test/a_test.dart', [('kept', 30, 'success')])], done: false);
    run([suite(1, 'test/a_test.dart', [('kept', 30, 'success')])], failFast: true, success: false);
    expect(file('test/a_test.dart')['cases'].keys, containsAll(['old', 'kept']));
    expect(file('test/a_test.dart'), allOf(containsPair('runs', 1), containsPair('last', time)));
    expect(one('test/a_test.dart', 'kept')['runs'], 4, reason: 'the cases that finished are recorded');
    run([suite(1, 'test/a_test.dart', [('kept', 30, 'success')])]);
    expect(file('test/a_test.dart')['cases'].keys, ['kept']);
  });

  test('failed: cases that failed last, and a file that did not load until it does again', () {
    run([suite(1, 'test/a_test.dart', [('x', 10, 'error')])]);
    run([suite(2, 'test/b_test.dart', [], loads: false)], day: 2, success: false);
    expect(failures(loadStore(folder), now), [
      ' 2d  a_test  x',
      ' 1d  b_test  (file)',
      'age  file    case',
    ]);
    run([suite(1, 'test/a_test.dart', [('x', 10, 'success')]), suite(2, 'test/b_test.dart', [('y', 1, 'success')])]);
    expect(failures(loadStore(folder), now), isEmpty);
  });

  test('slowest files and cases come last, with the column names under them', () {
    run([
      suite(1, 'test/slow_test.dart', [('merge', 9000, 'success')]),
      suite(2, 'test/mid_test.dart', [('merge again', 500, 'success')]),
      suite(3, 'test/quick_test.dart', [('other', 1, 'success')]),
    ]);
    expect(answer(folder, {'n': '2'}, now), [
      ' 0.61    0.61    0.10     1   2d  mid_test',
      ' 9.11    9.11    0.10     1   2d  slow_test',
      'avg-s  last-s  load-s  runs  age  file',
    ]);
    expect(answer(folder, {'show': 'cases', 'filter': 'MERGE'}, now), [
      ' 0.50    0.50     1   2d  pass    mid_test   merge again',
      ' 9.00    9.00     1   2d  pass    slow_test  merge',
      'avg-s  last-s  runs  age  result  file       case',
    ]);
    expect(answer(folder, {'filter': 'quick'}, now), hasLength(2));
    expect(answer(folder, {'filter': 'nothing'}, now), isEmpty);
  });

  test('history shows how one file moved over its runs', () {
    run([suite(1, 'test/a_test.dart', [('x', 1000, 'success')])]);
    run([suite(1, 'test/a_test.dart', [('x', 200, 'success')])], day: 2);
    final lines = answer(folder, {'history': 'a_test'}, now);
    expect(lines, hasLength(3));
    expect(lines[0], matches(r'^2026-01-0\d \d\d:\d\d  1\.11 +0\.10 +1 +4  abc123  pass +a_test$'));
    expect(lines[1], contains('0.31'));
    expect(answer(folder, {'history': 'test/a_test.dart'}, now), lines);
  });

  test('two runs ending together: the second waits for the first, and gives up in the end', () async {
    Directory(folder).createSync(recursive: true);
    final other = File('$folder/store.lock').openSync(mode: FileMode.append)..lockSync(FileLock.exclusive);
    addTearDown(other.closeSync);
    // a lock is per handle on Windows and per process elsewhere, where this cannot be seen in one
    expect(() => withLock(folder, () {}, patience: const Duration(milliseconds: 120)),
        Platform.isWindows ? throwsA(isA<FileSystemException>()) : returnsNormally);
  });

  test('a report that is gone, and a store that cannot be read, cost nothing', () {
    record(folder, '${root.path}/no-such.json');
    expect(File('$folder/runs.tsv').existsSync(), isFalse);
    File('$folder/store.json').writeAsStringSync('{"files":');
    run([suite(1, 'test/a_test.dart', [('x', 10, 'success')])]);
    expect(one('test/a_test.dart', 'x')['runs'], 1);
    expect(File('$folder/store.json.bad').existsSync(), isTrue);
  });

  test('where the store is, and the arguments make passes', () {
    expect(storeFolder({'APPDATA': 'C:/u/AppData/Roaming', 'HOME': 'C:/u'}), 'C:/u/AppData/Roaming/nvimos/test-times');
    expect(storeFolder({'HOME': '/home/u'}), '/home/u/.local/state/nvimos/test-times');
    expect(storeFolder({'XDG_STATE_HOME': '/s', 'HOME': '/home/u'}), '/s/nvimos/test-times');
    expect(storeFolder({'NVIMOS_TEST_TIMES': '/t', 'APPDATA': 'a'}), '/t');
    expect(parseArgs(['show=', 'filter=a=b', 'record', 'n=3']), {'filter': 'a=b', 'n': '3'});
  });
}
