// The test time store (OpenSpec change ops-test-timings): tool/test.ps1 folds each run's JSON report
// into it, and `make test-times` asks it questions. Starts no tests. dart: libraries only, so
// `dart tool/test_times.dart` runs without a pub get.
//
//   dart tool/test_times.dart [show=files|cases|failed] [history=<file>] [filter=<text>] [n=10]
//   dart tool/test_times.dart record report=<json> [commit= workers= wall= partial=1 failfast=1 keep=1]
//
// store=<folder> on either one; the default is storeFolder() (tool/test.ps1 picks the same).
import 'dart:convert';
import 'dart:io';

/// Share of the newest run in an average.
const weight = 0.3;

/// Times of a file kept for `history=`.
const historySize = 50;

String storeFolder(Map<String, String> env) {
  final given = env['NVIMOS_TEST_TIMES'] ?? '';
  if (given.isNotEmpty) return given;
  final appData = env['APPDATA'] ?? '';
  if (appData.isNotEmpty) return '$appData/nvimos/test-times';
  final state = env['XDG_STATE_HOME'] ?? '';
  if (state.isNotEmpty) return '$state/nvimos/test-times';
  return '${env['HOME']}/.local/state/nvimos/test-times';
}

// {{{ one run's report

class SuiteRun {
  SuiteRun(this.file);
  final String file;
  int? loadStart, firstTest, end;
  final cases = <String, ({String result, int ms})>{};

  /// A failure that belongs to no case: the file did not load, or its setUpAll / tearDownAll failed.
  bool broken = false;
  int open = 0;

  bool get failed => broken || cases.values.any((c) => c.result == 'fail');
}

class Report {
  final suites = <SuiteRun>[];
  bool done = false, success = false;
  int lastTime = 0;

  int get tests => suites.fold(0, (n, s) => n + s.cases.values.where((c) => c.result != 'skip').length);
}

/// A suite's path as stored: from [root], with forward slashes, so every worktree shares a record.
String relativePath(String path, String root) {
  final p = path.replaceAll('\\', '/');
  final r = '${root.replaceAll('\\', '/').replaceFirst(RegExp(r'/$'), '')}/';
  final under = Platform.isWindows ? p.toLowerCase().startsWith(r.toLowerCase()) : p.startsWith(r);
  return under ? p.substring(r.length) : p;
}

/// Read the events of Flutter's JSON reporter. A killed run leaves a cut line: it is passed over.
Report parseReport(Iterable<String> lines, String root) {
  final report = Report();
  final suites = <int, SuiteRun>{};
  final tests = <int, ({SuiteRun suite, String name, int start})>{};
  for (final line in lines) {
    final Object? e;
    try {
      e = jsonDecode(line);
    } on FormatException {
      continue;
    }
    if (e is! Map<String, dynamic>) continue;
    final time = e['time'] as int? ?? 0;
    if (time > report.lastTime) report.lastTime = time;
    switch (e['type']) {
      case 'suite':
        final suite = SuiteRun(relativePath(e['suite']['path'] as String, root));
        suites[e['suite']['id'] as int] = suite;
        report.suites.add(suite);
      case 'testStart':
        final t = e['test'] as Map<String, dynamic>;
        final suite = suites[t['suiteID']];
        if (suite == null) continue;
        final name = t['name'] as String;
        tests[t['id'] as int] = (suite: suite, name: name, start: time);
        suite.open++;
        if (_isLoading(name)) {
          suite.loadStart = time;
        } else if (!_isHook(name)) {
          suite.firstTest ??= time;
        }
      case 'testDone':
        final t = tests.remove(e['testID']);
        if (t != null) _finish(t.suite, t.name, time - t.start, e, time);
      case 'done':
        report.done = true;
        report.success = e['success'] == true;
    }
  }
  return report;
}

bool _isLoading(String name) => name.startsWith('loading ');

bool _isHook(String name) => name.endsWith('(setUpAll)') || name.endsWith('(tearDownAll)');

void _finish(SuiteRun suite, String name, int ms, Map<String, dynamic> e, int time) {
  suite.open--;
  suite.end = time;
  final passed = e['result'] == 'success';
  if (_isLoading(name) || _isHook(name)) {
    if (!passed) suite.broken = true;
    return;
  }
  final result = e['skipped'] == true ? 'skip' : (passed ? 'pass' : 'fail');
  suite.cases[name] = (result: result, ms: ms);
}

// }}}
// {{{ folding

/// Add one time to a record's runs, last and weighted average.
void addTime(Map<String, dynamic> record, int ms, {String last = 'last', String avg = 'avg'}) {
  final runs = record['runs'] as int? ?? 0;
  record[last] = ms;
  record[avg] = runs == 0 ? ms : ((1 - weight) * (record[avg] as num) + weight * ms).round();
}

