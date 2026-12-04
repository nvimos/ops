// Programs started by name come from PATH only (finding S12): Windows would take them from the working
// folder first, which may be a repository with its own `nvim.exe`. The planted programs here are empty
// files, so nothing of theirs could run; the starts are recorded, not made.
// The planted programs are Windows only: macOS and Linux never look in the working folder for a bare
// name, so there is nothing to plant; their PATH rules are checked on any host (TASK-245).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/editors.dart';
import 'package:nvimos_poc/local/system.dart';
import 'package:nvimos_poc/state/nvim_launcher.dart';

import 'support/fake_system.dart';
import 'support/temp_dirs.dart';

/// Why the planted programs are not tried off Windows (see the top).
final _windowsOnly = Platform.isWindows ? null : 'Windows only: a bare name is never looked up in the working folder';

void main() {
  late String repo, bin, shims;

  setUp(() async {
    if (!Platform.isWindows) return;
    final root = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_path_')).absolute.path;
    repo = '$root\\repo';
    bin = '$root\\bin';
    shims = '$root\\shims';
    for (final file in [
      for (final name in ['nvim.exe', 'nvim-qt.exe', 'code.exe']) '$repo\\$name',
      '$bin\\nvim.exe',
      '$bin\\nvim-qt.exe',
      '$bin\\code.exe',
      '$shims\\nvim-qt.bat',
      '$shims\\code.cmd',
    ]) {
      await File(file).create(recursive: true);
    }
  });

  /// Run [body] with the repository as the working folder.
  Future<T> inRepo<T>(Future<T> Function() body) async {
    final before = Directory.current;
    Directory.current = repo;
    try {
      return await body();
    } finally {
      Directory.current = before;
    }
  }

  /// PATH with what would find the repository's programs in front of the real folder.
  Env machine({String? real}) => Env({'PATH': ['.', '', 'repo', repo, '"$repo\\"', ?real].join(';')});

  test('macOS and Linux split at colons, add no extension and skip relative entries', () {
    const env = Env({'PATH': '.::relative:/repo:/usr/bin'}, isWindows: false);
    expect(findOnPath('nvim', env, exists: (_) => true), '/repo/nvim');
    expect(findOnPath('nvim', env, avoid: ['/repo/'], exists: (_) => true), '/usr/bin/nvim');
  });

  group('findOnPath', skip: _windowsOnly, () {
    test('only absolute entries count, and none that is the working or the opened folder', () async {
      await inRepo(() async {
        expect(findOnPath('nvim', machine(real: bin), avoid: [repo.toUpperCase()]), '$bin\\nvim.exe');
        expect(findOnPath('nvim', machine(), avoid: [repo.replaceAll(r'\', '/')]), isNull);
      });
    });

    test('.exe only by default: an earlier batch file does not hide it, as for Process.start', () {
      final env = Env({'PATH': '$shims;$bin'});
      expect(findOnPath('nvim-qt', env), '$bin\\nvim-qt.exe');
      expect(findOnPath('nvim-qt', env, extensions: programExtensions), '$shims\\nvim-qt.bat');
      expect(findOnPath('nvim-qt', Env({'PATH': shims})), isNull);
    });

    test('a folder of the same name is no program; a name with a dot is taken as it is', () async {
      await Directory('$shims\\nvim.exe').create();
      expect(findOnPath('nvim', Env({'PATH': '$shims;$bin'})), '$bin\\nvim.exe');
      expect(findOnPath('code.cmd', Env({'PATH': '$bin;$shims'})), '$shims\\code.cmd');
    });
  });

  group('from inside a repository with its own programs', skip: _windowsOnly, () {
    test('every Neovim start takes the one on PATH', () async {
      for (final kind in [NvimKind.console, NvimKind.qt]) {
        final runner = FakeRunner();
        final shell = FakeLauncher();
        final failed = await inRepo(
          () => launchNeovim(
            '127.0.0.1:1',
            kind: kind,
            dir: repo,
            runner: runner,
            shell: shell,
            env: machine(real: bin),
          ),
        );
        expect(failed, isNull, reason: kind.name);
        final started = kind == NvimKind.qt ? runner.calls.single.exe : shell.calls.single.$2;
        expect(started, '$bin\\${kind.exe}.exe');
      }
    });

    test('with none on PATH nothing starts, headless included', () async {
      for (final kind in NvimKind.values) {
        final runner = FakeRunner();
        final shell = FakeLauncher();
        final failed = await inRepo(
          () => launchNeovim('127.0.0.1:1', kind: kind, dir: repo, runner: runner, shell: shell, env: machine()),
        );
        expect(failed, '${kind.exe} is not on PATH');
        expect([...runner.calls, ...shell.calls], isEmpty);
      }
    });

    test('open in nvim-qt starts the one on PATH, or says there is none', () async {
      final runner = FakeRunner();
      expect(await inRepo(() => startNvimQt(['f.txt'], runner: runner, env: machine())), 'nvim-qt is not on PATH');
      expect(runner.calls, isEmpty);
      expect(await inRepo(() => startNvimQt(['f.txt'], runner: runner, env: machine(real: bin))), isNull);
      expect(runner.calls.single.line, '$bin\\nvim-qt.exe f.txt');
    });

    test('editor and terminal detection skip them; an .exe is preferred to an earlier shim', () async {
      await inRepo(() async {
        expect(await Editors.whichOnPath(machine())('code'), isNull);
        expect(await Editors.whichOnPath(Env({'PATH': '$repo;$shims;$bin'}))('code'), '$bin\\code.exe');
        expect(await Editors.whichOnPath(Env({'PATH': '$repo;$shims'}))('code'), '$shims\\code.cmd');
      });
    });

    test('a detached start by name never takes the working folder\'s program', () async {
      // The real runner and the real PATH, on a name nothing there has.
      await File('$repo\\zz_nvimos_planted.exe').create();
      await inRepo(
        () => expectLater(
          const SystemProcessRunner().startDetached('zz_nvimos_planted', const [], cwd: repo),
          throwsA(isA<ProcessException>().having((e) => e.message, 'message', contains('not on PATH'))),
        ),
      );
    });
  });
}
