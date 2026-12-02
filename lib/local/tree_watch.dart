import 'dart:async';
import 'dart:io';

/// The source of file events for one folder: the directory's own by default, a fake in tests.
typedef WatchSource = Stream<FileSystemEvent> Function(String dir, {required bool recursive});

/// One folder tree watched the same way on every system: the one place that knows the systems
/// differ. Windows and macOS watch a tree with one recursive watch. Linux has no recursive watch
/// (`Directory.watch(recursive: true)` only sees the top folder), so there every folder gets a watch
/// of its own and a folder created later is armed when its create event arrives. Callers only
/// hand in [onEvent]; they never ask which system this is.
///
/// A watch that fails or ends is reported to [onLost] (what it missed is unknown) and armed again
/// a second later.
class TreeWatch {
  /// Starts watching [root] now. [deep] false watches the folder itself and nothing under it.
  /// [skip] says that a folder (full path, forward slashes) is left out together with everything
  /// under it; [source] and [recursive] replace the system's own, for tests.
  TreeWatch(
    String root, {
    required this.onEvent,
    this.onLost,
    this.skip,
    this.deep = true,
    WatchSource? source,
    bool? recursive,
  }) : root = _slashes(root),
       _source = source ?? ((dir, {required recursive}) => Directory(dir).watch(recursive: recursive)),
       _recursive = recursive ?? canWatchRecursively {
    _arm(this.root);
  }

  /// Whether this system watches a whole tree with one watch.
  static bool get canWatchRecursively => !Platform.isLinux;

  final String root;
  final bool deep;
  final void Function(FileSystemEvent event) onEvent;
  final void Function(String dir)? onLost;
  final bool Function(String dir)? skip;

  final WatchSource _source;
  final bool _recursive;
  final _subs = <String, StreamSubscription<FileSystemEvent>>{};
  bool _closed = false;

  /// One watch per folder: no recursive watch to lean on.
  bool get _walk => deep && !_recursive;

  void _arm(String dir) {
    if (_closed || _subs.containsKey(dir)) return;
    try {
      _subs[dir] = _source(dir, recursive: deep && _recursive).listen(
        _onEvent,
        onError: (Object _) => _lose(dir),
        onDone: () => _lose(dir),
      );
    } on FileSystemException {
      return; // gone between the check and the watch
    }
    if (!_walk) return;
    try {
      for (final entry in Directory(dir).listSync(followLinks: false)) {
        if (entry is! Directory) continue;
        final sub = _slashes(entry.path);
        if (!(skip?.call(sub) ?? false)) _arm(sub);
      }
    } on FileSystemException {
      // A folder that can't be listed: its parent's events still arrive.
    }
  }

  void _onEvent(FileSystemEvent e) {
    if (_closed) return;
    if (_walk && e is FileSystemCreateEvent && e.isDirectory) {
      final path = _slashes(e.path);
      if (!(skip?.call(path) ?? false)) _arm(path);
    }
    onEvent(e);
  }

  void _lose(String dir) {
    _subs.remove(dir)?.cancel();
    if (_closed) return;
    onLost?.call(dir);
    Timer(const Duration(seconds: 1), () {
      if (!_closed && Directory(dir).existsSync()) _arm(dir);
    });
  }

  /// Stops watching; nothing is delivered afterwards.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final subs = [..._subs.values];
    _subs.clear();
    for (final s in subs) {
      await s.cancel();
    }
  }

  static String _slashes(String p) {
    final s = p.replaceAll(r'\', '/');
    return s.endsWith('/') ? s.substring(0, s.length - 1) : s;
  }
}
