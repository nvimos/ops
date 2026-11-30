/// The one door to the system's shell: opening a URL, a folder or a file as a double click does, and
/// giving a program a window of its own. Nothing goes through `cmd /c start`, which reads its
/// arguments again, so that a folder named `a & calc` started `calc`.
library;

import 'dart:io';

import 'shell_execute.dart';
import 'system.dart';

/// Every method throws [ProcessException] when nothing was started.
abstract interface class ShellLauncher {
  /// The launcher of this platform.
  static ShellLauncher system({Env? env, ProcessRunner runner = const SystemProcessRunner()}) {
    final machine = env ?? Env.system();
    return machine.isWindows ? WindowsShellLauncher(env: machine) : DesktopShellLauncher(env: machine, runner: runner);
  }

  /// Hand [url] to the browser or mail app. The caller has checked what it is (`classifyLink`).
  Future<void> openUrl(String url);

  /// Show [folder] in the file manager.
  Future<void> openFolder(String folder);

  /// Open [file] as a double click does; a [program] runs.
  Future<void> openFile(String file, {bool program = false});

  /// Start [exe] with [args] in [cwd], in a window of its own: a console program gets a console.
  Future<void> start(String exe, List<String> args, {String? cwd});
}

/// Windows, over `ShellExecuteW`.
class WindowsShellLauncher implements ShellLauncher {
  WindowsShellLauncher({this._execute = shellExecute, Env? env, bool Function(String path)? exists})
    : _env = env ?? Env.system(),
      _exists = exists ?? ((path) => File(path).existsSync());

  final ShellExecute _execute;
  final Env _env;
  final bool Function(String path) _exists;

  @override
  Future<void> openUrl(String url) => _open(url);

