import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart' show addTearDown, fail;
import 'package:nvimos_poc/rpc/client.dart';
import 'package:nvimos_poc/state/nvim_launcher.dart';

import 'repo_template.dart';
import 'temp_dirs.dart';

/// Check that the backend plugin is available and fail the test if not.
/// Returns the backend directory path if available.
String requireBackendPlugin() {
  final backendDir = TestNvim.backendDir;
  final pluginFile = '$backendDir/plugin/nvimos.lua';
  if (!File(pluginFile).existsSync()) {
    final searchPaths = [
      'NVIMOS_BACKEND environment variable',
      '${Directory.current.path} (current directory)',
      '${Directory.current.parent.path} (parent directory)',
    ];
    fail('Backend plugin not found for integration test.\n\n'
        'Searched for plugin/nvimos.lua in:\n'
        '${searchPaths.map((p) => '  - $p').join('\n')}\n\n'
        'The nvimos backend plugin must be available.\n'
        'Solutions:\n'
        '  1. Set NVIMOS_BACKEND environment variable to the plugin directory\n'
        '  2. Place a "nvimos-relay", "relay" or "nvimos-poc-backend" folder next to this repo\n'
        '  3. Ensure the folder contains plugin/nvimos.lua');
  }
  return backendDir;
}

/// A headless Neovim listening on a free TCP port, with the backend plugin loaded.
class TestNvim {
  TestNvim._(this.process, this.port, this.dir);

  final Process process;
  final int port;
  final Directory dir;

  /// NVIMOS_BACKEND, else a relay checkout next to this repo or a parent. Wider than the app's own
  /// search: the tests run in a checkout of ours.
  static String get backendDir => _backendDir ??= _findBackend().replaceAll('\\', '/');
  static String? _backendDir;

  static String _findBackend() {
    final set = Platform.environment['NVIMOS_BACKEND'];
    if (set != null && set.isNotEmpty) return set;
    final here = Directory.current.absolute;
    for (var d = here; d.parent.path != d.path; d = d.parent) {
      for (final folder in [d.path, '${d.path}/es']) {
        for (final name in backendFolders) {
          if (File('$folder/$name/plugin/nvimos.lua').existsSync()) return '$folder/$name';
        }
      }
    }
    return '${here.parent.path}/relay';
  }

  static Future<int> freePort() async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final p = s.port;
    await s.close();
    return p;
  }

  /// Start Neovim in [cwd] (default: a new temp dir).
  static Future<TestNvim> start({Directory? cwd}) async => startOn(await freePort(), cwd: cwd);

  /// Start Neovim on a given port.
  static Future<TestNvim> startOn(int port, {Directory? cwd}) async {
    final dir = cwd ?? keepForCleanup(await Directory.systemTemp.createTemp('nvimos_test_'));
    final p = await Process.start('nvim', [
      '--headless',
      '--clean',
      '-n',
      '-i',
      'NONE',
      '--listen',
      '127.0.0.1:$port',
      '--cmd',
      'set rtp^=${optionValue(backendDir)}',
    ], workingDirectory: dir.path);
    p.stdout.drain<void>();
    p.stderr.drain<void>();
    final nvim = TestNvim._(p, port, dir);
    // Stopped when the test ends, also when it fails before its own stop(): a live Neovim locks
    // its folder, so the folder could not be deleted and the process would outlive the run.
    addTearDown(nvim.stop);
    await nvim._ready();
    return nvim;
  }

  /// Wait until Neovim listens and has loaded its plugins (`VimEnter` done): a test that connects
  /// at once found a closed port on a fast machine, or a plugin that was not there yet.
  Future<void> _ready() async {
    final until = DateTime.now().add(const Duration(seconds: 20));
    while (DateTime.now().isBefore(until)) {
      try {
        final rpc = await NvimRpc.connect('127.0.0.1', port, timeout: const Duration(seconds: 2));
        final entered = await rpc.request('nvim_eval', ['v:vim_did_enter']);
        await rpc.close();
        if (entered == 1) return;
      } on Exception {
        // not listening yet
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    fail('Neovim did not become ready on port $port');
  }

  /// Connect, retrying while Neovim starts.
  Future<NvimRpc> connect() async {
    final until = DateTime.now().add(const Duration(seconds: 10));
    while (true) {
      try {
        return await NvimRpc.connect('127.0.0.1', port);
      } on SocketException {
        if (DateTime.now().isAfter(until)) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  }

  Future<void> stop() async {
    process.kill();
    await process.exitCode.timeout(const Duration(seconds: 5), onTimeout: () => -1);
  }
}

/// Quit the Neovim the app started on [address] (`Session.startNeovim` leaves it running), and no
/// other one. Never `stopHeadless` in a test: it kills every headless Neovim of the user, also the
/// ones of the test files running beside this one.
Future<void> quitNvimAt(String address) async {
  final i = address.lastIndexOf(':');
  final NvimRpc rpc;
  try {
    rpc = await NvimRpc.connect(address.substring(0, i), int.parse(address.substring(i + 1)));
  } on SocketException {
    return; // nothing listens there: nothing to quit
  }
  rpc.notify('nvim_command', ['qa!']);
  await rpc.done.timeout(const Duration(seconds: 5));
}

/// git in [dir] with a test identity; throws on failure. The fsmonitor is off: it starts a
/// background daemon per repo that outlives the test.
Future<String> git(Directory dir, List<String> args) async {
  final r = await Process.run('git', [
    '-c',
    'core.fsmonitor=false',
    '-c',
    'user.name=Testies Cohones',
    '-c',
    'user.email=testies@example.com',
    '-c',
    'core.autocrlf=false',
    ...args,
  ], workingDirectory: dir.path);
  if (r.exitCode != 0) throw Exception('git ${args.join(' ')}: ${r.stderr}');
  return '${r.stdout}';
}

/// A temp repo on main with a.txt (5 lines) and b.txt, one commit. A copy of one built per test
/// file ([copiesOf]).
Future<Directory> makeRepo() async => (await copiesOf('repo', ['nvimos_repo_'], (d) => fillRepo(d.single))).single;

/// Build [makeRepo]'s repository in the empty folder [d], for a template that adds to it.
Future<void> fillRepo(Directory d) async {
  await git(d, ['init', '-q', '-b', 'main']);
  writeConfig(d, testRepoConfig);
  await File('${d.path}/a.txt').writeAsString('one\ntwo\nthree\nfour\nfive\n');
  await File('${d.path}/b.txt').writeAsString('bee\n');
  await git(d, ['add', '.']);
  await git(d, ['commit', '-q', '-m', 'first']);
}
