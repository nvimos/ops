import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/ci_metrics.dart';
import '../tool/test_times.dart';
import 'support/temp_dirs.dart';

/// OpenSpec change ops-ci-test-metrics: the file a CI run records, the upload that must stay quiet
/// and harmless, and the reports read from a folder. No bucket, no network: `aws` is a stand-in.
void main() {
  late String root;

  setUp(() => root = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_metrics_')).path);

  const secrets = {
    'R2_ACCESS_KEY_ID': 'key-id',
    'R2_SECRET_ACCESS_KEY': 'key-secret',
    'R2_ENDPOINT': 'https://account.example.invalid',
    'R2_BUCKET': 'bucket-name',
  };

  /// Stands in for the aws tool and keeps what it was asked.
  final calls = <List<String>>[];
  RunAws aws({int exit = 0, String stderr = ''}) => (args, env) {
    calls.add(args);
    return ProcessResult(0, exit, '', stderr);
  };

  setUp(calls.clear);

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
    final run = runFile(report, {
      'GITHUB_RUN_ID': '77',
      'GITHUB_RUN_ATTEMPT': '2',
      'GITHUB_SHA': 'abc',
      'GITHUB_REF_NAME': 'main',
      'GITHUB_WORKFLOW': 'test',
      'RUNNER_OS': 'macOS',
    }, DateTime.utc(2026, 12, 8, 23, 59), coverage: coverage);

    expect(run.path, 'timings/2026/12/08/77-2-macos.json');
    expect(run.content, containsPair('commit_sha', 'abc'));
    expect(run.content, containsPair('total_ms', 50));
    expect(run.content, containsPair('complete', true));
    expect(run.content['tests'], [
      {'suite': 'test/a_test.dart', 'name': 'adds', 'duration_ms': 25, 'status': 'fail'},
      {'suite': 'test/a_test.dart', 'name': '(file)', 'duration_ms': 0, 'status': 'fail'},
    ]);
    expect(coverage!['line_percent'], 50);
    expect((coverage['files'] as List).first, {'file': 'lib/a.dart', 'line_percent': 75, 'lines': 4, 'hit': 3});
  });

  test('upload without all four secrets says one line and starts nothing', () {
    for (final missing in secretNames) {
      final result = upload({'folder': root}, {...secrets, missing: ''}, aws: aws());
      expect(result, (line: 'skip-no-secrets upload', code: 0));
    }
    expect(calls, isEmpty);
  });

  test('upload goes only from the given ref, to the bucket at the R2 endpoint', () {
    final args = {'folder': root, 'only': 'refs/heads/main'};
    expect(upload(args, {...secrets, 'GITHUB_REF': 'refs/heads/PR-x'}, aws: aws()).line,
        'skip-not-refs/heads/main upload');
    expect(calls, isEmpty);

    expect(upload(args, {...secrets, 'GITHUB_REF': 'refs/heads/main'}, aws: aws()).code, 0);
    expect(calls.single.take(5), ['s3', 'cp', root, 's3://bucket-name/', '--recursive']);
    expect(calls.single, containsAllInOrder(['--endpoint-url', 'https://account.example.invalid']));
  });

  test('a failed upload is a warning that names no secret and fails nothing', () {
    const said = 'upload failed: An error occurred (AccessDenied) at https://account.example.invalid/bucket-name';
    final failed = upload({'folder': root}, secrets, aws: aws(exit: 1, stderr: said));
    expect(failed, (line: '::warning::upload failed: aws exit 1 AccessDenied', code: 0));

    final gone = upload({'folder': root}, secrets,
        aws: (args, env) => throw ProcessException('aws', args, 'not found'));
    expect(gone, (line: '::warning::upload failed: aws did not start', code: 0));

    // the report workflow wants to hear of it
    expect(upload({'folder': root, 'strict': '1'}, secrets, aws: aws(exit: 2)).code, 1);
  });

  test('fetch brings the months of the period and of the one before', () {
    final result = fetch({'folder': root, 'period': 'monthly'}, secrets, DateTime.utc(2027, 1, 3), aws: aws());
    expect(result, (line: 'fetched 2 months', code: 0));
    expect([for (final c in calls) c[2]], ['s3://bucket-name/timings/2026/11/', 's3://bucket-name/timings/2026/12/']);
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
    File('$root/data/timings/${day.replaceAll('-', '/')}/$id-$attempt-linux.json')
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
    File('$root/data/timings/2026/12/09/cut.json').writeAsStringSync('{"run_id"');

    final line = writeReport({'data': '$root/data', 'out': '$root/out', 'period': 'weekly'}, DateTime.utc(2026, 12, 14));

    expect(line, 'reported weekly 2026-12-07 (1 unreadable files left out)');
    String read(String name) => File('$root/out/reports/weekly/2026-12-07$name').readAsStringSync();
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
    expect(File('$root/out/reports/yearly/2026.md').readAsStringSync(), contains('| 2026-11 | linux | 1 | 70.00 |'));
    expect(writeReport(args('weekly'), DateTime.utc(2027, 3, 1)), 'skip-no-runs weekly 2027-02-22');
    expect(Directory('$root/out/reports/weekly').existsSync(), isFalse);
  });
}