  /// The ending backslash says folder: without it the shell may run a `name.exe` beside `name`.
  @override
  Future<void> openFolder(String folder) {
    final path = _native(folder);
    return _open(path.endsWith(r'\') ? path : '$path\\');
  }

  /// A file the system has no program for gets the "Open with" chooser.
  @override
  Future<void> openFile(String file, {bool program = false}) async {
    final path = _native(file);
    _refuseLookalike(path);
    final folder = path.substring(0, path.lastIndexOf(r'\') + 1);
    final directory = folder.isEmpty ? null : folder;
    if (_isBatch(path)) _refuseForBatch(path, const []);
    final code = await _execute(path, directory: directory);
    if (code == _noAssociation) return _open(path, directory: directory, verb: 'openas');
    _check(code, path, const []);
  }

  @override
  Future<void> start(String exe, List<String> args, {String? cwd}) async {
    final path = _find(exe);
    if (_isBatch(path)) _refuseForBatch(path, args);
    final parameters = args.isEmpty ? null : args.map(quoteArgument).join(' ');
    _check(await _execute(path, parameters: parameters, directory: cwd == null ? null : _native(cwd)), exe, args);
  }

  Future<void> _open(String target, {String? directory, String verb = 'open'}) async =>
      _check(await _execute(target, directory: directory, verb: verb), target, const []);

  /// A bare name is looked up on `PATH` here. Left to the shell, the working folder would be searched
  /// first, so an `nvim.exe` in the opened repository would run.
  String _find(String exe) {
    if (exe.contains(r'\') || exe.contains('/')) return _native(exe);
    final extensions = exe.contains('.') ? const [''] : const ['.exe', '.com', '.bat', '.cmd'];
    for (final entry in (_env['PATH'] ?? _env['Path'] ?? '').split(';')) {
      final folder = _native(entry.replaceAll('"', '').trim());
      if (!_absolute.hasMatch(folder)) continue;
      for (final extension in extensions) {
        final path = '${folder.endsWith(r'\') ? folder : '$folder\\'}$exe$extension';
        if (_exists(path)) return path;
      }
    }
    throw ProcessException(exe, const [], '$exe is not on PATH', 2);
  }

  /// The shell tries program extensions on a name that has none of its own, so `doc` beside `doc.cmd`,
  /// or a name ending in a dot or a space, can run something else than the file that was shown.
  void _refuseLookalike(String path) {
    final name = path.substring(path.lastIndexOf(r'\') + 1);
    final twin = !name.contains('.') && ['.com', '.exe', '.bat', '.cmd', '.pif', '.lnk'].any((e) => _exists('$path$e'));
    if (twin || name.endsWith('.') || name.endsWith(' ')) {
      throw ProcessException(path, const [], 'not opened: Windows could run another file in its place', 0);
    }
  }

  /// A batch file is run by `cmd.exe` whoever starts it: its line is read again, and again inside the
  /// script. So no argument, and not its own path, may hold what `cmd` acts on.
  void _refuseForBatch(String path, List<String> args) {
    final bad = [
      if (_batchPath.hasMatch(path)) path,
      ...args.where(_batchArgument.hasMatch),
    ];
    if (bad.isEmpty) return;
    throw ProcessException(
      path,
      args,
      'not started: ${path.substring(path.lastIndexOf(r'\') + 1)} is a batch file, run by cmd.exe, and '
      '"${bad.first}" holds one of its special characters (& | < > ^ ( ) % ! ")',
      0,
    );
  }

  void _check(int code, String exe, List<String> args) {
    if (code <= 32) throw ProcessException(exe, args, _reason(code), code);
  }

  static String _reason(int code) => switch (code) {
    2 => 'the file was not found',
    3 => 'the path was not found',
    5 => 'access was denied',
    _noAssociation => 'no program is set to open it',
    _ => 'Windows could not start it (shell error $code)',
  };

  static bool _isBatch(String path) {
    final name = path.toLowerCase().replaceFirst(RegExp(r'[. ]+$'), '');
    return name.endsWith('.cmd') || name.endsWith('.bat');
  }

  static String _native(String path) => path.replaceAll('/', r'\');

  static const _noAssociation = 31;
  static final _absolute = RegExp(r'^([A-Za-z]:\\|\\\\)');
  static final _batchPath = RegExp(r'[&|<>^%!"\x00-\x1f]');
  static final _batchArgument = RegExp(r'[&|<>^()%!"\x00-\x1f]');
}

/// [argument] as one word of a Windows command line, read back as written by the C runtime's rules.
/// Also quoted for `, ; =`, which split a batch file's parameters.
String quoteArgument(String argument) {
  if (argument.isNotEmpty && !_needsQuotes.hasMatch(argument)) return argument;
  // Backslashes count only before a quote: there, and before the closing one, each is doubled.
  final inner = argument
      .replaceAllMapped(RegExp(r'(\\*)"'), (m) => '${m[1]}${m[1]}\\"')
      .replaceFirstMapped(RegExp(r'\\+$'), (m) => '${m[0]}${m[0]}');
  return '"$inner"';
}

final _needsQuotes = RegExp(r'[ \t\n\v",;=]');

/// macOS and Linux: `open` and `xdg-open`, and programs started as they are; no shell reads anything.
class DesktopShellLauncher implements ShellLauncher {
  DesktopShellLauncher({required this.env, this.runner = const SystemProcessRunner()});

  final Env env;
  final ProcessRunner runner;

  String get _opener => env.isMacOS ? 'open' : 'xdg-open';

  @override
  Future<void> openUrl(String url) => runner.startDetached(_opener, [url]);

  @override
  Future<void> openFolder(String folder) => runner.startDetached(_opener, [folder]);

  /// macOS `open` runs a program too; Linux `xdg-open` does not, so a [program] there starts directly.
  @override
  Future<void> openFile(String file, {bool program = false}) => program && !env.isMacOS
      ? runner.startDetached(file, const [])
      : runner.startDetached(_opener, [file]);

  @override
  Future<void> start(String exe, List<String> args, {String? cwd}) => runner.startDetached(exe, args, cwd: cwd);
}
