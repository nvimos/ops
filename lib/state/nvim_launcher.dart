import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../local/shell_launcher.dart';
import '../local/system.dart';

/// The folder names of a relay checkout (the backend plugin): the current repo name, then the POC
/// names it was cloned as before.
const backendFolders = ['nvimos-relay', 'relay', 'nvimos-poc-backend'];

/// The backend plugin checkout: NVIMOS_BACKEND, else a [backendFolders] folder with
/// `plugin/nvimos.lua` in it, right in the exe's folder or in the home `ws` folder. The working folder
/// and the folder being opened are never searched, nor are parent folders: Neovim runs what is found.
///
/// A checkout inside a repository is passed over, and [refused] is told why: inside [opened], the one
/// of the folder Neovim is asked to open, whatever named the checkout; inside [working], the one around
/// the app's working folder, when it was found by its folder name (NVIMOS_BACKEND is the user's own
/// word there). [env], [exeDir] and [home] replace the machine (tests).
String? findBackendDir({
  Map<String, String>? env,
  String? exeDir,
  String? home,
  String? opened,
  String? working,
  void Function(String why)? refused,
}) {
  final machine = Env(env ?? Platform.environment);
  final set = machine['NVIMOS_BACKEND'];
  final homeDir = home ?? machine.home;
  final folders = [
    exeDir ?? File(Platform.resolvedExecutable).parent.path,
    if (homeDir != null) '$homeDir/ws',
  ];
  final candidates = [
    ?set,
    for (final folder in folders)
      for (final name in backendFolders)
        if (File('$folder/$name/plugin/nvimos.lua').existsSync()) Directory('$folder/$name').absolute.path,
  ];
  for (final candidate in candidates) {
    final path = candidate.replaceAll('\\', '/');
    final why = pluginRefusal(path, opened ?? (candidate == set ? null : working));
    if (why == null) return path;
    refused?.call(why);
  }
  return null;
}

/// Why the plugin checkout [plugin] must not be loaded when the repository [opened] is being opened,
/// or null.
String? pluginRefusal(String plugin, String? opened) {
  if (!p.isAbsolute(plugin)) return 'relay plugin $plugin refused: a relative path is read from the working folder';
  if (opened == null || !isInside(plugin, opened)) return null;
  return 'relay plugin $plugin refused: it is inside the repository being opened ($opened)';
}

/// [path] is [folder] or below it, as written or with links resolved.
bool isInside(String path, String folder) {
  String real(String of) {
    try {
      return Directory(of).resolveSymbolicLinksSync();
    } on FileSystemException {
      return of;
    }
  }

  return [path, real(path)].any((a) => [folder, real(folder)].any((b) => p.equals(a, b) || p.isWithin(b, a)));
}

/// The repository [folder] is in: the nearest folder from it upwards with a `.git`, or null. The home
/// folder and the ones above it never count: a dotfiles repository there holds every checkout.
String? repoAround(String folder, {String? home}) {
  final homeDir = home ?? Env.system().home;
  for (var d = Directory(folder).absolute; homeDir == null || !isInside(homeDir, d.path); d = d.parent) {
    if (FileSystemEntity.typeSync('${d.path}/.git') != FileSystemEntityType.notFound) return d.path;
    if (d.parent.path == d.path) break;
  }
  return null;
}

/// [path] as it stands in a `:set` value: a bare space ends the value, and a bare comma starts the
/// next entry of a list.
String optionValue(String path) =>
    path.replaceAllMapped(RegExp(r'[ \t|"]'), (m) => '\\${m[0]}').replaceAll(',', r'\\,');

/// The arguments for a Neovim listening on [address] with the backend plugin loaded
/// after the user's config (which may reset 'runtimepath'), like `make nvim`.
List<String> nvimArgs(String address, String backendDir) => [
  '--listen',
  address,
  '-c',
  'set rtp^=${optionValue(backendDir)}',
  '-c',
  'runtime plugin/nvimos.lua',
];

