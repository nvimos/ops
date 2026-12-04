import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/nvim_launcher.dart';
import 'support/temp_dirs.dart';

void main() {
  test('findBackendDir takes NVIMOS_BACKEND first', () {
    final set = onHost(r'C:\x\backend', '/x/backend');
    expect(findBackendDir(env: {'NVIMOS_BACKEND': set}, exeDir: onHost(r'C:\none', '/none')), onHost('C:/x/backend', set));
  });

  group('findBackendDir', () {
    late String root;

    setUp(() async {
      root = (await Directory.systemTemp.createTemp('nvimos_launch_')).absolute.path;
      keepForCleanup(Directory(root));
    });

    /// A checkout at [folder] under the temp root, as the app names it.
    Future<String> plugin(String folder) async {
      await File('$root/$folder/plugin/nvimos.lua').create(recursive: true);
      return '$root/$folder'.replaceAll(r'\', '/');
    }

    String? find({Map<String, String> env = const {}, String exe = 'app', String? opened, String? working,
        List<String>? refused}) => findBackendDir(
      env: env,
      exeDir: '$root/$exe',
      home: '$root/home',
      opened: opened == null ? null : '$root/$opened',
      working: working == null ? null : '$root/$working',
      refused: refused?.add,
    );

    test('finds a checkout in the exe folder, then in the home ws folder', () async {
      final ws = await plugin('home/ws/nvimos-poc-backend');
      expect(find(), ws);
      expect(find(exe: 'elsewhere'), ws);
      final beside = await plugin('app/relay');
      expect(find(), beside);
    });

    test('skips a relay folder without the plugin', () async {
      await Directory('$root/app/nvimos-relay').create(recursive: true);
      expect(find(), isNull);
      final clone = await plugin('app/relay');
      expect(find(), clone);
    });

    test('walks neither up from the exe nor from the home ws folder', () async {
      await plugin('ops/relay');
      await plugin('home/relay');
      await plugin('relay');
      expect(find(exe: 'ops/build/Release'), isNull);
    });

    test('passes over a checkout inside the opened repository, and says which', () async {
      await plugin('app/relay');
      final real = await plugin('home/ws/nvimos-relay');
      final refused = <String>[];
      expect(find(opened: 'app', refused: refused), real);
      expect(refused.single, allOf(contains('app/relay'), contains('inside the repository being opened')));
    });

    test('NVIMOS_BACKEND inside the opened repository, or relative, is refused', () async {
      final own = await plugin('repo/relay');
      final refused = <String>[];
      expect(find(env: {'NVIMOS_BACKEND': own}, opened: 'repo', refused: refused), isNull);
      expect(find(env: {'NVIMOS_BACKEND': 'relay'}, refused: refused), isNull);
      expect(refused, [contains('inside the repository'), contains('relative path')]);
    });

    test('the repository around the working folder refuses a found checkout, not NVIMOS_BACKEND', () async {
      final beside = await plugin('home/ws/relay');
      expect(find(working: 'home/ws/relay'), isNull);
      expect(find(env: {'NVIMOS_BACKEND': beside}, working: 'home/ws/relay'), beside);
    });

    test('a link into the opened repository is inside it too', () async {
      await plugin('repo/relay');
      await Directory('$root/home/ws').create(recursive: true);
      final link = Link('$root/home/ws/relay');
      await link.create('$root/repo/relay');
      addTearDown(link.delete);
      expect(find(opened: 'repo'), isNull);
    });

    test('isInside: the folder itself and below, in any case; not a sibling', () {
      expect(isInside(r'C:\Work\Repo\relay', 'c:/work/repo'), isTrue);
      expect(isInside(r'C:\work\repo', r'C:\work\repo' '\\'), isTrue);
      expect(isInside(r'C:\work\repo-two', r'C:\work\repo'), isFalse);
      expect(isInside(r'C:\work\repo\..\other', r'C:\work\repo'), isFalse);
    }, testOn: 'windows');

    test('repoAround: the nearest .git upwards, never the home folder or above', () async {
      await Directory('$root/home/ws/app/.git').create(recursive: true);
      await Directory('$root/home/ws/app/lib').create(recursive: true);
      await Directory('$root/home/.git').create(recursive: true);
      await Directory('$root/home/plain').create(recursive: true);
      String? around(String folder) => repoAround('$root/$folder', home: '$root/home');
      expect(isInside(around('home/ws/app/lib')!, '$root/home/ws/app'), isTrue);
      expect(around('home/plain'), isNull);
      expect(around('home'), isNull);
    });
  });

  test('nvimArgs listens and loads the plugin after the config, like make nvim', () {
    expect(nvimArgs('127.0.0.1:6666', 'C:/b'), [
      '--listen',
      '127.0.0.1:6666',
      '-c',
      'set rtp^=C:/b',
      '-c',
      'runtime plugin/nvimos.lua',
    ]);
  });

  test('nvimCommand: console is nvim itself, nvim-qt passes args after --, headless detached', () {
    final args = nvimArgs('127.0.0.1:1', 'C:/b');
    List<String> cmd(NvimKind k) {
      final (exe, a) = nvimCommand(k, '127.0.0.1:1', 'C:/b', qt: ['-qt']);
      return [exe, ...a];
    }

    expect(cmd(NvimKind.console), ['nvim', ...args]);
    expect(cmd(NvimKind.qt), ['nvim-qt', '-qt', '--', ...args]);
    expect(cmd(NvimKind.headless), ['nvim', '--headless', ...args]);
  });

  test('nvimCommand without a checkout: PATH nvim listens and runs :NvimosServe, no plugin path', () {
    final (exe, a) = nvimCommand(NvimKind.headless, '127.0.0.1:6666', null);
    expect(exe, 'nvim');
    expect(a, ['--headless', '--listen', '127.0.0.1:6666', '-c', 'NvimosServe 127.0.0.1:6666']);
  });

  test('qtArgs: dark mode, and the config stylesheet when it exists', () {
    final env = {'LOCALAPPDATA': r'C:\Users\u\AppData\Local'};
    expect(qtArgs(env: env, exists: (_) => true), [
      '-platform',
      'windows:darkmode=1',
      '-stylesheet',
      r'C:\Users\u\AppData\Local\nvim\nvim-qt.qss',
    ]);
    expect(qtArgs(env: env, exists: (_) => false), ['-platform', 'windows:darkmode=1']);
  });

  test('qtOpenArgs: the file at its line, after the nvim-qt options', () {
    expect(qtOpenArgs('C:/m/backlog/t.md', 3, qt: ['-qt']), ['-qt', '--', '+3', 'C:/m/backlog/t.md']);
  });

  test('stopHeadlessScript only matches headless nvim.exe of this user', () {
    expect(stopHeadlessScript, contains("Name='nvim.exe'"));
    expect(stopHeadlessScript, contains("-match '--headless'"));
    expect(stopHeadlessScript, contains('GetOwner'));
  });
}
