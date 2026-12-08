// CI test times and coverage kept as GitHub release assets (OpenSpec change ops-ci-test-metrics;
// tool/ci_metrics.md says how to read and delete them). dart: libraries only, so no pub get is needed.
//
//   write  report=<json> out=<folder> [lcov=<file>]   one file about this run (GITHUB_* name it)
//   upload folder=<folder> [only=<ref>] [strict=1]    the folder's files to their releases
//   fetch  folder=<folder> period=<p> [now=<date>]    the runs a report needs, from the releases
//   report data=<folder> out=<folder> period=<p> [now=<date>]      p: weekly, monthly, yearly
//
// upload and fetch use `gh`, which takes GH_TOKEN and GH_REPO from the environment.
import 'dart:convert';
import 'dart:io';

import 'test_times.dart';

/// Rows of a Markdown list; the CSV files have all of them.
const topRows = 10;

/// GitHub's limit of assets in one release.
const assetLimit = 1000;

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

/// The run's asset name and content. A rerun has its own attempt, so it never overwrites the first
/// try: that pair is what shows a flaky test. The name starts with the day: it picks the release.
({String name, Map<String, Object?> content}) runFile(Report report, Map<String, String> env, DateTime now,
    {Map<String, Object>? coverage}) {
  final at = now.toUtc();
  final system = (env['RUNNER_OS'] ?? Platform.operatingSystem).toLowerCase();
  final run = env['GITHUB_RUN_ID'] ?? '0', attempt = env['GITHUB_RUN_ATTEMPT'] ?? '1';
  final day = at.toIso8601String().substring(0, 10);
  return (
    name: '$day-$run-$attempt-$system.json',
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
  File('${args['out']}/${run.name}')
    ..createSync(recursive: true)
    ..writeAsStringSync(jsonEncode(run.content));
  return 'recorded ${run.name}';
}

// }}}
// {{{ the releases
//
// Raw runs: one release a month, `ci-data-YYYY-MM`. Reports: `ci-reports`. A full one is followed by
// `-2`, `-3`, … They are prereleases, never Latest, and their tags do not start with `v`.

typedef Gh = ProcessResult Function(List<String> args);

ProcessResult _gh(List<String> args) => Process.runSync('gh', args, stdoutEncoding: utf8, stderrEncoding: utf8);

void _pause() => sleep(const Duration(seconds: 2));

/// The download addresses of a release's assets, or null when there is no such release.
List<String>? _assets(String tag, Gh gh) {
  final result = gh(['release', 'view', tag, '--json', 'assets', '--jq', '.assets[].url']);
  return result.exitCode == 0 ? const LineSplitter().convert('${result.stdout}') : null;
}

String _releaseOf(String name) {
  final month = RegExp(r'^(\d{4}-\d{2})-\d{2}-.*\.json$').firstMatch(name)?.group(1);
  return month == null ? 'ci-reports' : 'ci-data-$month';
}

/// The first of [base], `base-2`, … with room for [adding] more assets, made if it is not there.
/// Jobs run side by side: when another one made it first, `create` fails and the second look finds it.
String releaseWithRoom(String base, int adding, Gh gh, {void Function() pause = _pause}) {
  for (var n = 1; n <= 9; n++) {
    final tag = n == 1 ? base : '$base-$n';
    var assets = _assets(tag, gh);
    if (assets == null) {
      final made = gh([
        'release', 'create', tag, '--prerelease', '--latest=false', //
        '--title', 'CI data: $tag (not an app release)',
        '--notes', 'Test times and coverage kept by CI, see tool/ci_metrics.md. Nothing to install.',
      ]);
      for (var i = 0; i < 5 && (assets = _assets(tag, gh)) == null; i++) {
        pause();
      }
      if (assets == null) throw 'cannot make release $tag: ${'${made.stderr}'.trim().split('\n').first}';
    }
    if (assets.length + adding <= assetLimit) return tag;
  }
  throw 'every $base release is full';
}

/// Send each file of [folder] to its release. One line a release. Without `strict=1` a failure is a
/// warning and exit 0: keeping the numbers must never fail a build.
({String line, int code}) upload(Map<String, String> args, Map<String, String> env,
    {Gh gh = _gh, void Function() pause = _pause}) {
  final folder = Directory(args['folder']!), only = args['only'];
  if (only != null && env['GITHUB_REF'] != only) return (line: 'skip-not-$only upload', code: 0);
  final releases = <String, List<String>>{};
  if (folder.existsSync()) {
    for (final file in folder.listSync().whereType<File>()) {
      releases.putIfAbsent(_releaseOf(file.uri.pathSegments.last), () => []).add(file.path);
    }
  }
  if (releases.isEmpty) return (line: 'skip-nothing upload', code: 0);
  try {
    final lines = <String>[];
    for (final MapEntry(key: base, value: files) in releases.entries) {
      final tag = releaseWithRoom(base, files.length, gh, pause: pause);
      final result = gh(['release', 'upload', tag, ...files, '--clobber']);
      if (result.exitCode != 0) throw 'gh release upload $tag: ${'${result.stderr}'.trim().split('\n').first}';
      lines.add('uploaded ${files.length} to $tag');
    }
    return (line: lines.join('\n'), code: 0);
  } catch (e) {
    final strict = args['strict'] == '1';
    return (line: '::${strict ? 'error' : 'warning'}::upload failed: $e', code: strict ? 1 : 0);
  }
}

typedef Download = Future<List<int>> Function(Uri url);

/// A release asset of a public repository, by its public address. Not `gh release download`: that is
/// one API call a file, and a workflow's token has 1000 an hour, fewer than a year's runs.
Future<List<int>> _download(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
  try {
    final response = await (await client.getUrl(url)).close();
    if (response.statusCode != 200) throw 'download ${response.statusCode}: $url';
    return [await for (final chunk in response) ...chunk];
  } finally {
    client.close();
  }
}

/// Bring the run files of the months a report reads (its period and the one before) into [folder].
Future<({String line, int code})> fetch(Map<String, String> args, DateTime now,
    {Gh gh = _gh, Download download = _download}) async {
  final period = periodOf(args['period']!, now);
  String month(DateTime at) => at.toIso8601String().substring(0, 7);
  final first = month(period.previous), last = month(period.end.subtract(const Duration(days: 1)));
  final listed = gh(['release', 'list', '--limit', '1000', '--json', 'tagName', '--jq', '.[].tagName']);
  if (listed.exitCode != 0) return (line: '::error::fetch failed: cannot list releases', code: 1);
  final wanted = <Uri>[];
  for (final tag in const LineSplitter().convert('${listed.stdout}')) {
    final m = RegExp(r'^ci-data-(\d{4}-\d{2})(-\d+)?$').firstMatch(tag)?.group(1);
    if (m == null || m.compareTo(first) < 0 || m.compareTo(last) > 0) continue;
    final assets = _assets(tag, gh);
    if (assets == null) return (line: '::error::fetch failed: cannot read $tag', code: 1);
    wanted.addAll(assets.map(Uri.parse));
  }
  Directory(args['folder']!).createSync(recursive: true);
  Future<void> save(Uri url) async =>
      File('${args['folder']}/${url.pathSegments.last}').writeAsBytesSync(await download(url));
  for (var i = 0; i < wanted.length; i += 8) {
    await Future.wait(wanted.skip(i).take(8).map(save));
  }
  return (line: 'fetched ${wanted.length} runs', code: 0);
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

/// Read `<data>/**.json` and write `<out>/<period>-<label>*`.
String writeReport(Map<String, String> args, DateTime now) {
  final totals = Totals(periodOf(args['period']!, now));
  final folder = Directory(args['data']!);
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
  final base = '${args['out']}/${totals.period.kind}-${totals.period.label}';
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

Future<void> main(List<String> argv) async {
  final args = parseArgs(argv);
  final env = Platform.environment;
  try {
    final now = args['now'] == null ? DateTime.now() : DateTime.parse('${args['now']}T00:00:00Z');
    final result = switch (argv.firstOrNull) {
      'write' => (line: writeRun(args, env, now), code: 0),
      'upload' => upload(args, env),
      'fetch' => await fetch(args, now),
      'report' => (line: writeReport(args, now), code: 0),
      _ => throw ArgumentError('write, upload, fetch or report'),
    };
    stdout.writeln(result.line);
    exitCode = result.code;
  } catch (e) {
    stderr.writeln('ci_metrics ${argv.firstOrNull} failed: ${'$e'.split('\n').first}');
    exitCode = 1;
  }
}
