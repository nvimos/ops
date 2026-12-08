import 'dart:async';
import 'dart:io';

import 'call_origin.dart';
import 'msgpack.dart';
import 'stats.dart';

/// An error Neovim returned for a request.
class NvimError implements Exception {
  NvimError(this.method, this.message);
  final String method;
  final String message;

  /// The message without Neovim's "Lua: ..." / "Vim:..." prefixes and stack traces, for the UI.
  String get short => shorten(message);

  /// [short] for any message text.
  static String shorten(String message) {
    var m = message.split('\nstack traceback')[0].trim();
    m = m.replaceFirst(RegExp(r'^(Lua|Vim):\s*'), '');
    final i = m.indexOf('nvimos: ');
    return i >= 0 ? m.substring(i + 8) : m;
  }

  @override
  String toString() => 'NvimError($method): $message';
}

class RpcNotification {
  RpcNotification(this.method, this.args);
  final String method;
  final List<Object?> args;
}

/// msgpack-RPC over TCP to Neovim.
class NvimRpc {
  NvimRpc._(this._socket) {
    _socket.listen(_onData, onDone: _onDone, onError: (Object _) => _onDone(), cancelOnError: true);
    // A write to a peer that died fails on `done`, not on the stream; unheard there, it is an
    // unhandled error.
    _socket.done.then<void>((_) {}, onError: (Object _) {
      _socket.destroy();
      _onDone();
    });
  }

  final Socket _socket;
  final _decoder = MsgDecoder();
  final _pending = <int, Completer<Object?>>{};
  final _statKeys = <int, int>{}; // request id -> key in RpcStats
  final _notes = StreamController<RpcNotification>.broadcast();
  final _done = Completer<void>();
  int _nextId = 1;
  bool _closed = false;

  /// [cancelled] completing ends a connect that is still pending, such as to a host that never answers.
  static Future<NvimRpc> connect(String host, int port,
      {Duration timeout = const Duration(seconds: 3), Future<void>? cancelled}) async {
    final s = await _openSocket(host, port, timeout, cancelled);
    s.setOption(SocketOption.tcpNoDelay, true);
    return NvimRpc._(s);
  }

  /// `Socket.connect` that can also be given up: its own timeout is the only way out of it.
  static Future<Socket> _openSocket(String host, int port, Duration timeout, Future<void>? cancelled) async {
    final result = Completer<Socket>();
    ConnectionTask<Socket>? task;
    void giveUp(String why) {
      if (result.isCompleted) return;
      task?.cancel();
      result.completeError(SocketException('$why, host: $host, port: $port'));
    }

    void started(ConnectionTask<Socket> t) {
      task = t;
      t.socket.then<void>((s) => result.isCompleted ? s.destroy() : result.complete(s), onError: (Object e, StackTrace st) {
        if (!result.isCompleted) result.completeError(e, st);
      });
      if (result.isCompleted) t.cancel(); // given up while the host name was looked up
    }

    final timer = Timer(timeout, () => giveUp('Connection timed out'));
    cancelled?.then((_) => giveUp('Connection attempt cancelled'));
    Socket.startConnect(host, port).then(started, onError: (Object e, StackTrace st) {
      if (!result.isCompleted) result.completeError(e, st);
    });
    try {
      return await result.future;
    } finally {
      timer.cancel();
    }
  }

  Stream<RpcNotification> get notifications => _notes.stream;

  /// Completes when the connection closes (either side).
  Future<void> get done => _done.future;

  bool get isClosed => _closed;

  Future<Object?> request(String method, [List<Object?> args = const []]) {
    if (_closed) return Future.error(StateError('not connected'));
    final id = _nextId++;
    final c = Completer<Object?>();
    _pending[id] = c;
    _statKeys[id] = RpcStats.instance.sent(describeRequest(method, args, StackTrace.current));
    _socket.add(msgEncode([0, id, method, args]));
    return c.future;
  }

  void notify(String method, [List<Object?> args = const []]) {
    if (_closed) return;
    _socket.add(msgEncode([2, method, args]));
  }

  /// Run Lua in Neovim; `...` in the code are `args`.
  Future<Object?> lua(String code, [List<Object?> args = const []]) => request('nvim_exec_lua', [code, args]);

  void _onData(List<int> chunk) {
    for (final msg in _decoder.add(chunk)) {
      if (msg is! List || msg.isEmpty) continue;
      switch (msg[0]) {
        case 1:
          final c = _pending.remove(msg[1]);
          if (c == null) break;
          final err = msg[2];
          final key = _statKeys.remove(msg[1]);
          if (key != null) RpcStats.instance.answered(key, ok: err == null);
          if (err != null) {
            final text = err is List && err.length > 1 ? '${err[1]}' : '$err';
            c.completeError(NvimError('${msg[1]}', text));
          } else {
            c.complete(msg[3]);
          }
          break;
        case 2:
          _notes.add(RpcNotification('${msg[1]}', (msg[2] as List?)?.cast<Object?>() ?? const []));
          break;
        case 0:
          _socket.add(msgEncode([1, msg[1], 'requests are not supported', null]));
          break;
      }
    }
  }

  void _onDone() {
    if (_closed) return;
    _closed = true;
    for (final key in _statKeys.values) {
      RpcStats.instance.answered(key, ok: false);
    }
    _statKeys.clear();
    for (final c in _pending.values) {
      c.completeError(StateError('connection closed'));
    }
    _pending.clear();
    _notes.close();
    if (!_done.isCompleted) _done.complete();
  }

  Future<void> close() async {
    if (_closed) return;
    try {
      await _socket.close();
    } on SocketException {
      // the peer is gone with writes still waiting: closed is what was asked for
    }
    _socket.destroy();
    _onDone();
  }
}
