import 'dart:io';

import 'package:flutter_test/flutter_test.dart' show markTestSkipped;

final _made = <Directory>[];

/// Remember a temp dir a test made, so [removeTempDirs] deletes it when the test file is done.
///
/// A folder comes back by its real path: macOS's temp folder is a link (`/var` to `/private/var`),
/// and git and Neovim report the real one, so paths compared in a test would never match.
T keepForCleanup<T extends FileSystemEntity>(T d) {
  if (d is! Directory) return d;
  final real = d.existsSync() ? Directory(d.resolveSymbolicLinksSync()) : d;
  _made.add(real);
  return real as T;
}

/// Why a test that is written around Windows paths and programs is skipped on the other systems
/// (null on Windows, where it runs): `skip: windowsOnly`. The question whether macOS and Linux
/// need them too is TASK-245.
final String? windowsOnly = Platform.isWindows ? null : 'Windows paths or programs; see TASK-245';

/// macOS's file events (FSEvents) report what happened just before the watch began, such as the
/// folders a test made to set up. A test that makes its fixture and then watches it waits this
/// out first; elsewhere there is nothing to wait for.
Future<void> fsEventsQuiet() async {
  if (Platform.isMacOS) await Future<void>.delayed(const Duration(milliseconds: 1500));
}

/// A wait or a debounce for a file-event test: macOS delivers a burst of events in batches with
/// gaps of more than 60 ms between them, so what is a quiet moment elsewhere is four times longer
/// there (a burst of 30 writes came as two changes, and a commit as two `git` events).
Duration fsMs(int milliseconds) => Duration(milliseconds: Platform.isMacOS ? milliseconds * 4 : milliseconds);

/// First line of a test that is written around Windows paths: `if (skipOffWindows()) return;`.
bool skipOffWindows() {
  if (Platform.isWindows) return false;
  markTestSkipped(windowsOnly!);
  return true;
}

/// The file name of the program [name] on this system (`nvim` is `nvim.exe` on Windows).
String exeName(String name) => Platform.isWindows ? '$name.exe' : name;

/// Delete the dirs made by this test file. A dir that is still in use (Windows locks a process's
/// cwd) is left; the OS temp cleanup gets it.
Future<void> removeTempDirs() async {
  for (final d in _made) {
    try {
      if (d.existsSync()) d.deleteSync(recursive: true);
    } on FileSystemException {
      // in use: leave it
    }
  }
  _made.clear();
}
