import 'dart:convert';
import 'dart:io';

import 'package:nvimos_poc/backend/models.dart';

import 'edited_text.dart';
import 'git_repo.dart' show GitException;
import 'move_lock.dart';
import 'paths.dart';
import 'rename_path.dart';
import 'safe_write.dart';
import 'system.dart';

/// Where a repo's planning lives (tracking.lua), and the files there (files.lua).
///
/// The planning folder is the repo root, or the folder a `.nvimos` file at the
/// repo root names. Several repos may share one planning folder; `project`
/// names this repo there. Paths handed out are relative to the planning folder
/// and use forward slashes, the same form the Lua backend used.
class LocalFiles {
  LocalFiles(this.repoRoot);

  /// Absolute, forward-slash path of the repository root.
  final String repoRoot;

  /// Every read, listing and write of planning files goes through [MoveLock.access], a folder move
  /// through [MoveLock.move]. One for the process: repos may share a planning folder, and the
  /// reads of the repo just left may still run.
  static final lock = MoveLock();

  final _running = <Future<void>>{};
  var _closed = false;

  /// Stop the listings and reads that run and wait until they hold no file. Windows can't delete
  /// or rename a folder with an open file in it. Later calls fail.
  Future<void> close() async {
    _closed = true;
    await Future.wait([..._running]);
  }

  /// [work], waited for by [close].
  Future<T> _tracked<T>(Future<T> work) {
    late final Future<void> ended;
    ended = work.then<void>((_) {}, onError: (_) {}).whenComplete(() => _running.remove(ended));
    _running.add(ended);
    return work;
  }

  void _checkOpen() {
    if (_closed) throw GitException('nvimos: the repository was closed');
  }

  /// The planning folder: [Tracking.root] is the repo root without a `.nvimos`,
  /// or when the folder its `tracking` line names is missing.
  Future<Tracking> tracking() async {
    final root = canonicalPath(repoRoot);
    final nvimos = pathIn(root, '.nvimos');
    final file = File(nvimos);
    if (!await file.exists()) {
      return Tracking({'root': root, 'repo_root': root});
    }

    final cfg = _parse(await file.readAsLines());
    var planningRoot = root;
    String? missing;
    if (cfg['tracking'] != null) {
      final dir = _resolve(root, cfg['tracking']!);
      if (await Directory(dir).exists()) {
        planningRoot = dir;
      } else {
        missing = dir;
      }
    }

    return Tracking({
      'root': planningRoot,
      'repo_root': root,
      'project': cfg['project'],
      'file': nvimos,
      'missing': ?missing,
    });
  }

  /// Every file under each of [dirs] (relative to the planning folder), sorted
  /// by path. Missing dirs are skipped, and links are not followed.
  Future<List<FileEntry>> listFiles(List<String> dirs) => _tracked(_listFiles(dirs));

  Future<List<FileEntry>> _listFiles(List<String> dirs) async {
    final root = (await tracking()).root;
    final out = <FileEntry>[];
    for (final dir in dirs) {
      _checkOpen();
      await lock.access(() => _list(root, pathIn(root, dir), out));
    }
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }

  /// Add every file under [base] to [out].
  Future<void> _list(String root, String base, List<FileEntry> out) async {
    if (!await Directory(base).exists()) return;
    try {
      await for (final entity in Directory(base).list(recursive: true, followLinks: false)) {
        _checkOpen();
        if (entity is! File) continue;
        FileStat stat;
        try {
          stat = await entity.stat();
        } on FileSystemException {
          continue;
        }
        out.add(
          FileEntry({
            'path': _relative(root, entity.path),
            'size': stat.size,
            'mtime': stat.modified.millisecondsSinceEpoch ~/ 1000,
          }),
        );
      }
    } on FileSystemException {
      // A directory that cannot be read is as good as missing.
    }
  }

  /// Contents of [paths] (relative to the planning folder, or absolute). A
  /// missing file answers `exists: false` and no lines.
  Future<List<FileText>> readFiles(List<String> paths) => _tracked(_readFiles(paths));

  Future<List<FileText>> _readFiles(List<String> paths) async {
    final root = (await tracking()).root;
    final out = <FileText>[];
    for (final path in paths) {
      _checkOpen();
      out.add(await lock.access(() => _read(path, _resolve(root, path))));
    }
    return out;
  }

  /// One file of [readFiles], named [path] in the answer.
  static Future<FileText> _read(String path, String full) async {
    final file = File(full);
    if (!await file.exists()) {
      return FileText({'path': path, 'exists': false, 'lines': const <String>[]});
    }
    // vim.fn.readfile never rejects bytes, so malformed UTF-8 is replaced
    // rather than thrown.
    final text = utf8.decode(await file.readAsBytes(), allowMalformed: true);
    final mtime = (await file.lastModified()).millisecondsSinceEpoch ~/ 1000;
    return FileText({'path': path, 'exists': true, 'lines': _lines(text), 'mtime': mtime});
  }

