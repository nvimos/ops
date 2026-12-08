import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/ci_metrics.dart';
import '../tool/test_times.dart';
import 'support/temp_dirs.dart';

/// OpenSpec change ops-ci-test-metrics: the file a CI run records, the upload to release assets that
/// must never fail a build, and the reports read from a folder. No network: `gh` is a stand-in.
void main() {
  late String root;

  setUp(() => root = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_metrics_')).path);

  /// Stands in for `gh release …`: releases by tag with their assets' addresses.
  final releases = <String, List<String>>{};
  final calls = <List<String>>[];
  ProcessResult gh(List<String> args) {
    calls.add(args);
    ProcessResult ok([Iterable<String> lines = const []]) => ProcessResult(0, 0, lines.join('\n'), '');
    switch (args[1]) {
      case 'list':
        return ok(releases.keys);
      case 'view':
        final assets = releases[args[2]];
        return assets == null ? ProcessResult(0, 1, '', 'release not found') : ok(assets);
      case 'create':
        releases[args[2]] = [];
        return ok();
      case 'upload':
        for (final file in args.skip(3).where((a) => a != '--clobber')) {
          releases[args[2]]!.add('https://example.invalid/download/${args[2]}/${File(file).uri.pathSegments.last}');
        }
        return ok();
      default:
        throw StateError('$args');
    }
  }

  setUp(() {
    releases.clear();
    calls.clear();
  });

  test('a run file holds the run, each test and line coverage', () {
    final report = parseReport([
      for (final e in [
        {'type': 'suite', 'time': 0, 'suite': {'id': 0, 'path': '$root/test/a_test.dart'}},
        {'type': 'testStart', 'time': 5, 'test': {'id': 1, 'suiteID': 0, 'name': 'adds'}},
        {'type': 'testDone', 'time': 30, 'testID': 1, 'result': 'error', 'skipped': false},
        {'type': 'testStart', 'time': 30, 'test': {'id': 2, 'suiteID': 0, 'name': '(setUpAll)'}},
        {'type': 'testDone', 'time': 40, 'testID': 2, 'result': 'error', 'skipped': false},
        {'type': 'done', 'time': 50, 'success': false},
      ])
        jsonEncode(e),
    ], root);
    final coverage = parseLcov([
      'SF:lib/a.dart', 'LF:4', 'LH:3', 'end_of_record', //
      'SF:lib/b.dart', 'LF:2', 'LH:0', 'end_of_record',
    ], root);
    final file = runFile(report, {
      'GITHUB_RUN_ID': '77',
      'GITHUB_RUN_ATTEMPT': '2',
      'GITHUB_SHA': 'abc',
      'GITHUB_REF_NAME': 'main',
      'GITHUB_WORKFLOW': 'test',
      'RUNNER_OS': 'macOS',
    }, DateTime.utc(2026, 12, 8, 23, 59), coverage: coverage);

    expect(file.name, '2026-12-08-77-2-macos.json');
    expect(file.content, containsPair('commit_sha', 'abc'));
    expect(file.content, containsPair('total_ms', 50));
    expect(file.content, containsPair('complete', true));
    expect(file.content['tests'], [
      {'suite': 'test/a_test.dart', 'name': 'adds', 'duration_ms': 25, 'status': 'fail'},
      {'suite': 'test/a_test.dart', 'name': '(file)', 'duration_ms': 0, 'status': 'fail'},
    ]);
    expect(coverage!['line_percent'], 50);
    expect((coverage['files'] as List).first, {'file': 'lib/a.dart', 'line_percent': 75, 'lines': 4, 'hit': 3});
  });

  /// Files to upload, in a folder of their own.
  String folderWith(List<String> names) {
    for (final name in names) {
      File('$root/send/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync('{}');
    }
    return '$root/send';
  }

  const run = '2026-12-08-77-1-linux.json';

  test('upload makes the month release and the reports release, never Latest', () {
    final result = upload({'folder': folderWith([run, 'weekly-2026-12-07.md'])}, {}, gh: gh);

    expect(result.code, 0);
    expect(result.line.split('\n'), unorderedEquals(['uploaded 1 to ci-data-2026-12', 'uploaded 1 to ci-reports']));
    expect(releases['ci-data-2026-12']!.single, endsWith('/$run'));
    for (final create in calls.where((c) => c[1] == 'create')) {
      expect(create, containsAll(['--prerelease', '--latest=false']));
      expect(create[2], isNot(startsWith('v')));
    }
  });

  test('a release another job made first is used, and a full one is followed by the next', () {
    // the first look finds nothing, then the create fails because it is there by now
    var looks = 0;
    ProcessResult race(List<String> args) {
      if (args[1] == 'view' && looks++ == 0) return ProcessResult(0, 1, '', 'release not found');
      if (args[1] == 'create') return ProcessResult(0, 1, '', 'HTTP 422: already_exists');
      return gh(args);
    }

    releases['ci-data-2026-12'] = [];
    expect(upload({'folder': folderWith([run])}, {}, gh: race).line, 'uploaded 1 to ci-data-2026-12');

    releases['ci-data-2026-12'] = List.filled(assetLimit, 'x');
    expect(releaseWithRoom('ci-data-2026-12', 1, gh), 'ci-data-2026-12-2');
    releases['ci-data-2026-12'] = List.filled(assetLimit - 1, 'x');
    expect(releaseWithRoom('ci-data-2026-12', 1, gh), 'ci-data-2026-12');
  });

  test('upload goes only from the given ref, and a failure is a warning that fails nothing', () {
    final args = {'folder': folderWith([run]), 'only': 'refs/heads/main'};
    expect(upload(args, {'GITHUB_REF': 'refs/heads/PR-x'}, gh: gh).line, 'skip-not-refs/heads/main upload');
    expect(upload({'folder': '$root/none'}, {}, gh: gh).line, 'skip-nothing upload');
    expect(calls, isEmpty);

    const main = {'GITHUB_REF': 'refs/heads/main'};
    ProcessResult refused(List<String> a) => ProcessResult(0, 1, '', 'HTTP 403: not allowed\nmore');
    expect(upload(args, main, gh: refused, pause: () {}),
        (line: '::warning::upload failed: cannot make release ci-data-2026-12: HTTP 403: not allowed', code: 0));
    ProcessResult missing(List<String> a) => throw ProcessException('gh', a, 'not found');
    expect(upload(args, main, gh: missing).code, 0);
    // the report workflow wants to hear of it
    expect(upload({...args, 'strict': '1'}, main, gh: refused, pause: () {}).code, 1);
  });

  test('fetch brings the runs of the period and of the one before, from every part', () async {
    for (final tag in ['ci-data-2026-10', 'ci-data-2026-11', 'ci-data-2026-12', 'ci-data-2026-12-2', 'v2026-12-03']) {
      releases[tag] = ['https://example.invalid/download/$tag/$tag.json'];
    }
    final result = await fetch({'folder': '$root/data', 'period': 'monthly'}, DateTime.utc(2027, 1, 3),
        gh: gh, download: (url) async => utf8.encode(url.path));

    expect(result, (line: 'fetched 3 runs', code: 0));
    expect([for (final f in Directory('$root/data').listSync()) f.uri.pathSegments.last],
        unorderedEquals(['ci-data-2026-11.json', 'ci-data-2026-12.json', 'ci-data-2026-12-2.json']));
  });

  test('a period is the last whole week, month or year', () {
    final now = DateTime.utc(2027, 1, 6); // a Wednesday
    final week = periodOf('weekly', now);
    expect((week.previous, week.start, week.end),
        (DateTime.utc(2026, 12, 21), DateTime.utc(2026, 12, 28), DateTime.utc(2027, 1, 4)));
    expect(periodOf('monthly', now).label, '2026-12');
    expect(periodOf('yearly', now).label, '2026');
    expect(() => periodOf('daily', now), throwsArgumentError);
  });

  test('median and p95', () {
    expect(median([30, 10, 20, 40]), 25);
    expect(p95([for (var i = 1; i <= 20; i++) i]), 19);
    expect(p95([7]), 7);
  });

  /// One run's file in the data folder.
  void record(String day, String id, List<(String, int, String)> tests,
      {String commit = 'c1', int attempt = 1, int total = 60000, bool complete = true, double? percent}) {
    File('$root/data/$day-$id-$attempt-linux.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({
        'run_id': id,
        'attempt': attempt,
        'commit_sha': commit,
        'system': 'linux',
        'timestamp': '${day}T12:00:00.000Z',
        'total_ms': total,
        'complete': complete,
        'tests': [
          for (final (name, ms, status) in tests)
            {'suite': 'test/a_test.dart', 'name': name, 'duration_ms': ms, 'status': status},
        ],
        if (percent != null) 'coverage': {'line_percent': percent},
      }));
  }

  test('a weekly report from a folder: trends, flaky, regressions, slowest, CSV', () {
    // the week before
    record('2026-12-01', '1', [('slow, "quoted"', 1000, 'pass'), ('steady', 500, 'pass')]);
    // the week reported: the same commit fails, then passes on the rerun
    record('2026-12-08', '2', [('slow, "quoted"', 3000, 'pass'), ('steady', 500, 'pass'), ('a|b', 9000, 'fail')],
        commit: 'c2', total: 80000, percent: 71.5);
    record('2026-12-08', '2', [('a|b', 20, 'pass'), ('steady', 500, 'skip')], commit: 'c2', attempt: 2, total: 40000);
    // a killed run counts for its tests, not for the total; a newer one is outside the week
    record('2026-12-09', '3', [('steady', 500, 'pass')], commit: 'c3', total: 1, complete: false);
    record('2026-12-15', '4', [('steady', 99000, 'pass')]);
    File('$root/data/cut.json').writeAsStringSync('{"run_id"');

    final line = writeReport({'data': '$root/data', 'out': '$root/out', 'period': 'weekly'}, DateTime.utc(2026, 12, 14));

    expect(line, 'reported weekly 2026-12-07 (1 unreadable files left out)');
    String read(String name) => File('$root/out/weekly-2026-12-07$name').readAsStringSync();
    final md = read('.md');
    expect(md, contains('2026-12-07 to 2026-12-13 (UTC), 3 runs.'));
    expect(md, contains('| 2026-12-08 | linux | 2 | 60.00 | 80.00 |'));
    expect(md, isNot(contains('| 2026-12-09 | linux | 1 |')));
    expect(md, contains('| 2026-12-08 | linux | 1 | 71.50 |'));
    expect(md, contains('## Flaky tests (1)'));
    expect(md, contains(r'| 1 | linux | a_test | a\|b |'));
    expect(md, contains('| 2.00 | 1.00 | 3.00 | linux | a_test | slow, "quoted" |'));
    expect(md, contains('| 3.00 | 3.00 | 1 | linux | a_test | slow, "quoted" |'));
    expect(read('-tests.csv'), contains('linux,test/a_test.dart,"slow, ""quoted""",1,3000.0,3000,1000.0,0\n'));
    expect(read('-tests.csv'), contains('linux,test/a_test.dart,a|b,1,20.0,20,,1\n'));
    expect(read('-suites.csv'), startsWith('system,suite,runs,median_ms,p95_ms,previous_median_ms\n'));
    expect(read('-runs.csv').trim().split('\n'), hasLength(4));
  });

  test('monthly and yearly read the same folder; an empty period writes nothing', () {
    record('2026-11-30', '1', [('steady', 500, 'pass')], percent: 70);
    Map<String, String> args(String period) => {'data': '$root/data', 'out': '$root/out', 'period': period};

    expect(writeReport(args('monthly'), DateTime.utc(2026, 12, 1)), 'reported monthly 2026-11');
    expect(writeReport(args('yearly'), DateTime.utc(2027, 1, 1)), 'reported yearly 2026');
    expect(File('$root/out/yearly-2026.md').readAsStringSync(), contains('| 2026-11 | linux | 1 | 70.00 |'));
    expect(writeReport(args('weekly'), DateTime.utc(2027, 3, 1)), 'skip-no-runs weekly 2027-02-22');
    expect(File('$root/out/weekly-2027-02-22.md').existsSync(), isFalse);
  });
}
