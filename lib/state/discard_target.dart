import 'dart:io';

import '../backend/models.dart';
import '../backend/repo_backend.dart';
import '../local/git_repo.dart' show GitException;

/// What a discard was asked about, taken before the question: the file, the hunk and what the
/// file's diff was then. The selection and the repository can move while the dialog is open, so
/// the answer applies to this and nothing else.
class DiscardTarget {
  DiscardTarget(RepoBackend backend, this.path, {required this.untracked, this.hunk, String? root})
    : _file = root == null ? null : '$root/$path',
      _before = _changes(backend, path) {
    _stamp = _stampOf(_file);
  }

  final String path;
  final bool untracked;
  final Hunk? hunk;
  final Future<String?> _before;
  final String? _file;
  late final String _stamp;

  // A binary diff has no text to compare: size and time stand for the content.
  static String _stampOf(String? file) {
    if (file == null) return '';
    final s = FileStat.statSync(file);
    return '${s.type} ${s.size} ${s.modified.microsecondsSinceEpoch}';
  }

  /// The dialog's sentence. An untracked file has no hunks to take back: it is deleted whole.
  String get what => untracked
      ? '$path, which git does not track: the whole file is deleted.'
      : hunk != null
      ? 'This hunk of $path.'
      : 'All unstaged changes in $path.';

  /// Discard, unless [path] is no longer what it was: then nothing happens and the error says so.
  Future<void> discard(RepoBackend b) async {
    final before = await _before;
    final file = (await b.status()).files.where((f) => f.path == path);
    final same = file.any((f) => f.untracked == untracked && !f.conflicted && (f.untracked || f.unstaged));
    final binary = before != null && before.split('\n').elementAtOrNull(1) == 'true';
    if (!same || await _changes(b, path) != before || binary && _stampOf(_file) != _stamp) {
      throw GitException('Not discarded: $path changed while you were asked.');
    }
    final h = hunk;
    return h == null ? b.discard(path) : b.discardHunk(path, h);
  }

  /// The unstaged diff of [path] as text; null where there is none to read (a folder).
  static Future<String?> _changes(RepoBackend b, String path) async {
    try {
      final diff = await b.diffFile(path, staged: false);
      if (diff == null) return null;
      return [
        diff.status,
        '${diff.binary}',
        for (final hunk in diff.hunks) ...[hunk.header, for (final line in hunk.lines) '${line.kind.name} ${line.noEol} ${line.text}'],
      ].join('\n');
    } on Exception {
      return null;
    }
  }
}
