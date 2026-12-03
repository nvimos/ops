// Shared load + unpack for test/fixtures/files_snappy.json (snappy checks and make show-files).
// No Flutter test deps: safe for `dart run tool/…`.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

/// The file modes' snappy fixture: path list, status rows, and optional real text per version.
class FilesSnappyFixture {
  FilesSnappyFixture._(this.tracked, this.rows, this.contents, {this.captured});

  final List<String> tracked;
  final List<({String xy, String path})> rows;
  final Map<String, Map<String, String>> contents;
  final String? captured;

  static const defaultPath = 'test/fixtures/files_snappy.json';
  static const prBranch = 'feature';
  static const prCommits = 30;

  static FilesSnappyFixture load([String path = defaultPath]) {
    final j = jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
    return FilesSnappyFixture._(
      (j['tracked'] as List).cast<String>(),
      [
        for (final r in (j['rows'] as List).cast<Map<String, Object?>>())
          (xy: r['xy'] as String, path: r['path'] as String),
      ],
      {
        for (final MapEntry(:key, :value) in ((j['contents'] as Map?) ?? const {}).entries)
          key as String: (value as Map).cast<String, String>(),
      },
      captured: j['captured'] as String?,
    );
  }

  /// Real text of [path] at [version] (`head`, `index`, `work`), else filler.
  String real(String path, String version, int fallback) => contents[path]?[version] ?? text(path, fallback);

  /// Filler body when the fixture has no text for a path/version.
  static String text(String path, [int version = 0]) {
    final n = 12 + path.length % 30;
    return [
      for (var i = 0; i < n; i++)
        version > 0 && i % 4 == 1 ? 'line $i of $path, version $version' : 'line $i of $path',
      '',
    ].join('\n');
  }

  Future<String> _git(Directory d, List<String> args) async {
    final r = await Process.run(
      'git',
      [
        '-c',
        'core.fsmonitor=false',
        '-c',
        'user.name=Testies Cohones',
        '-c',
        'user.email=testies@example.com',
        '-c',
        'core.autocrlf=false',
        ...args,
      ],
      workingDirectory: d.path,
    );
    if (r.exitCode != 0) throw Exception('git ${args.join(' ')}: ${r.stderr}');
    return '${r.stdout}';
  }

  static Future<void> _paths(Directory d, List<String> args, List<String> paths) async {
    if (paths.isEmpty) return;
    final p = await Process.start(
      'git',
      ['-c', 'core.fsmonitor=false', ...args, '--pathspec-from-file=-', '--pathspec-file-nul'],
      workingDirectory: d.path,
    );
    p.stdin.add(utf8.encode(paths.join('\u0000')));
    await p.stdin.close();
    final err = p.stderr.transform(utf8.decoder).join();
    await p.stdout.drain<void>();
    if (await p.exitCode != 0) throw Exception('git ${args.join(' ')}: ${await err}');
  }

  Future<void> _import(Directory d) async {
    final out = BytesBuilder();
    void line(String s) => out.add(utf8.encode('$s\n'));
    void data(String s) {
      final b = utf8.encode(s);
      line('data ${b.length}');
      out.add(b);
      line('');
    }

    const t0 = 1764000000; // late 2025, fixed
    line('commit refs/heads/main');
    line('mark :1');
    line('committer Testies Cohones <testies@example.com> $t0 +0000');
    data('files');
    for (final p in tracked) {
      line('M 100644 inline $p');
      data(real(p, 'head', 0));
    }
    final untracked = [for (final r in rows) if (r.xy == '??' && !r.path.endsWith('/')) r.path];
    final touched = [
      for (var i = 0; i < tracked.length; i += 3) (tracked[i], 3),
      for (var i = 0; i < untracked.length; i += 2) (untracked[i], 0),
    ];
    for (var c = 0; c < prCommits; c++) {
      line('commit refs/heads/$prBranch');
      line('committer Testies Cohones <testies@example.com> ${t0 + 3600 * (c + 1)} +0000');
      data('$prBranch ${c + 1}');
      if (c == 0) line('from :1');
      for (var i = c; i < touched.length; i += prCommits) {
        final (p, version) = touched[i];
        line('M 100644 inline $p');
        data(version == 0 ? real(p, 'work', 0) : text(p, version));
      }
    }
    final p = await Process.start(
      'git',
      ['-c', 'core.fsmonitor=false', 'fast-import', '--quiet'],
      workingDirectory: d.path,
    );
    p.stdin.add(out.takeBytes());
    await p.stdin.close();
    final err = p.stderr.transform(utf8.decoder).join();
    await p.stdout.drain<void>();
    if (await p.exitCode != 0) throw Exception('git fast-import: ${await err}');
  }

  /// Materialize the fixture as a git repo at [dest]. Replaces [dest] if it already exists.
  Future<Directory> unpackTo(String dest) async {
    final d = Directory(dest);
    if (d.existsSync()) d.deleteSync(recursive: true);
    d.createSync(recursive: true);
    await _git(d, ['init', '-q', '-b', 'main']);
    for (final kv in {
      'core.autocrlf': 'false',
      'core.fsmonitor': 'false',
      'user.name': 'Testies Cohones',
      'user.email': 'testies@example.com',
    }.entries) {
      await _git(d, ['config', kv.key, kv.value]);
    }
    void write(String p, String s) {
      final f = File('${d.path}/$p');
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(s);
    }

    for (final p in tracked) {
      write(p, real(p, 'head', 0));
    }
    await _import(d);
    await _git(d, ['reset', '-q']);

    final staged = <String>[], unstagedOnly = <String>[], removed = <String>[];
    for (final r in rows) {
      final (x, y) = (r.xy[0], r.xy[1]);
      if (r.xy == '??' && r.path.endsWith('/')) {
        await Directory('${d.path}/${r.path}').create(recursive: true);
        await _git(Directory('${d.path}/${r.path}'), ['init', '-q']);
        continue;
      }
      if (r.xy == '??') {
        write(r.path, real(r.path, 'work', 0));
        continue;
      }
      if (x == 'D') {
        removed.add(r.path);
        continue;
      }
      if (x != ' ') {
        write(r.path, real(r.path, 'index', 1));
        staged.add(r.path);
      }
      if (y == 'D') {
        unstagedOnly.add(r.path);
      } else if (y != ' ') {
        write(r.path, real(r.path, 'work', 2));
      }
    }
    await _paths(d, ['add'], staged);
    await _paths(d, ['rm', '-q', '--cached'], removed);
    for (final p in [...removed, ...unstagedOnly]) {
      final f = File('${d.path}/$p');
      if (f.existsSync()) f.deleteSync();
    }
    return d;
  }
}
