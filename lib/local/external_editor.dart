import 'dart:io';

import '../backend/models.dart';
import '../backend/repo_backend.dart';
import 'editors.dart';
import 'paths.dart';

/// The text of a file as of a revision (`LocalBackend.fileAt`).
typedef RevisionText = Future<String> Function(String rev, String path);

/// The editor of a local session: the one Settings detected or the user chose, started as a program
/// of its own. It opens a file at a line; a file as of a revision opens as a copy written to a
/// scratch folder (named after the revision, so it never passes for the working file). It has no
/// cursor to report and no buffers.
class ExternalEditor implements EditorSession {
  ExternalEditor(this.editors, {required this.root, this.revisionText, this.scratch});

  final Editors editors;

  /// The repository's working-tree root: relative paths are opened from here.
  final String root;

  /// Reads a file at a revision; null: [show] says it cannot.
  final RevisionText? revisionText;

  /// Where revision copies go; the system temp folder by default (tests pass their own).
  final Directory? scratch;

  @override
  Stream<Cursor> get cursors => const Stream.empty();

  @override
  Future<void> open(String path, int line) => editors.open(file: _absolute(path), line: line);

  /// [path] as of [rev], at [line]: the text is written to `<scratch>/ops-show/<rev>/<path>` and that
  /// copy opened in the editor. Edits to it change nothing in the repository.
  @override
  Future<void> show(String rev, String path, int line) async {
    final read = revisionText;
    if (read == null) throw EditorException('Showing a file as of a revision needs the Neovim backend.');
    final copy = File(revisionCopyPath(scratch?.path ?? Directory.systemTemp.path, rev, path));
    await copy.parent.create(recursive: true);
    await copy.writeAsString(await read(rev, path));
    await editors.open(file: copy.path.replaceAll(r'\', '/'), line: line);
  }

  /// Where the copy of [path] at [rev] goes: one folder per revision (the characters of a ref like
  /// `origin/main~1` that a folder name can't hold made `_`), the path's own folders kept so the
  /// editor shows a familiar name.
  static String revisionCopyPath(String scratch, String rev, String path) {
    final safeRev = rev.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final clean = path.replaceAll(r'\', '/').split('/').where((p) => p.isNotEmpty && p != '..').join('/');
    return '${scratch.replaceAll(r'\', '/')}/ops-show/$safeRev/$clean';
  }

  @override
  Future<List<String>> getText(int buf) async =>
      throw EditorException('Buffers belong to Neovim; there are none here.');

  String _absolute(String path) {
    final clean = path.replaceAll(r'\', '/');
    final absolute = clean.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(clean);
    return absolute ? clean : pathIn(root, clean);
  }
}
