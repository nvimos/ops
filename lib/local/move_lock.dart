import 'dart:async';

/// File accesses side by side, or one folder move on its own: Windows refuses to rename a folder
/// while any file in it is open or a listing walks it (`Access is denied`). A move waits for the
/// accesses that run and holds back the ones that come after it.
class MoveLock {
  int _accesses = 0;

  /// Completes when the waiting or running move is done; null without one.
  Future<void>? _move;

  /// What the waiting move waits on: the last running access ending.
  Completer<void>? _idle;

  void _signalIdle() {
    final idle = _idle;
    if (idle != null && !idle.isCompleted) idle.complete();
  }

  /// Run [action], which opens files or folders, alongside the others but not during a move.
  Future<T> access<T>(Future<T> Function() action) async {
    while (_move != null) {
      await _move;
    }
    _accesses++;
    try {
      return await action();
    } finally {
      if (--_accesses == 0) _signalIdle();
    }
  }

  /// Run [action], which moves a file or folder, once nothing else runs.
  Future<T> move<T>(Future<T> Function() action) async {
    while (_move != null) {
      await _move;
    }
    final done = Completer<void>();
    _move = done.future;
    try {
      // Install idle before reading the count: an access may drop to zero between the check and
      // the assign, and would otherwise never complete a completer created only after that.
      final idle = _idle = Completer<void>();
      if (_accesses == 0) _signalIdle();
      await idle.future;
      return await action();
    } finally {
      _idle = null;
      _move = null;
      done.complete();
    }
  }
}
