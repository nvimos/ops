import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'nvim.dart';
import 'temp_dirs.dart';

/// The file modes' snappy fixture (`test/fixtures/files_snappy.json`, refreshed by
/// `make snapshot-files from=<repo>`): a real repository's file list, its names and, where the rules
/// allowed it, its text. The tracked paths, each status row with its letters (`??`, ` M`, `M `,
/// `MM`, ` D`, ...), and per path the text of its versions (`head`, `index`, `work`); a path without
/// text gets filler ([text]).
class FilesFixture {
  FilesFixture._(this.tracked, this.rows, this.contents);

  final List<String> tracked;
  final List<({String xy, String path})> rows;
  final Map<String, Map<String, String>> contents;

  static FilesFixture load([String path = 'test/fixtures/files_snappy.json']) {
    final j = jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
    return FilesFixture._(
      (j['tracked'] as List).cast<String>(),
      [
        for (final r in (j['rows'] as List).cast<Map<String, Object?>>()) (xy: r['xy'] as String, path: r['path'] as String),
      ],
      {
        for (final MapEntry(:key, :value) in ((j['contents'] as Map?) ?? const {}).entries)
          key as String: (value as Map).cast<String, String>(),
      },
    );
  }

  /// The real text of [path] at [version] (`head`, `index`, `work`), else filler of [fallback].
  String _real(String path, String version, int fallback) => contents[path]?[version] ?? text(path, fallback);

  /// The branch Pull request compares with `main`: a share of the tracked files changed, about
  /// half the untracked paths added, over [prCommits] commits.
  static const prBranch = 'feature';
  static const prCommits = 30;

  /// A file's text: a few dozen short lines, the same for the same path; [version] changes every
  /// fourth line, so a diff has a hunk every few lines.
  static String text(String path, [int version = 0]) {
    final n = 12 + path.length % 30;
    return [
      for (var i = 0; i < n; i++) version > 0 && i % 4 == 1 ? 'line $i of $path, version $version' : 'line $i of $path',
      '',
    ].join('\n');
  }

  /// A temp git repo in the fixture's state: the tracked files in one commit on `main`, the
  /// [prBranch] commits beside it (one `git fast-import`), then the working tree as the rows say:
  /// staged and unstaged changes, deletions, untracked files. Deleted when the test file is done.
  Future<Directory> unpack() async {
    final d = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_snappyfiles_'));
    await git(d, ['init', '-q', '-b', 'main']);
    for (final kv in {'core.autocrlf': 'false', 'core.fsmonitor': 'false', 'user.name': 'Testies Cohones', 'user.email': 'testies@example.com'}.entries) {
      await git(d, ['config', kv.key, kv.value]);
    }
    void write(String p, String s) {
      final f = File('${d.path}/$p');
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(s);
    }

    for (final p in tracked) {
      write(p, _real(p, 'head', 0));
    }
    await _import(d);
    await git(d, ['reset', '-q']); // the index to main; the files on disk already match

    final staged = <String>[], unstagedOnly = <String>[], removed = <String>[];
    for (final r in rows) {
      final (x, y) = (r.xy[0], r.xy[1]);
      if (r.xy == '??' && r.path.endsWith('/')) {
        // a repository nested in this one: git lists it as one folder row
        await Directory('${d.path}/${r.path}').create(recursive: true);
        await git(Directory('${d.path}/${r.path}'), ['init', '-q']);
        continue;
      }
      if (r.xy == '??') {
        write(r.path, _real(r.path, 'work', 0));
        continue;
      }
      if (x == 'D') {
        removed.add(r.path);
        continue;
      }
      if (x != ' ') {
        write(r.path, _real(r.path, 'index', 1));
        staged.add(r.path);
      }
      if (y == 'D') {
        unstagedOnly.add(r.path);
      } else if (y != ' ') {
        write(r.path, _real(r.path, 'work', 2));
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

  /// git [args] on [paths], given on stdin (thousands of paths don't fit a command line).
  static Future<void> _paths(Directory d, List<String> args, List<String> paths) async {
    if (paths.isEmpty) return;
    final p = await Process.start('git', ['-c', 'core.fsmonitor=false', ...args, '--pathspec-from-file=-', '--pathspec-file-nul'],
        workingDirectory: d.path);
    p.stdin.add(utf8.encode(paths.join('\u0000')));
    await p.stdin.close();
    final err = p.stderr.transform(utf8.decoder).join();
    await p.stdout.drain<void>();
    if (await p.exitCode != 0) throw Exception('git ${args.join(' ')}: ${await err}');
  }

  /// `main` with the tracked files, and [prBranch] from it: every third tracked file changed and
  /// every second untracked path added, spread over [prCommits] commits, dated after `main`.
  Future<void> _import(Directory d) async {
    final out = BytesBuilder();
    void line(String s) => out.add(utf8.encode('$s\n'));
    void data(String s) {
      final b = utf8.encode(s);
      line('data ${b.length}');
      out.add(b);
      line('');
    }

    const t0 = 1764000000; // late 2025, fixed: the head picker's "newest branch" never depends on the clock
    line('commit refs/heads/main');
    line('mark :1');
    line('committer Testies Cohones <testies@example.com> $t0 +0000');
    data('files');
    for (final p in tracked) {
      line('M 100644 inline $p');
      data(_real(p, 'head', 0));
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
        data(version == 0 ? _real(p, 'work', 0) : text(p, version));
      }
    }
    final p = await Process.start('git', ['-c', 'core.fsmonitor=false', 'fast-import', '--quiet'], workingDirectory: d.path);
    p.stdin.add(out.takeBytes());
    await p.stdin.close();
    final err = p.stderr.transform(utf8.decoder).join();
    await p.stdout.drain<void>();
    if (await p.exitCode != 0) throw Exception('git fast-import: ${await err}');
  }
}