/// Fold a run into the store's `files`. What did not run stays as it was.
///
/// [partial]: only some of a file's cases were asked for, so its own time says nothing. A file's
/// time also needs a run that reached its end (`done`), and with fail-fast, one that passed.
void foldRun(
  Map<String, dynamic> store,
  Report report, {
  required String at,
  String commit = '',
  int? workers,
  bool partial = false,
  bool failFast = false,
}) {
  final files = store.putIfAbsent('files', () => <String, dynamic>{}) as Map<String, dynamic>;
  final whole = report.done && !partial && !(failFast && !report.success);
  for (final suite in report.suites) {
    if (suite.cases.isEmpty && !suite.broken) continue;
    final file = files.putIfAbsent(suite.file, () => <String, dynamic>{'runs': 0}) as Map<String, dynamic>;
    final cases = file.putIfAbsent('cases', () => <String, dynamic>{}) as Map<String, dynamic>;
    suite.cases.forEach((name, c) => _foldCase(cases, name, c, at));
    if (suite.broken) {
      file['broken'] = at;
    } else if (whole && suite.open == 0) {
      file.remove('broken');
      cases.removeWhere((name, _) => !suite.cases.containsKey(name)); // renamed or removed
      _foldFile(file, suite, at: at, commit: commit, workers: workers);
    }
  }
}

void _foldCase(Map<String, dynamic> cases, String name, ({String result, int ms}) c, String at) {
  if (c.result == 'skip') {
    // no time, and a case never seen to run gets no record
    (cases[name] as Map<String, dynamic>?)?.addAll({'result': 'skip', 'at': at});
    return;
  }
  final record = cases.putIfAbsent(name, () => <String, dynamic>{'runs': 0}) as Map<String, dynamic>;
  addTime(record, c.ms);
  record.addAll({'runs': (record['runs'] as int) + 1, 'result': c.result, 'at': at});
}

void _foldFile(Map<String, dynamic> file, SuiteRun suite, {required String at, required String commit, int? workers}) {
  final ran = suite.cases.values.where((c) => c.result != 'skip').length;
  final start = suite.loadStart, first = suite.firstTest, end = suite.end;
  if (ran == 0 || start == null || first == null || end == null) return;
  final ms = end - start, load = first - start;
  final result = suite.failed ? 'fail' : 'pass';
  addTime(file, ms);
  addTime(file, load, last: 'load', avg: 'loadAvg');
  file.addAll({'runs': (file['runs'] as int) + 1, 'result': result, 'at': at});
  final history = file.putIfAbsent('history', () => <dynamic>[]) as List<dynamic>;
  history.add({'at': at, 'ms': ms, 'load': load, 'tests': ran, 'workers': workers, 'commit': commit, 'result': result});
  if (history.length > historySize) history.removeRange(0, history.length - historySize);
}

// }}}
// {{{ the store on disk

Map<String, dynamic> loadStore(String folder) {
  final file = File('$folder/store.json');
  if (!file.existsSync()) return <String, dynamic>{};
  try {
    return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  } catch (_) {
    file.renameSync('$folder/store.json.bad'); // kept aside; the times start over
    return <String, dynamic>{};
  }
}

/// Written beside and renamed over, so a reader never sees half a file. Windows refuses the rename
/// while someone reads the old one: try again for a moment.
void saveStore(String folder, Map<String, dynamic> store) {
  final next = File('$folder/store.json.tmp')..writeAsStringSync(jsonEncode(store), flush: true);
  for (var i = 0; ; i++) {
    try {
      next.renameSync('$folder/store.json');
      return;
    } on FileSystemException {
      if (i == 40) rethrow;
      sleep(const Duration(milliseconds: 50));
    }
  }
}

/// Run [body] while no other run writes the store (worktrees test side by side). Gives up after
/// [patience] rather than hold up the test run.
T withLock<T>(String folder, T Function() body, {Duration patience = const Duration(seconds: 20)}) {
  Directory(folder).createSync(recursive: true);
  final lock = File('$folder/store.lock').openSync(mode: FileMode.append);
  try {
    final waited = Stopwatch()..start();
    while (true) {
      try {
        lock.lockSync(FileLock.exclusive);
        break;
      } on FileSystemException {
        if (waited.elapsed > patience) rethrow;
        sleep(const Duration(milliseconds: 50));
      }
    }
    return body();
  } finally {
    lock.closeSync(); // also unlocks
  }
}