  /// `key = value` lines of a `.nvimos` file; `#` starts a comment line.
  static Map<String, String> _parse(List<String> lines) {
    final out = <String, String>{};
    final pattern = RegExp(r'^\s*([\w_]+)\s*=\s*(.*?)\s*$');
    for (final line in lines) {
      if (line.trimLeft().startsWith('#')) continue;
      final match = pattern.firstMatch(line);
      if (match == null) continue;
      out[match.group(1)!] = match.group(2)!;
    }
    return out;
  }

  /// A `.nvimos` path made absolute: `~`, an absolute path, or one relative to
  /// [root].
  String _resolve(String root, String value) {
    var path = value;
    if (path == '~' || path.startsWith('~/') || path.startsWith(r'~\')) {
      final home = Env.system().home;
      if (home != null) path = '$home${path.substring(1)}';
    }
    if (hostPaths.isAbsolute(path)) return canonicalPath(path);
    return canonicalPath(hostPaths.join(canonicalPath(root), path));
  }

  /// [full] relative to [root], with forward slashes.
  static String _relative(String root, String full) {
    final rel = hostPaths.relative(hostPaths.normalize(full), from: hostPaths.normalize(root));
    return Platform.isWindows ? rel.replaceAll(r'\', '/') : rel;
  }

  /// Text split the way `vim.fn.readfile` does: no trailing empty line for a
  /// final newline, and no carriage return left from CRLF.
  static List<String> _lines(String text) {
    if (text.isEmpty) return const <String>[];
    final lines = text.split('\n');
    if (lines.last.isEmpty) lines.removeLast();
    return [for (final line in lines) line.endsWith('\r') ? line.substring(0, line.length - 1) : line];
  }

  Future<String> _trackingPath(String path) async => pathIn((await tracking()).root, path);

  /// Tests can hold a write here (before it lands) to reproduce a read that runs in between.
  Future<void> Function(String path)? beforeWrite;

  Future<void> setLines(String path, List<LineEdit> edits) async {
    final full = await _trackingPath(path);
    await beforeWrite?.call(path);
    // one read-modify-write of a file at a time: a second tick would write over the first
    await oneAtATime(full, () => lock.access(() => _setLines(File(full), path, edits)));
  }

  Future<void> _setLines(File file, String path, List<LineEdit> edits) async {
    if (!await file.exists()) throw GitException('nvimos: no such file $path');
    final text = await EditedText.read(file);
    final lines = text.lines;
    final sorted = [...edits]..sort((a, b) => b.first.compareTo(a.first));
    for (final edit in sorted) {
      if (edit.expect != null) {
        final now = lines.sublist(edit.first.clamp(0, lines.length), edit.last.clamp(0, lines.length));
        if (!_sameLines(now, edit.expect!)) {
          throw GitException('nvimos: $path changed since it was read; refresh and try again');
        }
      }
      if (edit.first < 0 || edit.last > lines.length || edit.first > edit.last) {
        throw GitException('nvimos: bad edit range for $path');
      }
      text.replace(edit.first, edit.last, edit.lines);
    }
    await replaceFile(file, text.join());
  }

  Future<void> create(String path, List<String> lines) async {
    final file = File(await _trackingPath(path));
    await lock.access(() async {
      if (await file.exists()) throw GitException('nvimos: $path already exists');
      await file.parent.create(recursive: true);
      await file.writeAsString('${lines.join('\n')}\n');
    });
  }

  Future<void> move(String from, String to) async {
    final src = await _trackingPath(from);
    final dst = await _trackingPath(to);
    // Alone: our own reads of the folder would make Windows refuse the rename.
    await lock.move(() => renamePath(src, dst, from: from, to: to));
  }

  Future<bool> pathExists(String path) async {
    final full = await _trackingPath(path);
    return lock.access(() async => await FileSystemEntity.type(full) != FileSystemEntityType.notFound);
  }

  Future<List<int>?> readBytes(String path) async {
    final full = await _trackingPath(path);
    return lock.access(() async {
      final type = await FileSystemEntity.type(full);
      if (type == FileSystemEntityType.notFound) return null;
      if (type != FileSystemEntityType.file) throw GitException('nvimos: cannot read $path');
      return File(full).readAsBytes();
    });
  }

  Future<void> writeBytes(String path, List<int> bytes) async {
    final file = File(await _trackingPath(path));
    await lock.access(() async {
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
    });
  }

  Future<void> deleteFile(String path) async {
    final full = await _trackingPath(path);
    await lock.access(() async {
      final type = await FileSystemEntity.type(full);
      if (type == FileSystemEntityType.notFound) return;
      if (type == FileSystemEntityType.directory) throw GitException('nvimos: $path is a folder');
      await File(full).delete();
    });
  }

  static bool _sameLines(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
