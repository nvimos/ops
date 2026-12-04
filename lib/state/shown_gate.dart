import 'package:flutter/foundation.dart';

/// Whether the mode a state belongs to is on screen, for a state that re-queries the backend on
/// git hints. Every mode stays built in the shell's `IndexedStack`; a hidden one does no work: its
/// hint handler asks [defer], which marks it stale and says to skip, and [onShown] runs once when
/// the mode comes back, only if something was skipped.
///
/// [mode] is the session's `shownMode` (a `Mode.name`, null while no shell tells: everything counts
/// as shown, so a view or state used alone behaves as before). [modes] are the modes this state is
/// on screen in.
class ShownGate {
  ShownGate(this._mode, this.modes, this.onShown) {
    _mode.addListener(_changed);
  }

  final ValueListenable<String?> _mode;
  final Set<String> modes;

  /// Refresh what the skipped hints would have refreshed.
  final void Function() onShown;

  bool _stale = false;
  bool _disposed = false;

  bool get shown => _mode.value == null || modes.contains(_mode.value);
  bool get stale => _stale;

  /// Call from a hint handler: true when hidden (now marked stale), and the handler does nothing.
  bool defer() {
    if (shown) return false;
    _stale = true;
    return true;
  }

  void _changed() {
    if (_disposed || !_stale || !shown) return;
    _stale = false;
    onShown();
  }

  void dispose() {
    _disposed = true;
    _mode.removeListener(_changed);
  }
}
