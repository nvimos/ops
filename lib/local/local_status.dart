import 'dart:convert';
import 'dart:io';

import '../backend/models.dart';
import 'diff_parse.dart';
import 'git_repo.dart';
import 'paths.dart';
import 'repo.dart';
import 'status.dart';
import 'system.dart';

/// `git` runner used by [LocalStatus]: same contract as `LocalBackend._git`.
typedef LocalGitRun = Future<ProcessOutput> Function(
  List<String> args, {
  Set<int> ok,
  String? stdin,
});

/// Working-tree status, file diffs, stage/unstage/discard and hunk apply for [LocalBackend].
class LocalStatus {
  LocalStatus(this.root, this.repo, this._git);

  final String root;
  final Repo repo;
  final LocalGitRun _git;

  static const _diffArgs = ['--no-ext-diff', '--no-color', '-M', '--src-prefix=a/', '--dst-prefix=b/'];

  /// The largest untracked file whose diff is built here; a bigger one goes to git.
  static const untrackedLimit = 1 << 20;

  Future<Status> status() async {
    final rows = await repo.status();
    final branch = await repo.currentBranch();
    return Status({
      'branch': branch,
      'files': [for (final row in rows) statusMap(row)],
    });
  }

  Future<DiffFile?> diffFile(String path, {required bool staged, bool? untracked}) async {
    if (staged) {
      final result = await _git(['diff', '--cached', ..._diffArgs, '--', path]);
      return firstDiff(result.stdout);
    }
    if (untracked == true) return await untrackedDiff(path) ?? noIndexDiff(path);

    final result = await _git(['diff', ..._diffArgs, '--', path]);
    if (result.stdout.trim().isNotEmpty || untracked == false) return firstDiff(result.stdout);

    // An untracked file is invisible to `git diff`; compare it with /dev/null.
    final status = await _git([
      'status',
      '--porcelain=v1',
      '-z',
      '--untracked-files=all',
      '--',
      path,
    ]);
    final isUntracked = status.stdout
        .split('\u0000')
        .any((record) => record.startsWith('?? '));
    if (!isUntracked) return null;
    return noIndexDiff(path);
  }

  /// An untracked file against /dev/null, by git.
  Future<DiffFile?> noIndexDiff(String path) async {
    final created = await _git(
      ['diff', '--no-index', '--no-color', '--', '/dev/null', path],
      ok: const {0, 1},
    );
    return firstDiff(created.stdout);
  }

