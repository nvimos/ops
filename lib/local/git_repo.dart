/// The git surface the app uses.
///
/// `Repo` is the real one; tests supply a fake, which is why the UI can be driven
/// without a repository, a subprocess or a real clock.
library;

import '../backend/models.dart';
import 'status.dart';

export '../backend/models.dart' show IgnoreAppend, IgnoreFileRef, IgnoreSnapshot;

/// A failure worth showing to the user, with git's own words kept.
class GitException implements Exception {
  GitException(this.message, {this.detail});

  final String message;

  /// The command line and working directory, when the caller knows them.
  final String? detail;

  @override
  String toString() => message;
}

/// Everything the app needs from a repository.
abstract class GitRepo {
  /// Absolute path of the working tree root, with forward slashes.
  String get path;

  Future<List<StatusRow>> status();

  /// Stage whole files, or their deletions when they are gone.
  Future<void> track(Iterable<String> paths);

  /// Stop tracking [paths] but leave them on disk: one `git rm --cached` for
  /// the lot (a few, when the argument list is longer than Windows allows).
  Future<void> untrack(Iterable<String> paths);

  /// The checked-out branch (`git branch --show-current`), or null when HEAD is
  /// detached. Read-only: the app names the branch, it never switches it.
  Future<String?> currentBranch();

  /// The tracked `.gitignore` files that still exist on disk, repo-relative, sorted.
  Future<List<String>> trackedGitignoreFiles();

  /// The untracked, not-ignored `.gitignore` files that exist on disk, repo-relative, sorted.
  Future<List<String>> untrackedGitignoreFiles();

  /// `.git/info/exclude` for this repository.
  Future<String> localExcludePath();

  /// Text of a file, or an empty string when it does not exist.
  Future<String> readTextFile(String absolutePath);

  /// Append [patterns] to one ignore file with one read and one write. The
  /// answer is aligned with [patterns]: a rule already in the file, or earlier
  /// in the same list, is a [IgnoreAppend.duplicate].
  Future<List<IgnoreAppend>> appendIgnoreLines(String absolutePath, List<String> patterns);

  /// Replace line [number] (1-based) of an ignore file with [replacement], or
  /// remove it when that is null. False, and nothing written, when that line is
  /// no longer [expected]: the file changed since it was read.
  Future<bool> replaceIgnoreLine(String absolutePath, int number, String expected, String? replacement);

  /// Insert [text] as line [number] (1-based), keeping line endings and the final newline.
  /// Throws [GitException] for a number outside `1..lineCount+1`.
  Future<void> insertIgnoreLine(String absolutePath, int number, String text);

  /// Create an empty ignore file with the Purrage header, if it is not there.
  Future<void> createIgnoreFile(String absolutePath);
}
