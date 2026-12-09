/// TASK-160 as the user changed it (2026-12-04): in a local folder the editor actions open the editor
/// Settings names (nvim-qt, …) at the line, and folders go to the system's opener. No real process
/// starts: the runner and the shell launcher are fakes.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/editors.dart';
import 'package:nvimos_poc/local/external_editor.dart';
import 'package:nvimos_poc/local/shell_launcher.dart';
import 'package:nvimos_poc/local/system.dart';
import 'package:nvimos_poc/state/session.dart';

import 'support/fake_system.dart';
import 'support/temp_dirs.dart';

/// A shell launcher that only records what it was asked to open.
class RecordingShell implements ShellLauncher {
  final List<String> calls = [];

  @override
  Future<void> openFolder(String folder) async => calls.add('folder $folder');

  @override
  Future<void> openFile(String file, {bool program = false}) async => calls.add('file $file');

  @override
  Future<void> openUrl(String url) async => calls.add('url $url');

  @override
  Future<void> start(String exe, List<String> args, {String? cwd}) async => calls.add('start $exe ${args.join(' ')}');
}

/// The editors of a machine where only the saved command [saved] counts.
Editors editorsWith(String? saved, {required ProcessRunner runner, ShellLauncher? shell, Env env = const Env({})}) =>
    Editors(
      savedCommand: () => saved,
      which: (_) async => null,
      exists: (_) async => false,
      gitEditor: () async => null,
      nvimQtCandidates: () async => const [],
      env: env,
      runner: runner,
      shell: shell ?? RecordingShell(),
    );

void main() {
  const nvimQt = 'nvim-qt -- +{line} {file}';

  test('a local session opens the file in the editor Settings names, at the line', () async {
    final runner = FakeRunner();
    final s = Session();
    addTearDown(s.dispose);
    s.editor = ExternalEditor(editorsWith(nvimQt, runner: runner), root: 'C:/r');

    expect(await s.runEditor((e) => e.open('lib/a.dart', 12)), isNull);
    expect(runner.calls.map((c) => c.line), ['nvim-qt -- +12 C:/r/lib/a.dart']);
    expect(runner.calls.single.detached, isTrue);
    expect(s.editorWord, 'editor', reason: 'the buttons say "Open in editor", not Neovim');
  });

  test('a file as of a revision opens as a copy named after the revision, at the line', () async {
    final scratch = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_show_'));
    final runner = FakeRunner();
    final asked = <String>[];
    final ed = ExternalEditor(
      editorsWith(nvimQt, runner: runner),
      root: 'C:/r',
      scratch: scratch,
      revisionText: (rev, path) async {
        asked.add('$rev:$path');
        return 'old text\n';
      },
    );

    await ed.show('origin/main~1', 'lib/a.dart', 4);
    final copy = ExternalEditor.revisionCopyPath(scratch.path, 'origin/main~1', 'lib/a.dart');
    expect(asked, ['origin/main~1:lib/a.dart']);
    expect(File(copy).readAsStringSync(), 'old text\n');
    expect(copy, endsWith('/ops-show/origin_main_1/lib/a.dart'));
    expect(runner.calls.map((c) => c.line), ['nvim-qt -- +4 $copy']);
  });

  test('a path that climbs out stays inside the scratch folder', () {
    expect(ExternalEditor.revisionCopyPath('/t', 'HEAD', '../../etc/passwd'), '/t/ops-show/HEAD/etc/passwd');
  });

  test('no editor set, or one that cannot start: a message the UI shows, not a throw', () async {
    final s = Session();
    addTearDown(s.dispose);
    // Linux with nothing on PATH and nothing saved: no Notepad to fall back on.
    final none = FakeRunner();
    s.editor = ExternalEditor(editorsWith(null, runner: none, env: const Env({}, isWindows: false)), root: '/r');
    expect(await s.runEditor((e) => e.open('a.txt', 1)), 'No editor is set. Pick one in Settings.');
    expect(none.calls, isEmpty);

    s.editor = ExternalEditor(editorsWith(nvimQt, runner: FakeRunner((_) => null)), root: 'C:/r');
    expect(await s.runEditor((e) => e.open('a.txt', 1)), startsWith('Could not start the editor '));
  });

  test('a failed start names the program and Windows\' reason, without the engine\'s source position', () {
    final error = ProcessException(
      r'C:\tools\nvim-qt.exe',
      const [],
      'The system cannot find the file specified (at ../../../flutter/third_party/dart/runtime/bin/process_win.cc:593)',
      2,
    );
    expect(
      startFailure('the editor', r'C:\tools\nvim-qt.exe', error),
      'Could not start the editor nvim-qt.exe: The system cannot find the file specified',
    );
    expect(startReason(ProcessException('x', const [], 'not found', 2)), 'not found');
  });

  test('a folder goes to the system opener, or to the editor when Settings says so', () async {
    final shell = RecordingShell();
    final runner = FakeRunner();
    final editors = editorsWith('nvim-qt {file}', runner: runner, shell: shell);

    await editors.openFolderAs('C:/r/lib', inEditor: false);
    expect(shell.calls, ['folder C:/r/lib']);
    expect(runner.calls, isEmpty);

    await editors.openFolderAs('C:/r/lib', inEditor: true);
    expect(runner.calls.map((c) => c.line), ['nvim-qt C:/r/lib']);
  });

  test('the system opener per platform: Explorer on Windows, xdg-open on Linux, open on macOS', () async {
    expect(ShellLauncher.system(env: const Env({})), isA<WindowsShellLauncher>());

    final linux = FakeRunner();
    await editorsWith(null, runner: linux, shell: ShellLauncher.system(env: const Env({}, isWindows: false), runner: linux))
        .openFolderInSystem('/home/u/r');
    expect(linux.calls.map((c) => c.line), ['xdg-open /home/u/r']);

    final mac = FakeRunner();
    const macEnv = Env({}, isWindows: false, isMacOS: true);
    await editorsWith(null, runner: mac, shell: ShellLauncher.system(env: macEnv, runner: mac)).openFolderInSystem('/Users/u/r');
    expect(mac.calls.map((c) => c.line), ['open /Users/u/r']);
  });

  test('a folder the opener cannot start is a message too', () async {
    final runner = FakeRunner((_) => null);
    final editors = editorsWith(null, runner: runner, shell: ShellLauncher.system(env: const Env({}, isWindows: false), runner: runner));
    await expectLater(editors.openFolderInSystem('/x'), throwsA(isA<EditorException>()));
  });
}
