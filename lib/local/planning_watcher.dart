import 'dart:async';
import 'dart:io';

import '../backend/repo_backend.dart';

/// The watcher of a planning folder (`backlog/`, `openspec/`, `legacy/` and the root's `index.tsv`)
/// for the local backend, when the planning lives outside the opened repo (`.nvimos` names
/// `../nvimos-meta`): the repo watcher doesn't see it. Changes arrive as one [PlanningChange] after
/// the burst is over (a pull of 30 files is one change), with paths relative to [root].
///
/// Windows and macOS watch each planning folder recursively. Linux has no recursive watch: each
/// directory gets its own, and a directory created later is armed when its create event arrives
/// (as the relay's `watch_dir` does; not tried on Linux yet). A watch that fails or ends reports
/// [PlanningChange.all] and is armed again a second later.
class PlanningWatcher {
  /// Starts watching [root] now. [watch] is the source of file events (the directory's own by
  /// default), for tests.
  PlanningWatcher(
    String root, {
    this.debounce = const Duration(milliseconds: 150),
    this.maxWait = const Duration(seconds: 1),
    Stream<FileSystemEvent> Function(String dir, {required bool recursive})? watch,
  }) : root = _slashes(root),
       _source = watch ?? ((dir, {required recursive}) => Directory(dir).watch(recursive: recursive)) {
    for (final d in dirs) {
      _armTree('${this.root}/$d');
    }
    _arm(this.root, recursive: false); // index.tsv
  }

  /// The planning folders, as the Tasks mode reads them.
  static const dirs = ['backlog', 'openspec', 'legacy'];

  /// A path (relative to the planning folder) the Tasks mode reads, or a folder under one.
  static bool isPlanning(String rel) => rel == 'index.tsv' || dirs.any((d) => rel == d || rel.startsWith('$d/'));

  static final _recursive = !Platform.isLinux;

  final String root;
  final Duration debounce, maxWait;
  final Stream<FileSystemEvent> Function(String dir, {required bool recursive}) _source;

  final _out = StreamController<PlanningChange>.broadcast();
  final _subs = <String, StreamSubscription<FileSystemEvent>>{};
  final _paths = <String>{};
  bool _all = false;
  Timer? _timer;
  DateTime? _first;
  bool _closed = false;

  Stream<PlanningChange> get changes => _out.stream;

  /// [dir] and, without a recursive watch, every directory under it.
  void _armTree(String dir) {
    if (!Directory(dir).existsSync()) return;
    _arm(dir, recursive: _recursive);
    if (_recursive) return;
    try {
      for (final e in Directory(dir).listSync(recursive: true, followLinks: false)) {
        if (e is Directory) _arm(_slashes(e.path), recursive: false);
      }
    } on FileSystemException {
      // A folder that can't be listed: its parent's events still arrive.
    }
  }

  void _arm(String dir, {required bool recursive}) {
    if (_closed || _subs.containsKey(dir)) return;
    try {
      _subs[dir] = _source(dir, recursive: recursive).listen(
        _onEvent,
        onError: (Object _) => _lost(dir, recursive),
        onDone: () => _lost(dir, recursive),
      );
    } on FileSystemException {
      // Gone between the check and the watch: nothing to watch.
    }
  }

  /// A watch ended or failed: what it missed is unknown, so everything; armed again in a second.
  void _lost(String dir, bool recursive) {
    _subs.remove(dir)?.cancel();
    if (_closed) return;
    _all = true;
    _soon();
    Timer(const Duration(seconds: 1), () {
      if (!_closed && Directory(dir).existsSync()) _arm(dir, recursive: recursive);
    });
  }

  void _onEvent(FileSystemEvent e) {
    if (_closed) return;
    // A folder's listing changed (a file saved through a temp file): the file's own event comes too.
    if (e is FileSystemModifyEvent && e.isDirectory) return;
    _add(e.path);
    if (e is FileSystemMoveEvent && e.destination != null) _add(e.destination!);
    if (!_recursive && e is FileSystemCreateEvent && e.isDirectory) _armTree(_slashes(e.path));
  }

  void _add(String full) {
    final path = _slashes(full);
    if (!path.toLowerCase().startsWith('${root.toLowerCase()}/')) return;
    final rel = path.substring(root.length + 1);
    if (!isPlanning(rel)) return;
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
    final subs = [..._subs.values];
    _subs.clear();
    for (final s in subs) {
      await s.cancel();
    }
    await _out.close();
  }

  static String _slashes(String p) {
    final s = p.replaceAll(r'\', '/');
    return s.endsWith('/') ? s.substring(0, s.length - 1) : s;
  }
}
