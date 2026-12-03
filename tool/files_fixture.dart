// Snapshots a repository's file list, with names and text, into the snappy checks' second fixture.
//
//   dart run tool/files_fixture.dart <repo> [out] [--rules <file>]
//
// Reads `git status --porcelain=v1 -z -uall`, `git ls-files -z` and the files themselves: which
// paths are tracked, the status letters of each changed, staged, deleted, conflicted or untracked
// one, and the text of each version (HEAD, index, working tree) a row has.
//
// The repository is the user's own (their home folder), so a rules file says what may go in; it
// lives outside every repository (default `%APPDATA%/nvimos/files-fixture.rules`) because its
// names are the private part. One rule per line:
//
//   drop <path>    not in the fixture at all; a folder ends in `/`
//   names <path>   the path stays, the text doesn't (the unpacker writes filler)
//
// Everything else keeps its name; its text goes in only when it is a text file of at most 64 KB
// with no secret-like string (a private key, an ssh public key, a token of a known shape, an
// assignment to a password, secret, token or API key — including a short or punctuation-heavy
// value — a netrc `password <value>` line, an email address). A file the check stops is listed, so
// the run says what it left out. Without a rules file the tool refuses to run.
//
// Writes one plain JSON (default test/fixtures/files_snappy.json), indented by one space;
// test/support/snappy_files.dart turns it into a throwaway repository.
import 'dart:convert';
import 'dart:io';

const _maxText = 64 * 1024;

final _secret = RegExp(
  r'BEGIN [A-Z ]*PRIVATE KEY|ssh-(rsa|ed25519|dss|ecdsa)[^ ]* AAAA|ghp_[A-Za-z0-9]{20,}|github_pat_|'
  r'\bsk-[A-Za-z0-9_-]{20,}|xox[bpas]-|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{30,}|eyJ[A-Za-z0-9_-]{20,}\.eyJ|'
  r'''\b(api[_-]?key|apikey|secret|token|passw(or)?d|passphrase)\b["' ]*[:=]["' ]*[^\s"']{4,}|'''
  r'^[ \t]*(?:password|passwd|passphrase)[ \t]+\S+[ \t]*$|'
  r'[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[a-z]{2,}',
  caseSensitive: false,
  multiLine: true,
);

/// The rules file: [drop] and [names] path prefixes.
class _Rules {
  _Rules(String text) {
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final cut = line.indexOf(' ');
      final (verb, path) = cut < 0 ? (line, '') : (line.substring(0, cut), line.substring(cut + 1).trim());
      switch (verb) {
        case 'drop':
          drop.add(path);
        case 'names':
          names.add(path);
        default:
          throw FormatException('unknown rule: $raw');
      }
    }
  }

  final drop = <String>[], names = <String>[];

  static bool _under(String path, String rule) =>
      rule.endsWith('/') ? path.startsWith(rule) || '$path/' == rule : path == rule;

  bool dropped(String path) => drop.any((r) => _under(path, r));
  bool namesOnly(String path) => names.any((r) => _under(path, r));
}

Future<List<String>> _gitZ(String repo, List<String> args) async {
  final r = await Process.run('git', ['-c', 'core.fsmonitor=false', ...args], workingDirectory: repo);
  if (r.exitCode != 0) throw Exception('git ${args.join(' ')}: ${r.stderr}');
  return (r.stdout as String).split('\u0000').where((s) => s.isNotEmpty).toList();
}

/// The bytes of a blob (`HEAD:path`, `:path`), or null when git has none.
Future<List<int>?> _blob(String repo, String spec) async {
  final r = await Process.run('git', ['-c', 'core.fsmonitor=false', 'cat-file', 'blob', spec],
      workingDirectory: repo, stdoutEncoding: null);
  return r.exitCode == 0 ? r.stdout as List<int> : null;
}

List<int>? _file(String repo, String path) {
  final f = File('$repo/$path');
  try {
    return f.lengthSync() > _maxText ? null : f.readAsBytesSync();
  } on FileSystemException {
    return null;
  }
}

