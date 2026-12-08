// CI test times and coverage kept in R2 (OpenSpec change ops-ci-test-metrics; tool/ci_metrics.md says
// how to set it up and read the reports). dart: libraries only, so no pub get is needed.
//
//   write  report=<json> out=<folder> [lcov=<file>]   one file about this run (GITHUB_* name it)
//   upload folder=<folder> [only=<ref>] [strict=1]    <folder>/… to the bucket
//   fetch  folder=<folder> period=<p> [now=<date>]    the runs a report needs, from the bucket
//   report data=<folder> out=<folder> period=<p> [now=<date>]      p: weekly, monthly, yearly
//
// The logs of this repository are public: nothing here prints a secret, an endpoint, a bucket name or
// what the aws tool said.
import 'dart:convert';
import 'dart:io';

import 'test_times.dart';

/// Rows of a Markdown list; the CSV files have all of them.
const topRows = 10;

const secretNames = ['R2_ACCESS_KEY_ID', 'R2_SECRET_ACCESS_KEY', 'R2_ENDPOINT', 'R2_BUCKET'];

// {{{ one run's file

/// Line coverage of an lcov file, per file and in total; null when it names no lines.
Map<String, Object>? parseLcov(Iterable<String> lines, String root) {
  final files = <Map<String, Object>>[];
  var file = '', found = 0, hit = 0, allFound = 0, allHit = 0;
  double percent(int hit, int found) => found == 0 ? 100 : (hit * 10000 / found).round() / 100;
  for (final line in lines) {
    if (line.startsWith('SF:')) {
      file = relativePath(line.substring(3), root);
      found = hit = 0;
    } else if (line.startsWith('LF:')) {
      found = int.parse(line.substring(3));
    } else if (line.startsWith('LH:')) {
      hit = int.parse(line.substring(3));
    } else if (line == 'end_of_record') {
      files.add({'file': file, 'line_percent': percent(hit, found), 'lines': found, 'hit': hit});
      allFound += found;
      allHit += hit;
    }
  }
  if (allFound == 0) return null;
  return {'line_percent': percent(allHit, allFound), 'lines': allFound, 'hit': allHit, 'files': files};
}

/// The file's path in the bucket and its content. A rerun has its own attempt, so it never
/// overwrites the first try: that pair is what shows a flaky test.
({String path, Map<String, Object?> content}) runFile(Report report, Map<String, String> env, DateTime now,
    {Map<String, Object>? coverage}) {
  final at = now.toUtc();
  final system = (env['RUNNER_OS'] ?? Platform.operatingSystem).toLowerCase();
  final run = env['GITHUB_RUN_ID'] ?? '0', attempt = env['GITHUB_RUN_ATTEMPT'] ?? '1';
  final day = at.toIso8601String().substring(0, 10).replaceAll('-', '/');
  return (
    path: 'timings/$day/$run-$attempt-$system.json',
    content: {
      'run_id': run,
      'attempt': int.tryParse(attempt) ?? 1,
      'commit_sha': env['GITHUB_SHA'] ?? '',
      'branch': env['GITHUB_REF_NAME'] ?? '',
      'workflow': env['GITHUB_WORKFLOW'] ?? '',
      'system': system,
      'timestamp': at.toIso8601String(),
      'total_ms': report.lastTime,
      'complete': report.done,
      'tests': [
        for (final s in report.suites) ...[
          for (final c in s.cases.entries)
            {'suite': s.file, 'name': c.key, 'duration_ms': c.value.ms, 'status': c.value.result},
          // a file that did not load, or whose setUpAll / tearDownAll failed
          if (s.broken) {'suite': s.file, 'name': '(file)', 'duration_ms': 0, 'status': 'fail'},
        ],
      ],
      'coverage': ?coverage,
    },
  );
}

