import 'dart:io';

import 'git_command.dart';
import 'git_repo.dart';
import 'hidden_write.dart';
import 'ignore_rules.dart';
import 'paths.dart';
import 'status.dart';
import 'system.dart';

/// A repository on disk: its working tree, index and ignore files. Git is started through
/// [GitCommand], which decodes the output as UTF-8, so non-ASCII paths survive.
class Repo {
  Repo._(this.path, {required this.git})
      : hidden = HiddenWrite(runner: git.runner, isWindows: Platform.isWindows);

  /// How this repository starts git.
  final GitCommand git;

  /// The Hidden/System repair for dot files.
  final HiddenWrite hidden;

  /// Absolute path of the working tree root, as the file system resolves it.
  final String path;

  /// Open the repository that [path], any folder of a working tree, belongs to; a bare repository
  /// or a `.git` folder is refused. [git], when given, is shared with the caller; else one is made
  /// on [runner].
  ///
  /// The catch is deliberately `Object`, not `Exception`: an `Error` would otherwise escape past
  /// every `on Exception` guard and land in the zone handler as an uncaught exception.
  static Future<Repo> open(
    String path, {
    ProcessRunner runner = const SystemProcessRunner(),
    GitCommand? git,
  }) async {
    final command = git ?? GitCommand(runner);
    try {
      final folder = await Directory(path).absolute.resolveSymbolicLinks();
      final found = await command.run(const ['rev-parse', '--show-toplevel'], cwd: folder);
      if (!found.ok) throw GitException(found.stderr.trim());
      final root = await Directory(found.stdout.trim()).resolveSymbolicLinks();
      return Repo._(root, git: command);
    } on ProcessException catch (error) {
      throw GitException('git could not be started: ${error.message}');
    } catch (error) {
      throw GitException('not a git repository: $path\n$error');
    }
  }

  Future<ProcessOutput> _git(List<String> args, {bool throwOnError = true}) async {
    final result = await git.run(args, cwd: path);
    if (throwOnError && !result.ok) {
      throw GitException(
        'git ${args.first} failed (exit ${result.exitCode}):\n${result.stderr}',
        detail: 'command: git ${args.join(' ')}\ncwd: $path',
      );
    }
    return result;
  }

  Future<List<StatusRow>> status() async {
    final result = await git.run(
      const [
        '--no-optional-locks',
        'status',
        '--porcelain=v1',
        '-z',
        '--untracked-files=all',
        '--find-renames',
      ],
      cwd: path,
    );
    if (!result.ok) {
      throw GitException('git status failed:\n${result.stderr}');
    }
    return parseStatusZ(result.stdout);
  }

  /// Every path git tracks (the index), relative to the root, in git's order (`git ls-files -z`).
  Future<List<String>> trackedFiles() async {
    final result = await git.run(const ['--no-optional-locks', 'ls-files', '-z'], cwd: path);
    if (!result.ok) throw GitException('git ls-files failed:\n${result.stderr}');
    return [for (final p in result.stdout.split('\x00')) if (p.isNotEmpty) p];
  }

  /// Stage a whole file, or a deletion when the file is gone.
  Future<void> track(Iterable<String> paths) async {
    for (final batch in argumentBatches(paths)) {
      await _git(['add', '--', ...batch]);
    }
  }

  /// Of [paths], those whose staged version is neither HEAD's nor the one on disk (changed again
  /// or deleted there): [untrack] drops it. Each with git's line for it, which names the staged blob.
  Future<Map<String, String>> stagedOnly(Iterable<String> paths) async {
    final out = <String, String>{};
    for (final batch in argumentBatches(paths)) {
      final unstaged = (await _git(['diff', '--name-only', '--no-renames', '-z', '--', ...batch])).stdout.split('\x00').toSet();
      final staged = await _git(['diff', '--cached', '--raw', '--no-abbrev', '--no-renames', '--diff-filter=d', '-z', '--', ...batch]);
      final fields = staged.stdout.split('\x00'); // ':modes blobs letter', path, ...
      for (var i = 0; i + 1 < fields.length; i += 2) {
        if (unstaged.contains(fields[i + 1])) out[fields[i + 1]] = fields[i];
      }
    }
    return out;
  }

  /// Stop tracking [paths] but leave them on disk: one `git rm --cached` per
  /// batch of arguments, usually one for the whole selection.
  Future<void> untrack(Iterable<String> paths) async {
    for (final batch in argumentBatches(paths)) {
      try {
        await _git(['rm', '--cached', '--', ...batch]);
      } on Object catch (error) {
        // Match on the text, which is what actually says why.
        final text = '$error'.toLowerCase();
        // The "(use -f to force removal)" hint is not always printed (newer git versions leave it
        // out), so the sentence about the staged content counts too.
        final needsForce = text.contains('use -f') ||
            text.contains('force removal') ||
            text.contains('staged content different from both');
        if (!needsForce) rethrow;
        // A submodule or a nested repository: its staged content matches neither
        // HEAD nor the working tree, so git insists on -f. With --cached that
        // only drops the index entry; the file or folder stays on disk. git
        // refuses the whole batch for one such path, so the batch is retried.
        await _git(['rm', '--cached', '-f', '--', ...batch]);
      }
    }
  }