/// Fold the report file [path] into the store in [folder] and add the run's line to runs.tsv. The
/// report is deleted unless [keep]; one that is gone was folded by another run.
void record(
  String folder,
  String path, {
  String root = '.',
  String commit = '',
  int? workers,
  int? wall,
  bool partial = false,
  bool failFast = false,
  bool keep = false,
  DateTime? now,
}) {
  withLock(folder, () {
    final file = File(path);
    if (!file.existsSync()) return;
    // not readAsLines: a killed run can stop in the middle of a character
    final text = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
    final report = parseReport(const LineSplitter().convert(text), root);
    if (report.suites.isNotEmpty) {
      final when = now ?? file.lastModifiedSync();
      final store = loadStore(folder);
      foldRun(store, report,
          at: when.toUtc().toIso8601String(),
          commit: commit,
          workers: workers,
          partial: partial,
          failFast: failFast);
      saveStore(folder, store);
      _addRunLine(folder, [_stamp(when), commit, Platform.localHostname, workers, report.tests, wall ?? report.lastTime]);
    }
    if (!keep) file.deleteSync();
  });
}

void _addRunLine(String folder, List<Object?> values) {
  final runs = File('$folder/runs.tsv');
  final head = runs.existsSync() ? '' : 'date\tcommit\tmachine\tworkers\ttests\twall-ms\n';
  runs.writeAsStringSync('$head${values.map((v) => v ?? '').join('\t')}\n', mode: FileMode.append, flush: true);
}

// }}}
// {{{ questions

String shortName(String file) => file.replaceFirst(RegExp(r'^test/'), '').replaceFirst(RegExp(r'\.dart$'), '');

String _stamp(DateTime at) => at.toLocal().toIso8601String().substring(0, 16).replaceFirst('T', ' ');

String age(String at, DateTime now) {
  final d = now.difference(DateTime.parse(at));
  if (d.inDays > 0) return '${d.inDays}d';
  if (d.inHours > 0) return '${d.inHours}h';
  return '${d.inMinutes}m';
}

String _seconds(Object? ms) => ms == null ? '' : ((ms as num) / 1000).toStringAsFixed(2);

/// Columns as wide as their longest value; those named in [left] line up left, the rest right. The
/// column names come last, under the rows, next to the slowest ones.
List<String> table(List<String> head, List<List<String>> rows, {Set<String> left = const {}}) {
  if (rows.isEmpty) return const [];
  final all = [...rows, head];
  final widths = [for (var i = 0; i < head.length; i++) all.map((r) => r[i].length).reduce((a, b) => a > b ? a : b)];
  return [
    for (final r in all)
      [
        for (var i = 0; i < head.length; i++)
          left.contains(head[i]) ? r[i].padRight(widths[i]) : r[i].padLeft(widths[i]),
      ].join('  ').trimRight(),
  ];
}

Map<String, dynamic> _files(Map<String, dynamic> store) => store['files'] as Map<String, dynamic>? ?? const {};

bool _matches(String text, String filter) => text.toLowerCase().contains(filter.toLowerCase());

/// The [n] last of [rows] (all of them for 0): sorted ascending, those are the slowest or newest.
List<T> _tail<T>(List<T> rows, int n) => n > 0 && rows.length > n ? rows.sublist(rows.length - n) : rows;

List<String> slowFiles(Map<String, dynamic> store, DateTime now, {String filter = '', int n = 10}) {
  final found = [
    for (final f in _files(store).entries)
      if ((f.value['runs'] as int) > 0 && _matches(shortName(f.key), filter)) f,
  ]..sort((a, b) => (a.value['avg'] as num).compareTo(b.value['avg'] as num));
  return table(['avg-s', 'last-s', 'load-s', 'runs', 'age', 'file'], [
    for (final f in _tail(found, n))
      [
        _seconds(f.value['avg']),
        _seconds(f.value['last']),
        _seconds(f.value['load']),
        '${f.value['runs']}',
        age(f.value['at'] as String, now),
        shortName(f.key),
      ],
  ], left: {'file'});
}

Iterable<({String file, String name, Map<String, dynamic> record})> _cases(Map<String, dynamic> store) sync* {
  for (final f in _files(store).entries) {
    final cases = f.value['cases'] as Map<String, dynamic>? ?? const {};
    for (final c in cases.entries) {
      yield (file: shortName(f.key), name: c.key, record: c.value as Map<String, dynamic>);
    }
  }
}

List<String> slowCases(Map<String, dynamic> store, DateTime now, {String filter = '', int n = 10}) {
  final found = [
    for (final c in _cases(store))
      if (_matches('${c.file} ${c.name}', filter)) c,
  ]..sort((a, b) => (a.record['avg'] as num).compareTo(b.record['avg'] as num));
  return table(['avg-s', 'last-s', 'runs', 'age', 'result', 'file', 'case'], [
    for (final c in _tail(found, n))
      [
        _seconds(c.record['avg']),
        _seconds(c.record['last']),
        '${c.record['runs']}',
        age(c.record['at'] as String, now),
        c.record['result'] as String,
        c.file,
        c.name,
      ],
  ], left: {'result', 'file', 'case'});
}

