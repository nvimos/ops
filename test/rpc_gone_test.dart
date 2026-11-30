// A Neovim that dies while the app writes to it (lib/rpc/client.dart).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/rpc/client.dart';

void main() {
  test('a peer that resets the connection mid-write fails the request and closes, nothing else', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    // Reads nothing and drops the connection with data still coming: the peer sends a reset.
    server.listen((c) => Future<void>.delayed(const Duration(milliseconds: 50), c.destroy));
    final rpc = await NvimRpc.connect('127.0.0.1', server.port);
    addTearDown(rpc.close);
    final answer = expectLater(rpc.request('nvim_eval', ['x' * (32 << 20)]), throwsStateError);
    await answer;
    await rpc.done;
    await rpc.close();
    await Future<void>.delayed(const Duration(milliseconds: 100)); // a late write error would land here
    expect(rpc.isClosed, isTrue);
  });
}