String writeRun(Map<String, String> args, Map<String, String> env, DateTime now) {
  final file = File(args['report']!);
  if (!file.existsSync()) return 'skip-no-report record';
  final root = Directory.current.path;
  List<String> linesOf(File f) => const LineSplitter().convert(utf8.decode(f.readAsBytesSync(), allowMalformed: true));
  final report = parseReport(linesOf(file), root);
  if (report.suites.isEmpty) return 'skip-empty-report record';
  final lcov = File(args['lcov'] ?? 'coverage/lcov.info');
  final run = runFile(report, env, now, coverage: lcov.existsSync() ? parseLcov(linesOf(lcov), root) : null);
  File('${args['out']}/${run.path}')
    ..createSync(recursive: true)
    ..writeAsStringSync(jsonEncode(run.content));
  return 'recorded ${run.path}';
}

// }}}
// {{{ the bucket

typedef RunAws = ProcessResult Function(List<String> args, Map<String, String> env);

ProcessResult _aws(List<String> args, Map<String, String> env) => Process.runSync('aws', args, environment: env);

/// Run `aws s3 …` against R2. Returns null, or what went wrong in words that are safe to log: the
/// exit code and the service's error code, never the tool's own text (it names the endpoint).
String? s3(List<String> command, Map<String, String> env, RunAws aws) {
  try {
    final result = aws([
      's3',
      ...command,
      '--only-show-errors',
      '--endpoint-url', env['R2_ENDPOINT']!,
      '--cli-connect-timeout', '20',
      '--cli-read-timeout', '60',
    ], {
      'AWS_ACCESS_KEY_ID': env['R2_ACCESS_KEY_ID']!,
      'AWS_SECRET_ACCESS_KEY': env['R2_SECRET_ACCESS_KEY']!,
      'AWS_DEFAULT_REGION': 'auto',
      // newer aws tools add checksums by default that S3 look-alikes may refuse
      'AWS_REQUEST_CHECKSUM_CALCULATION': 'when_required',
      'AWS_RESPONSE_CHECKSUM_VALIDATION': 'when_required',
    });
    if (result.exitCode == 0) return null;
    final code = RegExp(r'An error occurred \((\w+)\)').firstMatch('${result.stderr}')?.group(1);
    return 'aws exit ${result.exitCode}${code == null ? '' : ' $code'}';
  } catch (_) {
    return 'aws did not start'; // the exception's text would hold the arguments
  }
}

bool _hasSecrets(Map<String, String> env) => secretNames.every((name) => (env[name] ?? '').isNotEmpty);

/// Copy `<folder>/…` into the bucket. One line either way. Without `strict=1` a failure is a warning
/// and exit 0: the upload must never fail a build.
({String line, int code}) upload(Map<String, String> args, Map<String, String> env, {RunAws aws = _aws}) {
  final folder = args['folder']!, only = args['only'];
  if (!_hasSecrets(env)) return (line: 'skip-no-secrets upload', code: 0);
  if (only != null && env['GITHUB_REF'] != only) return (line: 'skip-not-$only upload', code: 0);
  if (!Directory(folder).existsSync()) return (line: 'skip-nothing upload', code: 0);
  final problem = s3(['cp', folder, 's3://${env['R2_BUCKET']}/', '--recursive'], env, aws);
  if (problem == null) return (line: 'uploaded $folder', code: 0);
  final strict = args['strict'] == '1';
  return (line: '::${strict ? 'error' : 'warning'}::upload failed: $problem', code: strict ? 1 : 0);
}

/// Bring the months a report reads (its period and the one before) into `<folder>/timings`.
({String line, int code}) fetch(Map<String, String> args, Map<String, String> env, DateTime now, {RunAws aws = _aws}) {
  if (!_hasSecrets(env)) return (line: 'skip-no-secrets fetch', code: 0);
  final period = periodOf(args['period']!, now);
  var month = DateTime.utc(period.previous.year, period.previous.month);
  var months = 0;
  for (; month.isBefore(period.end); month = DateTime.utc(month.year, month.month + 1), months++) {
    final prefix = 'timings/${month.toIso8601String().substring(0, 7).replaceAll('-', '/')}/';
    final problem = s3(['sync', 's3://${env['R2_BUCKET']}/$prefix', '${args['folder']}/$prefix'], env, aws);
    if (problem != null) return (line: '::error::fetch failed: $problem', code: 1);
  }
  return (line: 'fetched $months months', code: 0);
}

