import 'dart:convert';
import 'dart:io';

/// Resets the running app. False: not ready yet (still connecting), ask again later.
typedef InteractiveReset = Future<bool> Function();

/// The command side of the interactive harness (`tool/interactive/`): reads `{"op": "reset",
/// "id": N}` from a file and runs it once. [done] is the last id that finished; the probe writes it
/// to the status file as the answer. An id at or below [done] is old and ignored.
class InteractiveControl {
  InteractiveControl({required this.commandPath, required this.reset});

  final String commandPath;

  /// Null while there is no window to reset: the command waits.
  final InteractiveReset? Function() reset;

  int done = 0;

  /// Why the command [done] was refused; empty when it ran.
  String error = '';

  bool _busy = false;

  /// Run the command in the file if it is new; true when [done] moved and the answer is due.
  Future<bool> poll() async {
    if (_busy) return false;
    final command = _read();
    if (command == null || command.id <= done) return false;
    _busy = true;
    try {
      return await _run(command.op, command.id);
    } finally {
      _busy = false;
    }
  }

  Future<bool> _run(String op, int id) async {
    var why = '';
    if (op == 'reset') {
      final run = reset();
      if (run == null || !await run()) return false;
    } else {
      why = 'unknown op "$op"';
    }
    error = why;
    done = id;
    return true;
  }

  /// Null for no file, or one that is half written.
  ({String op, int id})? _read() {
    try {
      final json = jsonDecode(File(commandPath).readAsStringSync());
      return switch (json) {
        {'op': final String op, 'id': final int id} => (op: op, id: id),
        _ => null,
      };
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }
}