/// The arguments when no plugin checkout was found: Neovim from PATH, with the user's own config,
/// which provides the relay plugin and its `:NvimosServe` command. The command returns at once, but
/// Neovim keeps running (a window, or a headless loop), so nothing needs to wait.
List<String> nvimFallbackArgs(String address) => ['--listen', address, '-c', 'NvimosServe $address'];

/// How [launchNeovim] starts Neovim.
enum NvimKind {
  /// `nvim` in its own console window.
  console('nvim', 'Neovim'),

  /// `nvim-qt`, the GUI; its embedded nvim gets the arguments after `--`.
  qt('nvim-qt', 'nvim-qt'),

  /// `nvim --headless`, detached from the app: no window, no terminal, and it keeps running after
  /// the app quits. [stopHeadless] ends them.
  headless('nvim', 'headless Neovim');

  const NvimKind(this.exe, this.label);

  final String exe, label;
}

/// nvim-qt's own options, as the user starts it: dark title bar, and the config's stylesheet
/// (`%LOCALAPPDATA%\nvim\nvim-qt.qss`) when it exists.
List<String> qtArgs({Map<String, String>? env, bool Function(String path)? exists}) {
  final local = (env ?? Platform.environment)['LOCALAPPDATA'];
  final qss = local == null ? null : '$local\\nvim\\nvim-qt.qss';
  final has = exists ?? (String p) => File(p).existsSync();
  return ['-platform', 'windows:darkmode=1', if (qss != null && has(qss)) ...['-stylesheet', qss]];
}

/// The command line for [kind]: (executable, arguments). With no [backendDir], the fallback arguments
/// are used. [qt] replaces [qtArgs] (tests).
(String, List<String>) nvimCommand(NvimKind kind, String address, String? backendDir, {List<String>? qt}) {
  final args = backendDir == null ? nvimFallbackArgs(address) : nvimArgs(address, backendDir);
  return switch (kind) {
    // The app has no console: [launchNeovim] starts this one through the shell, which gives it one.
    NvimKind.console => ('nvim', args),
    NvimKind.qt => ('nvim-qt', [...qt ?? qtArgs(), '--', ...args]),
    NvimKind.headless => ('nvim', ['--headless', ...args]),
  };
}

/// Start Neovim as [kind], listening on [address], with the backend plugin when its checkout is found
/// ([findBackendDir]), else the Neovim on PATH with `:NvimosServe`; returns why it could not, or null.
/// [dir] is Neovim's working directory (the project it opens); null keeps the app's own.
/// [log] receives each step as a line: the plugin search, every command as it runs, and what it
/// printed. Headless Neovim's output is piped to the log; a console or nvim-qt window shows its own.
/// [notice] receives a checkout that was refused. [runner], [shell], [env] and [exeDir] replace the
/// machine (tests).
Future<String?> launchNeovim(
  String address, {
  NvimKind kind = NvimKind.console,
  String? dir,
  void Function(String line)? log,
  void Function(String why)? notice,
  ProcessRunner runner = const SystemProcessRunner(),
  ShellLauncher? shell,
  Env? env,
  String? exeDir,
}) async {
  void say(String line) => log?.call(line);
  if (dir != null) say('in $dir');
  try {
    final machine = env ?? Env.system();
    final backend = findBackendDir(
      env: machine.values,
      exeDir: exeDir,
      opened: dir == null ? null : repoAround(dir, home: machine.home) ?? dir,
      working: dir == null ? repoAround(Directory.current.path, home: machine.home) : null,
      refused: (why) {
        say('! $why');
        notice?.call(why);
      },
    );
    say(
      backend != null
          ? 'relay plugin: $backend/plugin/nvimos.lua'
          : 'relay plugin: not found (NVIMOS_BACKEND=${machine['NVIMOS_BACKEND'] ?? '(unset)'}); searched folders '
                'named ${backendFolders.join(' or ')} with plugin/nvimos.lua, in the exe\'s folder and the home ws '
                'folder; starting ${kind.exe} from PATH with :NvimosServe',
    );
    final exe = findOnPath(kind.exe, machine, avoid: [Directory.current.path, dir]);
    if (exe == null) return '${kind.exe} is not on PATH';
    final (_, args) = nvimCommand(kind, address, backend);
    say('> ${[exe, ...args].map(_quoteArg).join(' ')}');
    if (kind == NvimKind.headless) {
      _pipeOutput(await Process.start(exe, args, mode: ProcessStartMode.detachedWithStdio, workingDirectory: dir), say);
      return null;
    }
    if (kind == NvimKind.console) {
      await (shell ?? ShellLauncher.system(runner: runner)).start(exe, args, cwd: dir);
    } else {
      await runner.startDetached(exe, args, cwd: dir);
    }
    say('(${kind.label} opened in its own window; its output is in that window)');
    return null;
  } on ProcessException catch (e) {
    say('! ${e.message}');
    return 'could not start ${kind.exe}: ${e.message}';
  } catch (e) {
    say('! $e');
    return 'could not start ${kind.exe}: $e';
  }
}

