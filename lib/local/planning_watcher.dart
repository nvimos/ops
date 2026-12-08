import 'dart:async';
import 'dart:io';

import '../backend/repo_backend.dart';
import 'safe_write.dart';
import 'tree_watch.dart';

/// The watcher of a planning folder (`backlog/`, `openspec/`, `legacy/` and the root's `index.tsv`)
/// for the local backend, when the planning lives outside the opened repo (`.nvimos` names
/// `../nvimos-meta`): the repo watcher doesn't see it. Changes arrive as one [PlanningChange] after
/// the burst is over (a pull of 30 files is one change), with paths relative to [root].
///
/// How the systems watch a tree (one recursive watch, or one per folder) is [TreeWatch]'s business,
/// not this class's. A watch that fails or ends reports [PlanningChange.all] (what it missed is
/// unknown); [TreeWatch] arms it again a second later.
class PlanningWatcher {
  /// Starts watching [root] now. [watch] is the source of file events (the directory's own by
  /// default), for tests.
  PlanningWatcher(
    String root, {
    this.debounce = const Duration(milliseconds: 150),
    this.maxWait = const Duration(seconds: 1),
    WatchSource? watch,
  }) : root = _slashes(root) {
    for (final d in dirs) {
      final dir = '${this.root}/$d';
      if (Directory(dir).existsSync()) _trees.add(TreeWatch(dir, onEvent: _onEvent, onLost: _lost, source: watch));
    }
    _trees.add(TreeWatch(this.root, onEvent: _onEvent, onLost: _lost, deep: false, source: watch)); // index.tsv
  }

  /// The planning folders, as the Tasks mode reads them.
  static const dirs = ['backlog', 'openspec', 'legacy'];

  /// A path (relative to the planning folder) the Tasks mode reads, or a folder under one.
  static bool isPlanning(String rel) => rel == 'index.tsv' || dirs.any((d) => rel == d || rel.startsWith('$d/'));

  final String root;
  final Duration debounce, maxWait;

  final _out = StreamController<PlanningChange>.broadcast();
  final _trees = <TreeWatch>[];
  final _paths = <String>{};
  bool _all = false;
  Timer? _timer;
  DateTime? _first;
  bool _closed = false;

  Stream<PlanningChange> get changes => _out.stream;

  /// A watch ended or failed: what it missed is unknown, so everything.
  void _lost(String dir) {
    if (_closed) return;
    _all = true;
    _soon();
  }

  void _onEvent(FileSystemEvent e) {
    if (_closed) return;
    // A folder's listing changed (a file saved through a temp file): the file's own event comes too.
    if (e is FileSystemModifyEvent && e.isDirectory) return;
    _add(e.path);
    if (e is FileSystemMoveEvent && e.destination != null) _add(e.destination!);
  }

  void _add(String full) {
    final path = _slashes(full);
    if (!path.toLowerCase().startsWith('${root.toLowerCase()}/')) return;
    final rel = path.substring(root.length + 1);
    // the temporary file of an edit is gone again; the file it replaced has its own event
    if (!isPlanning(rel) || rel.endsWith(tempFileSuffix)) return;
    _paths.add(rel);
    _soon();
  }

  void _soon() {
    _first ??= DateTime.now();
    final left = maxWait - DateTime.now().difference(_first!);
    _timer?.cancel();
    _timer = Timer(left < debounce ? (left.isNegative ? Duration.zero : left) : debounce, _flush);
  }

  void _flush() {
    _timer = null;
    _first = null;
    if (_closed) return;
    final change = _all ? const PlanningChange.all() : PlanningChange({..._paths});
    _paths.clear();
    _all = false;
    _out.add(change);
  }

  /// Stops watching; nothing is delivered afterwards.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _timer?.cancel();
    for (final tree in _trees) {
      await tree.close();
    }
    await _out.close();
  }

  static String _slashes(String p) {
    final s = p.replaceAll(r'\', '/');
    return s.endsWith('/') ? s.substring(0, s.length - 1) : s;
  }
}
