import 'dart:io';

import '../../tool/files_snappy_fixture.dart';
import 'temp_dirs.dart';

/// The file modes' snappy fixture (`test/fixtures/files_snappy.json`): same unpack as
/// `make show-files` / [FilesSnappyFixture], into a temp dir cleaned up when the test file ends.
class FilesFixture {
  FilesFixture._(this._inner);
  final FilesSnappyFixture _inner;

  List<String> get tracked => _inner.tracked;
  List<({String xy, String path})> get rows => _inner.rows;
  Map<String, Map<String, String>> get contents => _inner.contents;

  static const prBranch = FilesSnappyFixture.prBranch;
  static const prCommits = FilesSnappyFixture.prCommits;

  static FilesFixture load([String path = FilesSnappyFixture.defaultPath]) =>
      FilesFixture._(FilesSnappyFixture.load(path));

  static String text(String path, [int version = 0]) => FilesSnappyFixture.text(path, version);

  /// Temp git repo in the fixture's state. Deleted when the test file is done.
  Future<Directory> unpack() async {
    final d = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_snappyfiles_'));
    // unpackTo replaces dest; empty temp dir is fine
    return _inner.unpackTo(d.path);
  }
}