// }}}
// {{{ reports

typedef Period = ({String kind, String label, DateTime previous, DateTime start, DateTime end});

/// The last whole week (Monday to Sunday), month or year before [now], in UTC, and where the one
/// before it starts.
Period periodOf(String kind, DateTime now) {
  final t = now.toUtc();
  DateTime start(int back) => switch (kind) {
    'weekly' => DateTime.utc(t.year, t.month, t.day - (t.weekday - 1) - 7 * back),
    'monthly' => DateTime.utc(t.year, t.month - back),
    'yearly' => DateTime.utc(t.year - back),
    _ => throw ArgumentError('period=$kind (weekly, monthly, yearly)'),
  };
  final length = switch (kind) { 'weekly' => 10, 'monthly' => 7, _ => 4 };
  return (
    kind: kind,
    label: start(1).toIso8601String().substring(0, length),
    previous: start(2),
    start: start(1),
    end: start(0),
  );
}

double median(List<num> values) {
  final s = [...values]..sort();
  return (s[(s.length - 1) ~/ 2] + s[s.length ~/ 2]) / 2;
}

/// Nearest rank: the smallest value that 95 % of them do not exceed.
num p95(List<num> values) => ([...values]..sort())[(values.length * 95 / 100).ceil() - 1];

/// A test or a suite on one system: times differ too much between systems to mix them.
class Series {
  final times = <num>[], before = <num>[];
  int fails = 0;
}

/// Everything a report says, added up one run at a time so a year's files are never all in memory.
class Totals {
  Totals(this.period);
  final Period period;
  final tests = <(String, String, String), Series>{};
  final suites = <(String, String), Series>{};

  /// Per (day or month, system): run times of whole runs, and line coverage.
  final runtimes = <(String, String), List<num>>{}, coverage = <(String, String), List<num>>{};

  /// What each (commit, system, suite, test) did: both `pass` and `fail` is flaky.
  final outcomes = <(String, String, String, String), Set<String>>{};
  final runs = <List<Object?>>[];

  void add(Map<String, dynamic> run) {
    final at = DateTime.parse(run['timestamp'] as String);
    if (at.isBefore(period.previous) || !at.isBefore(period.end)) return;
    final now = !at.isBefore(period.start);
    final system = run['system'] as String;
    final sums = <String, int>{};
    var failed = 0;
    for (final t in (run['tests'] as List).cast<Map<String, dynamic>>()) {
      final suite = t['suite'] as String, name = t['name'] as String, status = t['status'] as String;
      final ms = t['duration_ms'] as int;
      if (status == 'skip') continue;
      if (status == 'fail') failed++;
      if (name != '(file)') sums[suite] = (sums[suite] ?? 0) + ms;
      final series = tests.putIfAbsent((system, suite, name), Series.new);
      // a failure's time (often a timeout) says nothing about how long the test takes
      if (status == 'pass') (now ? series.times : series.before).add(ms);
      if (!now) continue;
      if (status == 'fail') series.fails++;
      outcomes.putIfAbsent((run['commit_sha'] as String, system, suite, name), () => {}).add(status);
    }
    if (run['complete'] == true) {
      sums.forEach((suite, ms) {
        final series = suites.putIfAbsent((system, suite), Series.new);
        (now ? series.times : series.before).add(ms);
      });
    }
    if (now) _addRun(run, at, system, failed);
  }

