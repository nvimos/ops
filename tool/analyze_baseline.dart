import 'dart:io';

/// Runs `flutter analyze --no-fatal-infos` and checks its infos against a shrink-only baseline:
/// warnings and errors always fail, a new info fails, and a baseline entry whose info is gone fails
/// until it is removed. The baseline is `tool/analyze_baseline.txt` by default.
///
/// Usage: dart tool/analyze_baseline.dart [--flutter <flutter>] [--baseline <path>]
const defaultBaseline = 'tool/analyze_baseline.txt';

class AnalyzerIssue {
  const AnalyzerIssue({
    required this.severity,
    required this.message,
    required this.path,
    required this.line,
    required this.column,
    required this.code,
  });

  final String severity, message, path, code;
  final int line, column;

  bool get isInfo => severity == 'info';

  /// The portable baseline key: relative path with forward slashes, position and lint code.
  String get key => '$path:$line:$column $code';
}

final _ansi = RegExp(r'\x1B\[[0-9;]*m');
final _issueLine = RegExp(r'^\s*(info|warning|error) - (.+) - (.+):(\d+):(\d+) - ([A-Za-z0-9_]+)\s*$');

List<AnalyzerIssue> parseAnalyzerOutput(String output) {
  final issues = <AnalyzerIssue>[];
  for (final raw in output.split(RegExp(r'\r?\n'))) {
    final line = raw.replaceAll(_ansi, '');
    final m = _issueLine.firstMatch(line);
    if (m == null) continue;
    final path = m[3]!.replaceAll('\\', '/').replaceFirst(RegExp(r'^\./'), '');
    issues.add(AnalyzerIssue(
      severity: m[1]!,
      message: m[2]!,
      path: path,
      line: int.parse(m[4]!),
      column: int.parse(m[5]!),
      code: m[6]!,
    ));
  }
  return issues;
}

class BaselineDiff {
  const BaselineDiff({required this.fatal, required this.newInfos, required this.gone});

  final List<AnalyzerIssue> fatal;
  final List<String> newInfos;
  final List<String> gone;

  bool get ok => fatal.isEmpty && newInfos.isEmpty && gone.isEmpty;
}

Iterable<String> _baselineKeys(Iterable<String> lines) sync* {
  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    yield line;
  }
}

BaselineDiff checkAgainstBaseline({required List<AnalyzerIssue> issues, required Iterable<String> baseline}) {
  final fatal = [for (final i in issues) if (!i.isInfo) i]..sort((a, b) => a.key.compareTo(b.key));
  final current = {for (final i in issues) if (i.isInfo) i.key};
  final accepted = _baselineKeys(baseline).toSet();
  return BaselineDiff(
    fatal: fatal,
    newInfos: current.difference(accepted).toList()..sort(),
    gone: accepted.difference(current).toList()..sort(),
  );
}

Future<void> main(List<String> args) async {
  var flutter = Platform.environment['FLUTTER'] ?? 'flutter';
  var baselineArg = defaultBaseline;
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--flutter' && i + 1 < args.length) {
      flutter = args[++i];
    } else if (arg.startsWith('--flutter=')) {
      flutter = arg.substring('--flutter='.length);
    } else if (arg == '--baseline' && i + 1 < args.length) {
      baselineArg = args[++i];
    } else if (arg.startsWith('--baseline=')) {
      baselineArg = arg.substring('--baseline='.length);
    } else {
      stderr.writeln('usage: dart tool/analyze_baseline.dart [--flutter <flutter>] [--baseline <path>]');
      exitCode = 1;
      return;
    }
  }

  final root = File.fromUri(Platform.script).parent.parent;
  final baselineFile = Uri.file(baselineArg).isAbsolute
      ? File(baselineArg)
      : File('${root.path}${Platform.pathSeparator}${baselineArg.replaceAll('/', Platform.pathSeparator)}');
  if (!baselineFile.existsSync()) {
    stderr.writeln('analyze baseline not found: ${baselineFile.path}');
    exitCode = 1;
    return;
  }

  final result = await Process.run(
    flutter,
    ['analyze', '--no-fatal-infos'],
    workingDirectory: root.path,
    runInShell: Platform.isWindows,
  );
  final output = '${result.stdout}${result.stderr}';
  final issues = parseAnalyzerOutput(output);
  final diff = checkAgainstBaseline(issues: issues, baseline: baselineFile.readAsLinesSync());

  if (diff.ok && result.exitCode == 0) {
    final count = issues.where((i) => i.isInfo).length;
    stdout.writeln('analyze: $count accepted info(s); no new or gone entries in $baselineArg');
    return;
  }

  final out = StringBuffer();
  if (diff.fatal.isNotEmpty) {
    out.writeln('Analyzer errors and warnings fail:');
    for (final i in diff.fatal) {
      out.writeln('  ${i.severity} - ${i.message} - ${i.path}:${i.line}:${i.column} - ${i.code}');
    }
  }
  if (diff.newInfos.isNotEmpty) {
    out.writeln('New analyzer info(s) not in $baselineArg (fix them; the baseline only shrinks):');
    for (final key in diff.newInfos) {
      out.writeln('  $key');
    }
  }
  if (diff.gone.isNotEmpty) {
    out.writeln('Analyzer info(s) no longer reported; remove them from $baselineArg:');
    for (final key in diff.gone) {
      out.writeln('  $key');
    }
  }
  if (out.isEmpty) out.writeln('flutter analyze failed (exit ${result.exitCode}):\n$output');
  stderr.write(out);
  exitCode = 1;
}