/// [bytes] as text when they may go in, else null; [why] collects the reason for a stop.
String? _text(List<int>? bytes, void Function(String why) stopped) {
  if (bytes == null || bytes.length > _maxText) return null;
  if (bytes.contains(0)) return null; // binary
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    return null;
  }
  if (_secret.hasMatch(text)) {
    stopped('secret-like');
    return null;
  }
  return text;
}

Future<void> main(List<String> argv) async {
  final args = [...argv];
  final at = args.indexOf('--rules');
  String? rulesPath;
  if (at >= 0) {
    rulesPath = args[at + 1];
    args.removeRange(at, at + 2);
  }
  if (args.isEmpty) {
    stderr.writeln('usage: dart run tool/files_fixture.dart <repo> [out] [--rules <file>]');
    exit(2);
  }
  rulesPath ??= '${Platform.environment['APPDATA'] ?? Platform.environment['HOME'] ?? '.'}/nvimos/files-fixture.rules';
  final rulesFile = File(rulesPath);
  if (!rulesFile.existsSync()) {
    stderr.writeln('no rules file at $rulesPath: say what may go in first (see the comment at the top of this tool)');
    exit(2);
  }
  final rules = _Rules(rulesFile.readAsStringSync());
  final repo = args[0];
  final out = File(args.length > 1 ? args[1] : 'test/fixtures/files_snappy.json');

  final tracked = [for (final p in (await _gitZ(repo, ['ls-files', '-z'])..sort())) if (!rules.dropped(p)) p];
  final entries = await _gitZ(repo, ['status', '--porcelain=v1', '-z', '-uall']);
  final rows = <Map<String, String>>[];
  for (var i = 0; i < entries.length; i++) {
    final e = entries[i];
    final xy = e.substring(0, 2);
    final row = {'xy': xy, 'path': e.substring(3)};
    // a rename or a copy: the old name follows as an entry of its own
    if (xy.contains('R') || xy.contains('C')) row['orig'] = entries[++i];
    if (!rules.dropped(row['path']!)) rows.add(row);
  }

  // The text of each version a path shows: HEAD for tracked files, the index for staged rows, the
  // working tree for changed and untracked ones.
  final contents = <String, Map<String, String>>{};
  final stops = <String, String>{};
  var bytes = 0;
  Future<void> take(String path, String version, Future<List<int>?> Function() read) async {
    if (rules.namesOnly(path) || stops.containsKey(path)) return;
    final text = _text(await read(), (why) => stops[path] = why);
    if (text == null) return;
    contents.putIfAbsent(path, () => {})[version] = text;
    bytes += text.length;
  }

  for (final p in tracked) {
    await take(p, 'head', () => _blob(repo, 'HEAD:$p'));
  }
  for (final r in rows) {
    final p = r['path']!, x = r['xy']![0], y = r['xy']![1];
    if (x != ' ' && x != '?' && x != 'D') await take(p, 'index', () => _blob(repo, ':$p'));
    if (y != ' ' && y != 'D') await take(p, 'work', () async => _file(repo, p));
  }
  // a path the check stopped in one version keeps no text in any
  for (final p in stops.keys) {
    contents.remove(p);
  }

  final counts = <String, int>{};
  for (final r in rows) {
    counts.update(r['xy']!, (n) => n + 1, ifAbsent: () => 1);
  }
  final blob = {
    'captured': DateTime.now().toUtc().toIso8601String(),
    'tracked': tracked,
    'rows': rows,
    'contents': contents,
  };
  await out.parent.create(recursive: true);
  await out.writeAsString('${const JsonEncoder.withIndent(' ').convert(blob)}\n');
  stdout.writeln('   wrote ${out.path}');
  stdout.writeln(' tracked ${tracked.length}');
  stdout.writeln('    rows ${rows.length}');
  for (final MapEntry(:key, :value) in (counts.entries.toList()..sort((a, b) => b.value - a.value))) {
    stdout.writeln('      ${key.replaceAll(' ', '.')} $value');
  }
  stdout.writeln('    text ${contents.length} paths, ${(bytes / 1024).round()} KB');
  for (final MapEntry(:key, :value) in stops.entries) {
    stdout.writeln(' stopped $key ($value)');
  }
}
