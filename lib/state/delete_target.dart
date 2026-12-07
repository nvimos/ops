import 'dart:io';

/// The rows a delete was asked about, taken before the question, with what was on disk then: the
/// selection and the files can move while the dialog is open, and only these may be deleted.
class DeleteTarget<Row> {
  DeleteTarget(this.rows, Future<List<String>?> paths) : paths = paths.then((p) => p ?? const []) {
    stamps = this.paths.then(_stamps);
  }

  final List<Row> rows;

  /// Full paths, one per row; empty without a local repository.
  final Future<List<String>> paths;
  late final Future<String> stamps;

  /// False when a file went away or was written to since.
  Future<bool> unchanged() async => _stamps(await paths) == await stamps;

  static String _stamps(List<String> paths) => [
    for (final path in paths)
      if (FileStat.statSync(path) case final s) '${s.type} ${s.size} ${s.modified.microsecondsSinceEpoch}',
  ].join('\n');
}