  void _addRun(Map<String, dynamic> run, DateTime at, String system, int failed) {
    final bucket = at.toIso8601String().substring(0, period.kind == 'yearly' ? 7 : 10);
    final percent = (run['coverage'] as Map<String, dynamic>?)?['line_percent'] as num?;
    if (run['complete'] == true) runtimes.putIfAbsent((bucket, system), () => []).add(run['total_ms'] as int);
    if (percent != null) coverage.putIfAbsent((bucket, system), () => []).add(percent);
    runs.add([
      run['timestamp'], system, run['commit_sha'], run['run_id'], run['attempt'], run['complete'], run['total_ms'],
      (run['tests'] as List).length, failed, percent,
    ]);
  }

  /// Tests that passed and failed on one commit, with the number of such commits, most first.
  List<MapEntry<(String, String, String), int>> get flaky {
    final found = <(String, String, String), int>{};
    for (final o in outcomes.entries) {
      if (o.value.length < 2) continue;
      final key = (o.key.$2, o.key.$3, o.key.$4);
      found[key] = (found[key] ?? 0) + 1;
    }
    return found.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }
}

String _s(num ms) => (ms / 1000).toStringAsFixed(2);

List<String> _table(String title, String head, Iterable<List<Object>> rows) {
  String cell(Object v) => '$v'.replaceAll('|', r'\|').replaceAll('\n', ' ');
  final columns = head.split(',');
  return [
    '',
    '## $title',
    '',
    if (rows.isEmpty) 'none' else ...[
      '| ${columns.join(' | ')} |',
      '|${' --- |' * columns.length}',
      for (final r in rows) '| ${r.map(cell).join(' | ')} |',
    ],
  ];
}

String markdown(Totals t) {
  List<K> keys<K extends Object>(Map<K, Object> map) => map.keys.toList()..sort((a, b) => '$a'.compareTo('$b'));
  final slowest = [for (final e in t.tests.entries) if (e.value.times.isNotEmpty) e]
    ..sort((a, b) => median(b.value.times).compareTo(median(a.value.times)));
  final suites = [for (final e in t.suites.entries) if (e.value.times.isNotEmpty) e]
    ..sort((a, b) => median(b.value.times).compareTo(median(a.value.times)));
  double delta(Series s) => median(s.times) - median(s.before);
  final regressions = [
    for (final e in slowest) if (e.value.before.isNotEmpty && delta(e.value) > 0) e,
  ]..sort((a, b) => delta(b.value).compareTo(delta(a.value)));
  final flaky = t.flaky;
  final end = t.period.end.subtract(const Duration(days: 1));
  return [
    '# Tests, ${t.period.kind} report ${t.period.label}',
    '',
    '${t.period.start.toIso8601String().substring(0, 10)} to ${end.toIso8601String().substring(0, 10)} (UTC), '
        '${t.runs.length} runs. Times in seconds. All tests and suites are in the CSV files.',
    ..._table('Total runtime', 'when,system,runs,median,max', [
      for (final k in keys(t.runtimes))
        [k.$1, k.$2, t.runtimes[k]!.length, _s(median(t.runtimes[k]!)), _s(t.runtimes[k]!.reduce((a, b) => a > b ? a : b))],
    ]),
    ..._table('Line coverage', 'when,system,runs,percent', [
      for (final k in keys(t.coverage))
        [k.$1, k.$2, t.coverage[k]!.length, median(t.coverage[k]!).toStringAsFixed(2)],
    ]),
    ..._table('Flaky tests (${flaky.length})', 'commits,system,suite,test', [
      for (final f in flaky) [f.value, f.key.$1, shortName(f.key.$2), f.key.$3],
    ]),
    ..._table('Largest regressions (median against the period before)', 'slower-by,before,now,system,suite,test', [
      for (final e in regressions.take(topRows))
        [_s(delta(e.value)), _s(median(e.value.before)), _s(median(e.value.times)),
          e.key.$1, shortName(e.key.$2), e.key.$3],
    ]),
    ..._table('Slowest tests', 'median,p95,runs,system,suite,test', [
      for (final e in slowest.take(topRows))
        [_s(median(e.value.times)), _s(p95(e.value.times)), e.value.times.length,
          e.key.$1, shortName(e.key.$2), e.key.$3],
    ]),
    ..._table('Slowest suites (sum of their tests, loading not counted)', 'median,p95,runs,system,suite', [
      for (final e in suites.take(topRows))
        [_s(median(e.value.times)), _s(p95(e.value.times)), e.value.times.length, e.key.$1, shortName(e.key.$2)],
    ]),
    '',
  ].join('\n');
}