  /// An untracked file as all added, read here: what `git diff --no-index /dev/null <path>` gives,
  /// without a git process (most of a home folder is untracked, and each process is slow on
  /// Windows). Binary as git decides it (a NUL in the first 8,000 bytes). Null for what this does
  /// not cover (not a plain file, over [untrackedLimit]): the caller asks git.
  Future<DiffFile?> untrackedDiff(String path) async {
    final file = File('$root/$path');
    final List<int> bytes;
    try {
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file || stat.size > untrackedLimit) return null;
      bytes = await file.readAsBytes();
    } on FileSystemException {
      return null;
    }
    final file0 = {'path': path, 'old_path': path, 'status': 'added', 'binary': false, 'additions': 0, 'deletions': 0};
    final head = bytes.length < 8000 ? bytes : bytes.sublist(0, 8000);
    if (head.contains(0)) return DiffFile({...file0, 'binary': true, 'hunks': const []});
    if (bytes.isEmpty) return DiffFile({...file0, 'hunks': const []});
    final text = utf8.decode(bytes, allowMalformed: true);
    final lines = text.split('\n');
    final eol = text.endsWith('\n');
    if (eol) lines.removeLast();
    final n = lines.length;
    return DiffFile({
      ...file0,
      'additions': n,
      'hunks': [
        {
          'header': n == 1 ? '@@ -0,0 +1 @@' : '@@ -0,0 +1,$n @@',
          'old_start': 0,
          'old_count': 0,
          'new_start': 1,
          'new_count': n,
          'section': '',
          'lines': [
            for (var i = 0; i < n; i++)
              {'kind': 'add', 'text': lines[i], 'new': i + 1, if (!eol && i == n - 1) 'no_eol': true},
          ],
        },
      ],
    });
  }

  Future<List<DiffFile>?> diffAll({required bool staged}) async {
    final result = await _git(['diff', if (staged) '--cached', ..._diffArgs]);
    return parseDiff(plainSections(result.stdout));
  }

  Future<void> stage(String path) => repo.track([path]);

  Future<void> unstage(String path) async {
    try {
      await _git(['restore', '--staged', '--', path]);
    } on GitException {
      // A repository with no commit yet has no HEAD to restore from.
      await _git(['rm', '--cached', '-q', '--', path]);
    }
  }

  Future<void> discard(String path) async {
    final rows = await repo.status();
    StatusRow? row;
    for (final r in rows) {
      if (r.path == path) {
        row = r;
        break;
      }
    }
    if (row != null && row.section == Section.untracked) {
      final full = Directory(pathIn(root, path));
      if (await full.exists()) {
        await full.delete(recursive: true);
      } else {
        final file = File(pathIn(root, path));
        if (await file.exists()) await file.delete();
      }
      return;
    }
    await _git(['restore', '--', path]);
  }

  Future<void> stageHunk(String path, Hunk h) async {
    final file = await diffFile(path, staged: false);
    if (file == null) throw GitException('no unstaged diff for $path');
    if (file.status == 'added') return stage(path);
    await applyPatch(hunkPatch(file, h), cached: true);
  }

  Future<void> unstageHunk(String path, Hunk h) async {
    final file = await diffFile(path, staged: true);
    if (file == null) throw GitException('no staged diff for $path');
    await applyPatch(hunkPatch(file, h), cached: true, reverse: true);
  }

  Future<void> discardHunk(String path, Hunk h) async {
    final file = await diffFile(path, staged: false);
    if (file == null) throw GitException('no unstaged diff for $path');
    if (file.status == 'added') return discard(path);
    await applyPatch(hunkPatch(file, h), reverse: true);
  }

  Future<void> applyPatch(String patch, {bool cached = false, bool reverse = false}) async {
    await _git([
      'apply',
      if (cached) '--cached',
      if (reverse) '--reverse',
      '--whitespace=nowarn',
      '-',
    ], stdin: patch);
  }
}

/// [text] without the sections of unmerged files (`diff --cc`), which [parseDiff] does not read.
String plainSections(String text) {
  if (!text.contains('\ndiff --cc ') && !text.startsWith('diff --cc ')) return text;
  final out = StringBuffer();
  var keep = true;
  for (final line in text.split('\n')) {
    if (line.startsWith('diff ')) keep = line.startsWith('diff --git ');
    if (keep) out.writeln(line);
  }
  return out.toString();
}

DiffFile? firstDiff(String text) {
  final parsed = parseDiff(text);
  return parsed.isEmpty ? null : parsed.first;
}

Map<String, Object?> statusMap(StatusRow row) {
  final staged = row.section == Section.staged;
  final changed = row.section == Section.changed;
  final untracked = row.section == Section.untracked;
  final conflicted = row.section == Section.conflicts;
  return {
    'path': row.path,
    if (row.origPath != null) 'orig': row.origPath,
    'index': staged || conflicted ? row.code[0] : (untracked ? '?' : ' '),
    'worktree': changed || conflicted ? row.code[1] : (untracked ? '?' : ' '),
    'staged': staged,
    'unstaged': changed,
    'untracked': untracked,
    'conflicted': conflicted,
  };
}

Map<String, Object?> fileMap(DiffFile file) => {
  'path': file.path,
  'old_path': file.oldPath,
  'status': file.status,
  'binary': file.binary,
  'additions': file.additions,
  'deletions': file.deletions,
  'hunks': [for (final hunk in file.hunks) hunkMap(hunk)],
};

Map<String, Object?> hunkMap(Hunk hunk) => {
  'header': hunk.header,
  'old_start': hunk.oldStart,
  'old_count': hunk.oldCount,
  'new_start': hunk.newStart,
  'new_count': hunk.newCount,
  'section': hunk.section,
  'lines': [
    for (final line in hunk.lines)
      {
        'kind': switch (line.kind) {
          LineKind.add => 'add',
          LineKind.del => 'del',
          LineKind.context => 'context',
        },
        'text': line.text,
        if (line.oldLine != null) 'old': line.oldLine,
        if (line.newLine != null) 'new': line.newLine,
        'no_eol': line.noEol,
      },
  ],
};
