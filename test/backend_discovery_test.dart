// Starting Neovim from inside a repository that brings its own relay plugin (3.6, finding S12).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/system.dart';
import 'package:nvimos_poc/state/nvim_launcher.dart';
import 'package:nvimos_poc/state/repos.dart' as repos;

import 'support/fake_system.dart';
import 'support/temp_dirs.dart';

void main() {
  late String root, repo, real;
  late Env env;

  setUp(() async {
    root = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_find_')).absolute.path.replaceAll(r'\', '/');
    repo = '$root/sample';
    real = '$root/home/ws/nvimos-relay';
    for (final file in ['$repo/relay/plugin/nvimos.lua', '$real/plugin/nvimos.lua', '$root/bin/${exeName('nvim')}']) {
      await File(file).create(recursive: true);
    }
    await Directory('$repo/.git').create();
    env = Env({'PATH': '$root/bin', 'USERPROFILE': '$root/home', 'HOME': '$root/home'},
        isWindows: Platform.isWindows, isMacOS: Platform.isMacOS);
  });

  /// Start (a fake) Neovim; returns the Log, the notices and the arguments it got.
  Future<(List<String>, List<String>, List<String>)> launch({String? dir, Env? machine, String? exeDir}) async {
    final log = <String>[], notices = <String>[];
    final shell = FakeLauncher();
    final failed = await launchNeovim(
      '127.0.0.1:1',
      dir: dir,
      log: log.add,
      notice: notices.add,
      runner: FakeRunner(),
      shell: shell,
      env: machine ?? env,
      exeDir: exeDir ?? '$root/app',
    );
    expect(failed, isNull);
    return (log, notices, shell.calls.single.$3);
  }

  /// Run [body] with [folder] as the working folder.
  Future<T> from<T>(String folder, Future<T> Function() body) async {
    final before = Directory.current;
    Directory.current = folder;
    try {
      return await body();
    } finally {
      Directory.current = before;
    }
  }

  test("the repository's relay is not loaded from the working or opened folder; the Log names the real one", () async {
    for (final dir in [repo, null]) {
      final (log, notices, args) = await from(repo, () => launch(dir: dir));
      expect(args.join(' '), contains(real), reason: 'dir $dir');
      expect(args.join(' '), isNot(contains('$repo/relay')));
      expect(log, contains('relay plugin: $real/plugin/nvimos.lua'));
      expect(notices, isEmpty, reason: 'it is never looked at');
    }
  });

  test("NVIMOS_BACKEND pointing into the opened repository is refused with a notice", () async {
    final named = Env({...env.values, 'NVIMOS_BACKEND': '$repo/relay'}, isWindows: env.isWindows, isMacOS: env.isMacOS);
    final (log, notices, args) = await launch(dir: repo, machine: named);
    expect(notices.single, allOf(contains('$repo/relay'), contains('inside the repository being opened')));
    expect(log, contains('! ${notices.single}'));
    expect(log, contains('relay plugin: $real/plugin/nvimos.lua'));
    expect(args.join(' '), isNot(contains('$repo/relay')));
  });

  test('with no other checkout, Neovim starts without a plugin path', () async {
    await Directory(real).delete(recursive: true);
    final (log, notices, args) = await launch(dir: repo, exeDir: repo);
    expect(notices.single, contains('inside the repository'));
    expect(args, nvimFallbackArgs('127.0.0.1:1'));
    expect(log.join('\n'), contains('relay plugin: not found'));
  });

  test("a new Neovim per directory refuses a plugin root inside that directory's repository", () async {
    final shell = FakeLauncher();
    await expectLater(
      repos.launchNeovim(repo, '127.0.0.1:1', '$repo/relay', shell: shell),
      throwsA(isA<repos.PluginRefused>().having((e) => '$e', 'text', contains('inside the repository'))),
    );
    expect(shell.calls, isEmpty);
    await repos.launchNeovim(repo, '127.0.0.1:1', real, shell: shell);
    expect(shell.calls, hasLength(1));
  });
}