/// A loopback port that was free a moment ago: for a Neovim the app starts itself (per directory),
/// so it does not collide with one already listening on 6666.
Future<int> freeLoopbackPort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final p = s.port;
  await s.close();
  return p;
}

String _quoteArg(String s) => s.contains(' ') ? '"$s"' : s;

/// The stdout and stderr lines of a running process, as they come.
/// Used for a detached process ([ProcessStartMode.detachedWithStdio]): its pipes work, but
/// [Process.exitCode] throws [StateError] ("Process is detached"), so the exit is not logged.
void _pipeOutput(Process p, void Function(String line) say) {
  void lines(Stream<List<int>> s, String prefix) => s.transform(utf8.decoder).transform(const LineSplitter()).listen(
    (l) {
      if (l.trim().isNotEmpty) say('$prefix$l');
    },
    onError: (Object _) {},
  );
  lines(p.stdout, '| ');
  lines(p.stderr, '! ');
}

/// The command line that opens [file] at [line] in a new nvim-qt, on its own (no server, no plugin).
List<String> qtOpenArgs(String file, int line, {List<String>? qt}) => [...qt ?? qtArgs(), '--', '+$line', file];

/// Open [file] (absolute) at [line] in a new nvim-qt window; returns why it could not, or null.
Future<String?> openInQt(String file, int line) => startNvimQt(qtOpenArgs(file, line));

/// Start the `nvim-qt` of `PATH` with [args]; returns why it could not, or null. [runner] and [env]
/// replace the machine (tests).
Future<String?> startNvimQt(List<String> args, {ProcessRunner runner = const SystemProcessRunner(), Env? env}) async {
  final exe = findOnPath('nvim-qt', env ?? Env.system(), avoid: [Directory.current.path]);
  if (exe == null) return 'nvim-qt is not on PATH';
  try {
    await runner.startDetached(exe, args);
    return null;
  } on ProcessException catch (e) {
    return 'could not start nvim-qt: ${e.message}';
  }
}

/// PowerShell that stops every `nvim.exe` of this user started with `--headless` and prints how many.
const stopHeadlessScript = r"""
$me = [Environment]::UserName
$p = @(Get-CimInstance Win32_Process -Filter "Name='nvim.exe'" |
  Where-Object { $_.CommandLine -match '--headless' -and (Invoke-CimMethod -InputObject $_ -MethodName GetOwner).User -eq $me })
$p | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
$p.Count
""";

/// Stop every headless Neovim of this user (found in the process list); returns (how many, error).
Future<(int, String?)> stopHeadless() async {
  try {
    final r = await Process.run('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', stopHeadlessScript]);
    if (r.exitCode != 0) return (0, 'could not stop headless Neovim: ${'${r.stderr}'.trim()}');
    return (int.tryParse('${r.stdout}'.trim().split('\n').last.trim()) ?? 0, null);
  } on ProcessException catch (e) {
    return (0, 'could not stop headless Neovim: ${e.message}');
  }
}
