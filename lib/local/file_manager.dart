/// Open a folder, a file or a link the way the desktop does, through the [ShellLauncher]:
/// Explorer and its associations on Windows, Finder on macOS, `xdg-open` on Linux.
library;

import 'dart:io';

import '../state/preview_links.dart';
import 'shell_launcher.dart';
import 'system.dart';

/// A folder, file or link that could not be shown, in one line.
class FileManagerException implements Exception {
  FileManagerException(this.message);

  final String message;

  @override
  String toString() => message;
}

class FileManager {
  FileManager({ProcessRunner runner = const SystemProcessRunner(), Env? env, ShellLauncher? shell})
    : _shell = shell ?? ShellLauncher.system(env: env, runner: runner);

  final ShellLauncher _shell;

  /// Open [file] the way the desktop does: the default app for a document, the program itself for
  /// an executable ([program]).
  Future<void> launch(String file, {bool program = false}) async {
    if (!await File(file).exists()) throw FileManagerException('$file is not on disk');
    await _tried('open the file', () => _shell.openFile(file, program: program));
  }

  /// Open [url] the way the system opens a link. Only a web or mail address ([classifyLink]) goes
  /// to the system; anything else throws.
  Future<void> openUrl(String url) async {
    final link = classifyLink(url);
    if (link is! OpenWeb) throw FileManagerException('Not opened, only web and mail links are: ${visibleText(url)}');
    await _tried('open ${link.url}', () => _shell.openUrl(link.url));
  }

  /// Show [folder]; the window is the user's, not ours.
  Future<void> open(String folder) => _tried('open the folder', () => _shell.openFolder(folder));

  Future<void> _tried(String what, Future<void> Function() action) async {
    try {
      await action();
    } on ProcessException catch (error) {
      throw FileManagerException('Could not $what: ${error.message}');
    }
  }
}
