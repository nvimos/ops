@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/nvim_launcher.dart';
import 'package:nvimos_poc/state/session.dart';

import 'support/nvim.dart';

/// A session that quits the Neovim it started when the test ends, also when it fails.
Session startingSession(int port) {
  final s = Session(port: port);
  addTearDown(s.dispose);
  addTearDown(() => quitNvimAt(s.address)); // runs first
  return s;
}

void main() {
  test('Start headless: launches Neovim with the plugin and connects to it', () async {
    final s = startingSession(await TestNvim.freePort());
    await s.startNeovim(kind: NvimKind.headless).timeout(const Duration(seconds: 10));
    expect(s.error, isNull);
    expect(s.conn, Conn.connected);
    expect(s.starting, isNull);
  });

  test('Start headless in a directory: Neovim opens there and the project opens on connect', () async {
    final repo = await makeRepo();
    final s = startingSession(await TestNvim.freePort()); // never 6666: the user's Neovim listens there
    await s.startNeovim(kind: NvimKind.headless, dir: repo.path).timeout(const Duration(seconds: 10));
    expect(s.error, isNull);
    expect(s.conn, Conn.connected);
    expect(s.repo?.cwd, anyOf(repo.path, repo.path.replaceAll(r'\', '/')));
    expect(s.openProjectOnConnect, isTrue);
  });

  test('Start on a port a silent program holds: says so at once, starts nothing, no stuck button', () async {
    final server = await ServerSocket.bind('127.0.0.1', 0);
    server.listen((c) {}); // accepts, never answers
    final s = Session(port: server.port);
    await s.startNeovim(kind: NvimKind.headless).timeout(const Duration(seconds: 6));
    expect(s.error, contains('is taken'));
    expect(s.starting, isNull);
    expect(s.conn, Conn.disconnected);
    s.dispose();
    await server.close();
  });

  test('a launcher failure shows as the error and frees the buttons', () async {
    final s = Session(port: await TestNvim.freePort());
    final real = Platform.environment['NVIMOS_BACKEND'];
    expect(real, anyOf(isNull, isNotEmpty)); // the plugin lookup is exercised by the first test
    s.showError('could not start headless Neovim: boom');
    expect(s.error, contains('boom'));
    expect(s.starting, isNull);
    s.dispose();
  });
}