String csv(String head, Iterable<List<Object?>> rows) {
  String field(Object? v) {
    final text = '${v ?? ''}';
    return text.contains(RegExp('[,"\r\n]')) ? '"${text.replaceAll('"', '""')}"' : text;
  }

  return [head, for (final r in rows) r.map(field).join(','), ''].join('\n');
}

/// median, p95 (ms, passed runs only) and the median of the period before.
List<Object?> _stats(Series s) => [
  s.times.length,
  s.times.isEmpty ? null : median(s.times),
  s.times.isEmpty ? null : p95(s.times),
  s.before.isEmpty ? null : median(s.before),
];

/// Read `<data>/timings/**.json` and write `<out>/reports/<period>/<label>*`.
String writeReport(Map<String, String> args, DateTime now) {
  final totals = Totals(periodOf(args['period']!, now));
  final folder = Directory('${args['data']}/timings');
  final files = !folder.existsSync()
      ? <File>[]
      : (folder.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.json')).toList()
        ..sort((a, b) => a.path.compareTo(b.path)));
  var bad = 0;
  for (final file in files) {
    try {
      totals.add(jsonDecode(file.readAsStringSync()) as Map<String, dynamic>);
    } catch (_) {
      bad++; // one cut or foreign file must not lose the report
    }
  }
  final note = bad == 0 ? '' : ' ($bad unreadable files left out)';
  if (totals.runs.isEmpty) return 'skip-no-runs ${totals.period.kind} ${totals.period.label}$note';
  final base = '${args['out']}/reports/${totals.period.kind}/${totals.period.label}';
  void write(String name, String text) => File('$base$name')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);
  write('.md', markdown(totals));
  write('-tests.csv', csv('system,suite,test,passed_runs,median_ms,p95_ms,previous_median_ms,failed_runs', [
    for (final e in totals.tests.entries)
      if (e.value.times.isNotEmpty || e.value.fails > 0)
        [e.key.$1, e.key.$2, e.key.$3, ..._stats(e.value), e.value.fails],
  ]));
  write('-suites.csv', csv('system,suite,runs,median_ms,p95_ms,previous_median_ms', [
    for (final e in totals.suites.entries)
      if (e.value.times.isNotEmpty) [e.key.$1, e.key.$2, ..._stats(e.value)],
  ]));
  write('-runs.csv', csv('timestamp,system,commit,run_id,attempt,complete,total_ms,tests,failed,line_percent', totals.runs));
  return 'reported ${totals.period.kind} ${totals.period.label}$note';
}

// }}}

void main(List<String> argv) {
  final args = parseArgs(argv);
  final env = Platform.environment;
  try {
    final now = args['now'] == null ? DateTime.now() : DateTime.parse('${args['now']}T00:00:00Z');
    final result = switch (argv.firstOrNull) {
      'write' => (line: writeRun(args, env, now), code: 0),
      'upload' => upload(args, env),
      'fetch' => fetch(args, env, now),
      'report' => (line: writeReport(args, now), code: 0),
      _ => throw ArgumentError('write, upload, fetch or report'),
    };
    stdout.writeln(result.line);
    exitCode = result.code;
  } catch (e) {
    // the type only: a message could hold a value from the environment
    stderr.writeln('ci_metrics ${argv.firstOrNull} failed: ${e.runtimeType}');
    exitCode = 1;
  }
}
