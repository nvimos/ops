// Snapshots a repository's file list into the snappy checks' second fixture, with every name made up.
//
//   dart run tool/files_fixture.dart <repo> [out]
//
// Reads only `git status --porcelain=v1 -z -uall` and `git ls-files -z`: which paths are tracked, and
// the status letters of each changed, staged, deleted, conflicted or untracked one. No file is read.
//
// The file modes (Changes, Add and Ignore, Pull request) slow down with the number of rows, the depth
// and width of the folders and the mix of sections, not with what the names say. So the shape stays
// and the names go: every folder and file name is replaced by random letters of about its length,
// the same name under the same parent gets the same replacement (folders still share their
// prefixes), a leading dot stays, and so does a short, common extension (`.md`, `.json`); any other
// extension is made up too. The seed is fixed, so a refresh of the same list gives the same names.
// The fixture says nothing about where it came from.
//
// Writes one plain JSON (default test/fixtures/files_snappy.json), indented by one space;
// test/support/snappy_files.dart turns it into a throwaway repository.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// Extensions kept as they are: common, short, and saying nothing about the owner.
const _keep = {
  'md', 'txt', 'json', 'yml', 'yaml', 'toml', 'ini', 'cfg', 'conf', 'log', 'lua', 'dart', 'py', 'js',
  'ts', 'sh', 'ps1', 'bat', 'cmd', 'xml', 'html', 'css', 'png', 'jpg', 'gif', 'svg', 'pdf', 'zip', 'lnk',
  'exe', 'dll', 'db', 'csv', 'tmp', 'bak', 'vim', 'go', 'rs', 'c', 'h', 'cpp', 'java', 'kt', 'rb', 'url',
};

const _letters = 'abcdefghijklmnopqrstuvwxyz';

class _Names {
  final _rand = Random(252);
  final _map = <String, String>{}; // original parent/name -> made-up name
  final _used = <String, Set<String>>{}; // made-up parent -> names taken in it

  String _word(int length) => List.generate(max(2, min(length, 24)), (_) => _letters[_rand.nextInt(26)]).join();

  /// The made-up name of [name] under the made-up [parent] (original key [key]).
  String name(String key, String parent, String name, {required bool file}) {
    final known = _map[key];
    if (known != null) return known;
    final dot = name.startsWith('.') ? '.' : '';
    final bare = name.substring(dot.length);
    final cut = file ? bare.lastIndexOf('.') : -1;
    final ext = cut > 0 ? bare.substring(cut + 1) : '';
    final stem = cut > 0 ? bare.substring(0, cut) : bare;
    final tail = ext.isEmpty ? '' : '.${_keep.contains(ext.toLowerCase()) ? ext.toLowerCase() : _word(ext.length)}';
    final taken = _used.putIfAbsent(parent, () => {});
    String made;
    do {
      made = '$dot${_word(stem.length)}$tail';
    } while (!taken.add(made.toLowerCase()));
    return _map[key] = made;
  }

  /// [path] with every part made up; the folders it shares with other paths map the same way.
  String path(String path) {
    final parts = path.split('/');
    final out = <String>[];
    for (var i = 0; i < parts.length; i++) {
      final key = parts.sublist(0, i + 1).join('/');
      out.add(name(key, out.join('/'), parts[i], file: i == parts.length - 1));
    }
    return out.join('/');
  }
}

Future<List<String>> _gitZ(String repo, List<String> args) async {
  final r = await Process.run('git', ['-c', 'core.fsmonitor=false', ...args], workingDirectory: repo);
  if (r.exitCode != 0) throw Exception('git ${args.join(' ')}: ${r.stderr}');
  return (r.stdout as String).split('\u0000').where((s) => s.isNotEmpty).toList();
}

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: dart run tool/files_fixture.dart <repo> [out]');
    exit(2);
  }
  final repo = args[0];
  final out = File(args.length > 1 ? args[1] : 'test/fixtures/files_snappy.json');
  final names = _Names();
  final tracked = [for (final p in (await _gitZ(repo, ['ls-files', '-z'])) ..sort()) names.path(p)];
  final entries = await _gitZ(repo, ['status', '--porcelain=v1', '-z', '-uall']);
  final rows = <Map<String, String>>[];
  for (var i = 0; i < entries.length; i++) {
    final e = entries[i];
    final xy = e.substring(0, 2);
    final row = {'xy': xy, 'path': names.path(e.substring(3))};
    // a rename or a copy: the old name follows as an entry of its own
    if (xy.contains('R') || xy.contains('C')) row['orig'] = names.path(entries[++i]);
    rows.add(row);
  }
  final counts = <String, int>{};
  for (final r in rows) {
    counts.update(r['xy']!, (n) => n + 1, ifAbsent: () => 1);
  }
  final blob = {
    'captured': DateTime.now().toUtc().toIso8601String(),
    'tracked': tracked,
    'rows': rows,
  };
  await out.parent.create(recursive: true);
  await out.writeAsString('${const JsonEncoder.withIndent(' ').convert(blob)}\n');
  stdout.writeln('  wrote ${out.path}');
  stdout.writeln('tracked ${tracked.length}');
  stdout.writeln('   rows ${rows.length}');
  for (final MapEntry(:key, :value) in (counts.entries.toList()..sort((a, b) => b.value - a.value))) {
    stdout.writeln('     ${key.replaceAll(' ', '.')} $value');
  }
}