/// Everything whose last result was a failure, newest last; `(file)` for one that did not load.
List<String> failures(Map<String, dynamic> store, DateTime now, {String filter = ''}) {
  final found = [
    for (final c in _cases(store))
      if (c.record['result'] == 'fail') (at: c.record['at'] as String, file: c.file, name: c.name),
    for (final f in _files(store).entries)
      if (f.value['broken'] != null) (at: f.value['broken'] as String, file: shortName(f.key), name: '(file)'),
  ]..sort((a, b) => a.at.compareTo(b.at));
  return table(['age', 'file', 'case'], [
    for (final f in found)
      if (_matches('${f.file} ${f.name}', filter)) [age(f.at, now), f.file, f.name],
  ], left: {'file', 'case'});
}

/// A file's times over its last [n] whole runs, oldest first. [name] is the file's short name, or a
/// part of it when none is called that.
List<String> history(Map<String, dynamic> store, String name, {int n = 10}) {
  final wanted = shortName(name.replaceAll('\\', '/'));
  final files = _files(store).entries.toList();
  var found = files.where((f) => shortName(f.key) == wanted).toList();
  if (found.isEmpty) found = files.where((f) => _matches(shortName(f.key), wanted)).toList();
  return table(['date', 's', 'load-s', 'tests', 'workers', 'commit', 'result', 'file'], [
    for (final f in found)
      for (final h in _tail(f.value['history'] as List<dynamic>? ?? const [], n))
        [
          _stamp(DateTime.parse(h['at'] as String)),
          _seconds(h['ms']),
          _seconds(h['load']),
          '${h['tests']}',
          '${h['workers'] ?? ''}',
          h['commit'] as String,
          h['result'] as String,
          shortName(f.key),
        ],
  ], left: {'date', 'commit', 'result', 'file'});
}

// }}}

List<String> answer(String folder, Map<String, String> args, DateTime now) {
  final store = loadStore(folder);
  final filter = args['filter'] ?? '';
  final n = int.parse(args['n'] ?? '10');
  if (args['history'] != null) return history(store, args['history']!, n: n);
  return switch (args['show'] ?? 'files') {
    'files' => slowFiles(store, now, filter: filter, n: n),
    'cases' => slowCases(store, now, filter: filter, n: n),
    'failed' => failures(store, now, filter: filter),
    final other => throw ArgumentError('show=$other (files, cases, failed)'),
  };
}

/// `key=value` arguments; an empty value counts as not given (make passes them all).
Map<String, String> parseArgs(List<String> args) => {
  for (final a in args)
    if (a.indexOf('=') case final i when i > 0 && i < a.length - 1) a.substring(0, i): a.substring(i + 1),
};

/// Record one interactive case's time into the same store (different synthetic file).
void recordInteractive(String folder, {required String caseName, required int ms, String result = 'pass'}) {
  withLock(folder, () {
    final store = loadStore(folder);
    final files = store.putIfAbsent('files', () => <String, dynamic>{}) as Map<String, dynamic>;
    final file = files.putIfAbsent('interactive/$caseName', () => <String, dynamic>{'runs': 0}) as Map<String, dynamic>;
    final cases = file.putIfAbsent('cases', () => <String, dynamic>{}) as Map<String, dynamic>;
    final record = cases.putIfAbsent(caseName, () => <String, dynamic>{'runs': 0}) as Map<String, dynamic>;
    addTime(record, ms);
    record.addAll({'runs': (record['runs'] as int) + 1, 'result': result, 'at': DateTime.now().toUtc().toIso8601String()});
    // file-level time too
    addTime(file, ms);
    file.addAll({'runs': (file['runs'] as int) + 1, 'result': result, 'at': DateTime.now().toUtc().toIso8601String()});
    saveStore(folder, store);
  });
}

void main(List<String> argv) {
  final args = parseArgs(argv);
  final folder = args['store'] ?? storeFolder(Platform.environment);
  try {
    if (argv.firstOrNull == 'record-interactive') {
      recordInteractive(folder, caseName: args['case']!, ms: int.parse(args['ms']!), result: args['result'] ?? 'pass');
      return;
    }
    if (argv.firstOrNull == 'record') {
      record(
        folder,
        args['report']!,
        root: Directory.current.path,
        commit: args['commit'] ?? '',
        workers: int.tryParse(args['workers'] ?? ''),
        wall: int.tryParse(args['wall'] ?? ''),
        partial: args['partial'] == '1',
        failFast: args['failfast'] == '1',
        keep: args['keep'] == '1',
      );
      return;
    }
    final lines = answer(folder, args, DateTime.now());
    stdout.writeln(lines.isEmpty ? 'nothing recorded for that in $folder' : lines.join('\n'));
  } catch (e) {
    stderr.writeln('$e'.split('\n').first);
    exitCode = 1;
  }
}
