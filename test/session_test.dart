@Tags(['integration'])
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/rpc/msgpack.dart';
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

  test('a connect that completes as cancel lands ends connected or disconnected, never hanging', () async {
    final fake = await FakeNvim.start();
    addTearDown(fake.close);
    final s = Session(port: fake.port)..connectTimeout = const Duration(minutes: 1);
    final attempt = s.connect();
    await fake.attachAsked; // the handshake is done; only the attach answer is still out
    // The attach answer is sent first, but the cancel runs before the event loop delivers it.
    fake.answerAttach();
    s.cancelConnect();
    await attempt.timeout(const Duration(seconds: 5)); // only the cancel can end it
    expect(s.conn, Conn.disconnected);
    expect(s.error, isNull);
    // The abandoned attempt closed its socket: nothing is left listening.
    await until(() => fake.openClients == 0);
    s.dispose();
  });

  test('Cancel and the timeout together end once, disconnected, with no unhandled error', () async {
    var given = false;
    await IOOverrides.runZoned(
      () async {
        final s = Session()..connectTimeout = const Duration(milliseconds: 150);
        final attempt = s.connect();
        await until(() => s.conn == Conn.connecting);
        // Due at the same moment as the attempt's own timeout: either may end it.
        Timer(const Duration(milliseconds: 150), s.cancelConnect);
        await attempt.timeout(const Duration(seconds: 5));
        expect(s.conn, Conn.disconnected);
        expect(s.error, anyOf(isNull, contains('no Neovim listening'), contains('no answer from')));
        // A late error from the losing path would surface as an unhandled error before this ends.
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(s.conn, Conn.disconnected);
        s.dispose();
      },
      socketStartConnect: (host, int port, {sourceAddress, int sourcePort = 0}) async =>
          ConnectionTask.fromSocket(Completer<Socket>().future, () => given = true),
    );
    expect(given, isTrue);
  });

  test('after a failed connect the next connect still cancels, on a fresh attempt', () async {
    final server = await silentServer();
    server.listen((c) {});
    // First attempt fails on its own, leaving no usable completer behind.
    final s = Session(port: server.port)..connectTimeout = const Duration(milliseconds: 500);
    await s.connect();
    expect(s.conn, Conn.disconnected);
    expect(s.error, contains('no answer from'));
    // A long timeout: only the cancel can end this second attempt.
    s.connectTimeout = const Duration(minutes: 1);
    final attempt = s.connect();
    await until(() => s.conn == Conn.connecting);
    s.cancelConnect();
    expect(s.conn, Conn.disconnected);
    await attempt.timeout(const Duration(seconds: 5));
    expect(s.conn, Conn.disconnected);
    expect(s.notice, 'connecting cancelled');
    expect(s.error, isNull);
    s.dispose();
    await server.close();
  });
}

/// A Neovim stand-in: answers the handshake, then waits to be told to answer the attach request.
class FakeNvim {
  FakeNvim._(this._server) {
    _server.listen(_accept);
  }

  final ServerSocket _server;
  final _attachAsked = Completer<void>();
  final _open = <Socket>{};
  final _decoders = <Socket, MsgDecoder>{};
  Socket? _attaching;
  int? _attachId;

  static Future<FakeNvim> start() async => FakeNvim._(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0));

  int get port => _server.port;
  int get openClients => _open.length;

  Future<void> get attachAsked => _attachAsked.future;

  void _accept(Socket s) {
    // an answer to a client that cancelled fails on `done` (Broken pipe on Linux), unheard otherwise
    s.done.then<void>((_) {}, onError: (Object _) {});
    _open.add(s);
    final d = MsgDecoder();
    _decoders[s] = d;
    s.listen((chunk) {
      for (final m in d.add(chunk)) {
        if (m is List && m.length >= 4) _answer(s, m);
      }
    }, onError: (Object _) {}, onDone: () {
      _open.remove(s);
      _decoders.remove(s);
    });
  }

  void _answer(Socket s, List<Object?> m) {
    final id = m[1] as int;
    final method = m[2];
    if (method == 'nvim_get_api_info') {
      _send(s, id, [1, <String, Object?>{}]);
    } else if (method == 'nvim_exec_lua' && '${(m[3] as List).first}'.contains('.version(')) {
      _send(s, id, 1);
    } else {
      _attaching = s;
      _attachId = id;
      if (!_attachAsked.isCompleted) _attachAsked.complete();
    }
  }

  void _send(Socket s, int id, Object? result) => s.add(msgEncode([1, id, null, result]));

  /// Answer the attach request with a snapshot; the session may have cancelled already.
  void answerAttach() {
    final s = _attaching, id = _attachId;
    if (s == null || id == null) return;
    _send(s, id, {
      'seq': {for (final d in const ['buffers', 'windows', 'git', 'jobs']) d: 1},
      'snapshot': {
        'buffers': <String, Object?>{},
        'windows': {'current': <String, Object?>{}},
        'git': {'head': 'main'},
        'jobs': <String, Object?>{},
      },
    });
  }

  Future<void> close() async {
    await _server.close();
    for (final s in _open.toList()) {
      s.destroy();
    }
    _open.clear();
  }
}
