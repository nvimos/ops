import 'dart:io';

final _made = <Directory>[];

/// Remember a temp dir a test made, so [removeTempDirs] deletes it when the test file is done.
///
/// A folder comes back by its real path: macOS's temp folder is a link (`/var` to `/private/var`),
/// and git and Neovim report the real one, so paths compared in a test would never match.
T keepForCleanup<T extends FileSystemEntity>(T d) {
  if (d is! Directory) return d;
  Directory real = d;
  if (d.existsSync()) {
    try {
      real = Directory(d.resolveSymbolicLinksSync());
    } on FileSystemException {
      real = d; // some filesystems (e.g. RAM disks) cannot resolve links
    }
  }
  _made.add(real);
  return real as T;
}

/// The same place written for this system: [windows] there, [posix] on macOS and Linux. A test
/// about behaviour every system has writes its paths with it; one about something only Windows
/// does (shares, drive letters, its program lookup) is `@TestOn('windows')` with its reason
/// (TASK-245).
String onHost(String windows, String posix) => Platform.isWindows ? windows : posix;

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

/// The file name of the program [name] on this system (`nvim` is `nvim.exe` on Windows).
String exeName(String name) => Platform.isWindows ? '$name.exe' : name;

/// Delete the dirs made by this test file. Windows keeps a folder while it is a process's cwd: a
/// delete then empties it and fails on the folder itself, which left empty `nvimos_repo_*` folders.
/// The holder is a git the code under test started just before a test ended; some of those never
/// finish by themselves while the test process lives. So a folder still held after a moment ends
/// this process's own git children and is tried again, a few times: ending one lets the code that
/// waited for it start the next. One held even then is left, and the OS temp cleanup gets it.
Future<void> removeTempDirs() async {
  var left = await _delete(List.of(_made), const Duration(seconds: 1));
  _made.clear();
  final end = DateTime.now().add(const Duration(seconds: 6));
  while (left.isNotEmpty && Platform.isWindows && DateTime.now().isBefore(end)) {
    await _endOwnGit();
    left = await _delete(left, const Duration(milliseconds: 500));
  }
}

/// Delete [dirs], trying the ones in use again for [patience]; returns those still there.
Future<List<Directory>> _delete(List<Directory> dirs, Duration patience) async {
  final end = DateTime.now().add(patience);
  var left = dirs;
  while (true) {
    left = [for (final d in left) if (!_deleted(d)) d];
    if (left.isEmpty || DateTime.now().isAfter(end)) return left;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

bool _deleted(Directory d) {
  try {
    if (d.existsSync()) d.deleteSync(recursive: true);
    return true;
  } on FileSystemException {
    return false; // in use
  }
}

/// End the git processes this test process started, with what they started. Never another one's.
Future<void> _endOwnGit() => Process.run('powershell', [
  '-NoProfile',
  '-NonInteractive',
  '-Command',
  'Get-CimInstance Win32_Process -Filter "ParentProcessId=$pid AND Name=\'git.exe\'" | '
      'ForEach-Object { taskkill /T /F /PID \$_.ProcessId }',
]);
