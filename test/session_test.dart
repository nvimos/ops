import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/session.dart';

import 'support/nvim.dart';

Future<void> until(bool Function() cond, {Duration timeout = const Duration(seconds: 8)}) async {
  final end = DateTime.now().add(timeout);
  while (!cond()) {
    if (DateTime.now().isAfter(end)) throw StateError('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  test('connects, follows the cursor, connects again on retry after Neovim restarts', () async {
    final repo = await makeRepo();
    var nvim = await TestNvim.start(cwd: repo);
    await nvim.connect().then((r) => r.close());
    final s = Session(port: nvim.port);
    await s.connect();
    expect(s.conn, Conn.connected);
    expect(s.repo!.head, 'main');

    await s.editor!.open('a.txt', 3);
    await until(() => s.cursor?.row == 3 && s.cursor!.name.endsWith('a.txt'));

    final port = nvim.port;
    await nvim.stop();
    await until(() => s.conn != Conn.connected);
    expect(s.error, isNotNull);

    // Same port again: no retry of its own, the user's Retry connects.
    nvim = await TestNvim.startOn(port, cwd: repo);
    await nvim.connect().then((r) => r.close());
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(s.conn, Conn.disconnected);
    await s.connect();
    expect(s.conn, Conn.connected);
    s.dispose();
    await nvim.stop();
  });

  test('a wrong address reports an error and tries only once', () async {
    final port = await TestNvim.freePort();
    final s = Session(port: port);
    var connecting = 0;
    s.addListener(() => connecting += s.conn == Conn.connecting ? 1 : 0);
    await s.connect();
    expect(s.conn, Conn.disconnected);
    expect(s.error, contains('no Neovim listening'));
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    expect(connecting, 1);
    s.dispose();
  });

  // Something listens on the port but never answers (not a Neovim): the attempt must not hang.
  Future<ServerSocket> silentServer() => ServerSocket.bind('127.0.0.1', 0);

  test('a listener that never answers: the attempt times out with a message', () async {
    final server = await silentServer();
    server.listen((c) {}); // accept, say nothing
    final s = Session(port: server.port)..connectTimeout = const Duration(milliseconds: 600);
    await s.connect();
    expect(s.conn, Conn.disconnected);
    expect(s.error, contains('no answer from 127.0.0.1:'));
    s.dispose();
    await server.close();
  });

  test('Cancel ends a hanging attempt at once and the buttons can start again', () async {
    final server = await silentServer();
    var asked = false; // the first request arrived: the socket is open and waits for an answer
    server.listen((c) => c.listen((_) => asked = true));
    // Longer than the test may run: only the cancel can end the attempt.
    final s = Session(port: server.port)..connectTimeout = const Duration(minutes: 1);
    final attempt = s.connect();
    await until(() => asked);
    expect(s.conn, Conn.connecting);
    s.cancelConnect();
    expect(s.conn, Conn.disconnected);
    expect(s.notice, 'connecting cancelled');
    await attempt; // the cancelled attempt ends without touching the state
    expect(s.conn, Conn.disconnected);
    expect(s.error, isNull);
    s.dispose();
    await server.close();
  });

  test('Cancel ends a connect that is still pending', () async {
    // Stands in for a host that never answers: the socket never comes, and no network is touched.
    var given = false;
    await IOOverrides.runZoned(
      () async {
        final s = Session()..connectTimeout = const Duration(minutes: 1);
        final attempt = s.connect();
        await until(() => s.conn == Conn.connecting);
        s.cancelConnect();
        await attempt;
        expect(s.conn, Conn.disconnected);
        expect(s.error, isNull);
        s.dispose();
      },
      socketStartConnect: (host, int port, {sourceAddress, int sourcePort = 0}) async =>
          ConnectionTask.fromSocket(Completer<Socket>().future, () => given = true),
    );
    expect(given, isTrue);
  });
}
