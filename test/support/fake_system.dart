import 'dart:convert';
import 'dart:io';

import 'package:nvimos_poc/local/shell_launcher.dart';
import 'package:nvimos_poc/local/system.dart';

/// One call a [FakeRunner] saw.
class RunCall {
  const RunCall(this.exe, this.args, {this.cwd, this.stdin, this.environment, this.detached = false});

  final String exe;
  final List<String> args;
  final String? cwd;
  final String? stdin;
  final Map<String, String>? environment;
  final bool detached;

  /// The arguments from git's subcommand on: without the leading `-c x=y` pairs.
  List<String> get git {
    var i = 0;
    while (i + 1 < args.length && args[i] == '-c') {
      i += 2;
    }
    return args.sublist(i);
  }

  /// `exe arg arg`, for assertions.
  String get line => [exe, ...args].join(' ');

  @override
  String toString() => line;
}

/// Answers every process from [answer]; records each call in [calls]. An
/// answer of null means "cannot be started" (a [ProcessException]).
class FakeRunner implements ProcessRunner {
  FakeRunner([ProcessOutput? Function(RunCall call)? answer])
      : answer = answer ?? ((_) => const ProcessOutput(0));

  ProcessOutput? Function(RunCall call) answer;
  final List<RunCall> calls = [];

  @override
  Future<ProcessOutput> run(
    String exe,
    List<String> args, {
    String? cwd,
    String? stdin,
    Encoding encoding = systemEncoding,
    Map<String, String>? environment,
    Duration? timeout,
  }) async {
    final call = RunCall(exe, args, cwd: cwd, stdin: stdin, environment: environment);
    calls.add(call);
    final out = answer(call);
    if (out == null) throw ProcessException(exe, args, 'not found', 2);
    return out;
  }

  @override
  Future<void> startDetached(String exe, List<String> args, {String? cwd}) async {
    final call = RunCall(exe, args, cwd: cwd, detached: true);
    calls.add(call);
    if (answer(call) == null) throw ProcessException(exe, args, 'not found', 2);
  }
}

/// A file system made of [dirs] (path to children) and [existing] paths.
/// Paths use forward slashes; a listing of an unknown directory throws, as an
/// unreadable one would.
class FakeLister implements DirectoryLister {
  FakeLister({Map<String, List<DirEntry>>? dirs, Set<String>? existing})
      : dirs = dirs ?? {},
        existing = existing ?? {};

  final Map<String, List<DirEntry>> dirs;
  final Set<String> existing;
  final List<String> listed = [];

  static String _clean(String path) => path.replaceAll(r'\', '/');

  @override
  Future<List<DirEntry>> list(String path) async {
    final clean = _clean(path);
    listed.add(clean);
    final found = dirs[clean];
    if (found == null) throw FileSystemException('cannot list', path);
    return found;
  }

  @override
  Future<bool> exists(String path) async {
    final clean = _clean(path);
    return existing.contains(clean) || dirs.containsKey(clean);
  }
}

/// The Windows shell's delete, recorded instead of done. [code] is what it
/// answers: 0 is done.
class FakeShell {
  FakeShell([this.code = 0]);

  int code;
  final List<({List<String> paths, bool recycle})> calls = [];

  Future<int> call(List<String> paths, {required bool recycle}) async {
    calls.add((paths: paths, recycle: recycle));
    return code;
  }
}

/// The system's shell, recorded instead of used: nothing opens. [failure], when set, is why nothing
/// was started.
class FakeLauncher implements ShellLauncher {
  FakeLauncher({this.failure});

  final String? failure;

  /// `(what, target, args, cwd)` of each call.
  final List<(String, String, List<String>, String?)> calls = [];

  @override
  Future<void> openUrl(String url) => _record('url', url);

  @override
  Future<void> openFolder(String folder) => _record('folder', folder);

  @override
  Future<void> openFile(String file, {bool program = false}) => _record(program ? 'program' : 'file', file);

  @override
  Future<void> start(String exe, List<String> args, {String? cwd}) => _record('start', exe, args, cwd);

  Future<void> _record(String what, String target, [List<String> args = const [], String? cwd]) async {
    calls.add((what, target, args, cwd));
    if (failure != null) throw ProcessException(target, args, failure!);
  }
}