  /// Windows limits a command line to 32,767 characters. Paths are split into
  /// batches whose arguments stay under [limit], leaving room for git's own
  /// arguments and the quotes around a path with spaces.
  static List<List<String>> argumentBatches(Iterable<String> paths, {int limit = 30000}) {
    final batches = <List<String>>[];
    var current = <String>[];
    var length = 0;
    for (final path in paths) {
      final cost = path.length + 3; // a space and two quotes
      if (current.isNotEmpty && length + cost > limit) {
        batches.add(current);
        current = <String>[];
        length = 0;
      }
      current.add(path);
      length += cost;
    }
    if (current.isNotEmpty) batches.add(current);
    return batches;
  }

  /// The checked-out branch (`git branch --show-current`), or null when HEAD is
  /// detached. Read-only: the app names the branch, it never switches it.
  Future<String?> currentBranch() async {
    final result = await _git(['branch', '--show-current'], throwOnError: false);
    if (result.exitCode != 0) return null;
    final name = result.stdout.trim();
    return name.isEmpty ? null : name;
  }

  /// The `.gitignore` files git lists for [args] that still exist on disk, sorted. A tracked file
  /// stays in `ls-files --cached` after it is deleted from disk, so the list is filtered against the
  /// filesystem.
  Future<List<String>> _existingGitignores(List<String> args) async {
    final result = await _git([
      'ls-files',
      ...args,
      '--',
      ':(glob)**/.gitignore',
    ]);
    final found = <String>[];
    for (final line in result.stdout.split('\n')) {
      final path = line.trim();
      if (path.isEmpty) continue;
      if (await File(pathIn(this.path, path)).exists()) found.add(path);
    }
    found.sort();
    return found;
  }

  /// The tracked `.gitignore` files that exist on disk.
  Future<List<String>> trackedGitignoreFiles() => _existingGitignores(const ['--cached']);

  /// The untracked, not-ignored `.gitignore` files that exist on disk.
  Future<List<String>> untrackedGitignoreFiles() =>
      _existingGitignores(const ['--others', '--exclude-standard']);

  /// `.git/info/exclude` for this repository, resolved through git so worktrees
  /// and submodules land on the right file.
  Future<String> localExcludePath() async {
    final result = await _git(['rev-parse', '--git-path', 'info/exclude']);
    var out = result.stdout.trim();
    if (out.isEmpty) out = '.git/info/exclude';
    final absolute = out.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(out)
        ? out
        : '$path/$out';
    return absolute.replaceAll(r'\', '/');
  }

  /// Text of an ignore file, or an empty string when it does not exist yet.
  Future<String> readTextFile(String absolutePath) async {
    final file = File(absolutePath);
    if (!await file.exists()) return '';
    return file.readAsString();
  }

  /// Add rules to the file's `# Purrage` section with one read and one write:
  /// each directly after the section's last rule, no blank lines; a file without
  /// the section gets it at its end. Line endings and the final newline are
  /// kept. A rule already anywhere in the file, or earlier in [patterns], is
  /// left alone; nothing new means no write. See [IgnoreRules.appendToSection].
  Future<List<IgnoreAppend>> appendIgnoreLines(String absolutePath, List<String> patterns) async {
    final file = File(absolutePath);
    final existing = await readTextFile(absolutePath);
    var text = existing;
    final answers = <IgnoreAppend>[];
    for (final pattern in patterns) {
      final next = IgnoreRules.appendToSection(text, pattern);
      answers.add(next == null ? IgnoreAppend.duplicate : IgnoreAppend.added);
      if (next != null) text = next;
    }
    if (text == existing) return answers;
    await file.parent.create(recursive: true);
    await writeTextFile(file, text);
    return answers;
  }

  /// One read, one write; see [IgnoreRules.replaceLine].
  Future<bool> replaceIgnoreLine(String absolutePath, int number, String expected, String? replacement) async {
    final text = IgnoreRules.replaceLine(await readTextFile(absolutePath), number, expected, replacement);
    if (text == null) return false;
    await writeTextFile(File(absolutePath), text);
    return true;
  }

  /// Insert one line, keeping line endings and the final newline; see [IgnoreRules.insertLine].
  Future<void> insertIgnoreLine(String absolutePath, int number, String text) async {
    final next = IgnoreRules.insertLine(await readTextFile(absolutePath), number, text);
    if (next == null) throw GitException('nvimos: no line $number in $absolutePath');
    final file = File(absolutePath);
    await file.parent.create(recursive: true);
    await writeTextFile(file, next);
  }

  /// Create an ignore file that is not there yet: just the `# Purrage` section.
  Future<void> createIgnoreFile(String absolutePath) async {
    final file = File(absolutePath);
    if (await file.exists()) return;
    await file.parent.create(recursive: true);
    await writeTextFile(file, '${IgnoreRules.sectionHeader}\n');
  }

  /// Write [text] to [file], getting past the Windows Hidden attribute (see
  /// [HiddenWrite]).
  Future<void> writeTextFile(File file, String text) => hidden.write(file, text);
}
