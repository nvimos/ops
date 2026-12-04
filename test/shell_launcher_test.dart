/// The one door to the system's shell (OpenSpec change `ops-security-posture`, S5). Nothing here
/// starts a program: the native call and the processes are fakes.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/editors.dart';
import 'package:nvimos_poc/local/file_manager.dart';
import 'package:nvimos_poc/local/shell_launcher.dart';
import 'package:nvimos_poc/local/system.dart';
import 'package:nvimos_poc/state/nvim_launcher.dart';
import 'package:nvimos_poc/state/repos.dart' as repos;

import 'support/fake_system.dart';
import 'support/temp_dirs.dart';

typedef Executed = ({String file, String? parameters, String? directory, String verb});

/// A Windows launcher over a recorded `ShellExecuteW` that answers [codes] in turn (then done), on a
/// machine whose files are [files].
(WindowsShellLauncher, List<Executed>) windows({Set<String> files = const {}, List<int> codes = const []}) {
  final calls = <Executed>[];
  final launcher = WindowsShellLauncher(
    env: const Env({'PATH': r'.;relative;C:\nvim\bin;"C:\Program Files\VS Code\bin";C:\Windows\System32\'}),
    exists: files.contains,
    execute: (file, {parameters, directory, verb = 'open'}) async {
      calls.add((file: file, parameters: parameters, directory: directory, verb: verb));
      return calls.length <= codes.length ? codes[calls.length - 1] : 42;
    },
  );
  return (launcher, calls);
}

Matcher refused(String why) => throwsA(isA<ProcessException>().having((e) => e.message, 'message', contains(why)));

void main() {
  const nvim = r'C:\nvim\bin\nvim.exe';
  const code = r'C:\Program Files\VS Code\bin\code.cmd';

  group('quoteArgument', () {
    test('a plain word stays as it is, & and | included: no shell reads them', () {
      for (final word in ['--listen', '127.0.0.1:6666', r'C:\a&b\x', 'a^b', '%PATH%']) {
        expect(quoteArgument(word), word);
      }
    });

    test('spaces, quotes and trailing backslashes are written for the C runtime', () {
      expect(quoteArgument(r'C:\a & b\f.txt'), r'"C:\a & b\f.txt"');
      expect(quoteArgument(''), '""');
      expect(quoteArgument(r'say "hi"'), r'"say \"hi\""');
      expect(quoteArgument('a b\\'), '"a b\\\\"');
      expect(quoteArgument(r'x\"y'), r'"x\\\"y"');
      expect(quoteArgument('a,b'), '"a,b"');
    });
  });

  group('start', () {
    test('a program in a folder named a & b: one call, the folder only as the directory', () async {
      final (launcher, calls) = windows(files: {nvim});
      await launcher.start('nvim', ['--listen', '127.0.0.1:1', '-c', r'set rtp^=C:\a&b'], cwd: 'C:/work/a & b');
      expect(calls.single, (
        file: nvim,
        parameters: r'--listen 127.0.0.1:1 -c "set rtp^=C:\a&b"',
        directory: r'C:\work\a & b',
        verb: 'open',
      ));
    });

    test('a path with & and spaces is the file itself, never part of a command line', () async {
      final (launcher, calls) = windows();
      await launcher.start(r'C:\a & b\tool.exe', const []);
      expect(calls.single.file, r'C:\a & b\tool.exe');
      expect(calls.single.parameters, isNull);
    });

    test('a bare name comes from PATH, never from the working or a relative folder', () async {
      final (launcher, calls) = windows(files: {r'.\nvim.exe', r'relative\nvim.exe', r'C:\work\repo\nvim.exe'});
      await expectLater(launcher.start('nvim', const [], cwd: r'C:\work\repo'), refused('not on PATH'));
      expect(calls, isEmpty);
    });

    test('a batch shim takes spaces, and its own folder may have parentheses', () async {
      const shim = r'C:\Program Files (x86)\tool\tool.cmd';
      final (launcher, calls) = windows(files: {code});
      await launcher.start('code', ['--goto', r'C:\x y\f.dart:3']);
      await launcher.start(shim, [r'C:\x\f.dart']);
      expect(calls.first.file, code);
      expect(calls.first.parameters, r'--goto "C:\x y\f.dart:3"');
      expect(calls.last.file, shim);
    });

    test('a batch shim is refused every character cmd acts on, in an argument or its path', () async {
      final (launcher, calls) = windows();
      for (final c in ['&', '|', '<', '>', '^', '(', ')', '%', '!', '"', '\n']) {
        await expectLater(launcher.start(code, ['C:\\x\\a${c}calc']), refused('batch file'), reason: c);
      }
      for (final shim in [r'C:\a & b\x.cmd', r'C:\%OS%\x.bat', r'C:\a^b\x.CMD', r'C:\a&b\x.cmd. ']) {
        await expectLater(launcher.start(shim, const []), refused('batch file'), reason: shim);
      }
      expect(calls, isEmpty);
    });

    test('a shell error code is a failure in words', () async {
      final (launcher, _) = windows(codes: [5]);
      await expectLater(launcher.start(r'C:\x.exe', const []), refused('access was denied'));
    });
  });

  group('open', () {
    test('a URL goes as it is', () async {
      final (launcher, calls) = windows();
      await launcher.openUrl('https://example.com/?a=1&b=2');
      expect(calls.single.file, 'https://example.com/?a=1&b=2');
      expect(calls.single.parameters, isNull);
    });

    test('a folder ends in a backslash, so no program beside it is taken for it', () async {
      final (launcher, calls) = windows();
      await launcher.openFolder('C:/work/a & b');
      await launcher.openFolder(r'D:\');
      expect(calls.map((c) => c.file), [r'C:\work\a & b\', r'D:\']);
    });

    test('a file opens in its folder; with no program for it, the Open with chooser', () async {
      final (launcher, calls) = windows(codes: [31]);
      await launcher.openFile('C:/a & b/x.zzz');
      expect(calls.map((c) => (c.file, c.directory, c.verb)), [
        (r'C:\a & b\x.zzz', r'C:\a & b\', 'open'),
        (r'C:\a & b\x.zzz', r'C:\a & b\', 'openas'),
      ]);
    });

    test('a name Windows could complete to another file is refused', () async {
      final (launcher, calls) = windows(files: {r'C:\r\doc', r'C:\r\doc.cmd'});
      for (final file in [r'C:\r\doc', r'C:\r\a.pdf ', r'C:\r\a.']) {
        await expectLater(launcher.openFile(file), refused('another file'), reason: file);
      }
      await expectLater(launcher.openFile(r'C:\a&calc\run.bat', program: true), refused('batch file'));
      expect(calls, isEmpty);
      await launcher.openFile(r'C:\r\LICENSE');
      expect(calls, hasLength(1), reason: 'nothing beside it');
    });
  });

  test('macOS and Linux: open and xdg-open, a program started as it is', () async {
    final runner = FakeRunner();
    final linux = DesktopShellLauncher(env: const Env({}, isWindows: false), runner: runner);
    await linux.openUrl('https://x.test');
    await linux.openFolder('/a & b');
    await linux.openFile('/a/run', program: true);
    await linux.start('nvim', ['x'], cwd: '/a');
    await DesktopShellLauncher(env: const Env({}, isWindows: false, isMacOS: true), runner: runner).openFile('/f');
    expect(runner.calls.map((c) => c.line), [
      'xdg-open https://x.test',
      'xdg-open /a & b',
      '/a/run',
      'nvim x',
      'open /f',
    ]);
  });

  group('callers', () {
    const folder = r'C:\work\a & b';

    test('a batch editor starts through the launcher; a refusal names the editor', () async {
      final runner = FakeRunner();
      final shell = FakeLauncher();
      Editors editors(ShellLauncher shell) => Editors(
        savedCommand: () => '"$code" {file}',
        which: (_) async => null,
        gitEditor: () async => null,
        nvimQtCandidates: () async => const [],
        runner: runner,
        shell: shell,
        env: const Env({}),
      );

      await editors(shell).open(file: '$folder\\f.txt');
      final (what, exe, args, _) = shell.calls.single;
      expect((what, exe), ('start', code));
      expect(args, ['$folder\\f.txt']);
      expect(runner.calls, isEmpty, reason: 'only the editor, through the launcher');

      await expectLater(
        editors(windows().$1).open(file: '$folder\\f.txt'),
        throwsA(isA<EditorException>().having((e) => e.message, 'message', contains('batch file'))),
      );
      await editors(shell).openFolderInSystem(folder);
      expect(shell.calls.last.$1, 'folder');
    });

    /// The folder named a & b, written for this system.
    final here = onHost(folder, '/work/a & b');

    test('New Neovim per directory starts only nvim, in the folder named a & b', () async {
      final relay = onHost('C:/relay', '/relay');
      final shell = FakeLauncher();
      await repos.launchNeovim(here, '127.0.0.1:1', relay, shell: shell);
      final (what, exe, args, cwd) = shell.calls.single;
      expect((what, exe, cwd), ('start', 'nvim', here));
      expect(args, nvimArgs('127.0.0.1:1', relay));
    });

    /// This machine with nvim and nvim-qt in one folder of PATH, and the path of each.
    Future<(Env, String Function(String))> installed() async {
      final bin = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_shell_')).absolute.path;
      String program(String name) => '$bin${Platform.pathSeparator}${exeName(name)}';
      for (final name in ['nvim', 'nvim-qt']) {
        await File(program(name)).create();
      }
      return (Env({'PATH': bin}, isWindows: Platform.isWindows, isMacOS: Platform.isMacOS), program);
    }

    test('Start Neovim in a console asks the launcher for nvim, nvim-qt starts directly', () async {
      final (env, program) = await installed();
      final runner = FakeRunner();
      final shell = FakeLauncher();
      expect(await launchNeovim('127.0.0.1:1', dir: here, runner: runner, shell: shell, env: env), isNull);
      final (what, exe, args, cwd) = shell.calls.single;
      expect((what, exe, cwd), ('start', program('nvim'), here));
      expect(args, containsAllInOrder(['--listen', '127.0.0.1:1']));
      expect(runner.calls, isEmpty, reason: 'no where: it looks in the working folder first');

      expect(
        await launchNeovim('127.0.0.1:1', kind: NvimKind.qt, dir: here, runner: runner, shell: shell, env: env),
        isNull,
      );
      expect((runner.calls.single.exe, runner.calls.single.cwd), (program('nvim-qt'), here));
      expect(shell.calls, hasLength(1));
    });

    test('a start the launcher refuses is the answer', () async {
      final (env, _) = await installed();
      final shell = FakeLauncher(failure: 'no');
      final failed = await launchNeovim('127.0.0.1:1', runner: FakeRunner(), shell: shell, env: env);
      expect(failed, 'could not start nvim: no');
    });

    test('the file manager passes a file on disk to the launcher', () async {
      final dir = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_shell_'));
      final file = await File('${dir.path}/a & b.txt').create();
      final shell = FakeLauncher();
      await FileManager(shell: shell).launch(file.path);
      expect(shell.calls.single.$2, file.path);
      await expectLater(FileManager(shell: shell).launch('${dir.path}/gone'), throwsA(isA<FileManagerException>()));
    });

    test('no source starts anything through cmd', () async {
      final shelled = RegExp(r'''\b(run|start|startDetached)\(\s*'cmd(\.exe)?'|'/c'|runInShell:\s*true''');
      final found = [
        await for (final entity in Directory('lib').list(recursive: true))
          if (entity is File && entity.path.endsWith('.dart') && shelled.hasMatch(await entity.readAsString()))
            entity.path,
      ];
      expect(found, isEmpty);
    });
  });
}
