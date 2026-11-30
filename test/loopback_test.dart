import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/connect.dart';
import 'package:nvimos_poc/ui/theme.dart';

void main() {
  group('isLoopbackHost', () {
    test('accepts loopback names and 127/8', () {
      expect(isLoopbackHost('127.0.0.1'), isTrue);
      expect(isLoopbackHost('127.0.0.2'), isTrue);
      expect(isLoopbackHost('localhost'), isTrue);
      expect(isLoopbackHost('LOCALHOST'), isTrue);
      expect(isLoopbackHost('::1'), isTrue);
      expect(isLoopbackHost('[::1]'), isTrue);
    });

    test('refuses non-loopback hosts', () {
      expect(isLoopbackHost('0.0.0.0'), isFalse);
      expect(isLoopbackHost('192.168.1.1'), isFalse);
      expect(isLoopbackHost('example.com'), isFalse);
      expect(isLoopbackHost(''), isFalse);
    });
  });

  group('isLoopbackAddress', () {
    test('reads the host of host:port and [host]:port', () {
      expect(isLoopbackAddress('127.0.0.1:6666'), isTrue);
      expect(isLoopbackAddress('localhost:7777'), isTrue);
      expect(isLoopbackAddress('[::1]:6666'), isTrue);
      expect(isLoopbackAddress('0.0.0.0:6666'), isFalse);
      expect(isLoopbackAddress('10.0.0.2:6666'), isFalse);
      expect(hostOfAddress('192.168.0.1:6666'), '192.168.0.1');
      expect(hostOfAddress('[::1]:6666'), '::1');
    });
  });

  test('a non-loopback Neovim address is not remembered in Recent', () {
    final p = Prefs.memory();
    for (final a in ['127.0.0.1:6666', '10.0.0.5:6666', '192.168.1.9:7777', 'localhost:1']) {
      if (shouldRememberNvimAddress(a)) p.addRecent(Recent(BackendKind.nvim, a));
    }
    expect(p.recents().map((r) => r.target), ['localhost:1', '127.0.0.1:6666']);
  });

  testWidgets('the Connect screen shows the remote badge and explains the exposure', (t) async {
    final s = Session(port: 1, prefs: Prefs.memory());
    addTearDown(s.dispose);
    await t.pumpWidget(
      SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: ConnectScreen()))),
    );
    await t.pump();
    expect(find.text('remote, unencrypted'), findsNothing);

    await t.enterText(find.byType(TextField).last, '10.0.0.2:6666');
    await t.pump();
    expect(find.text('remote, unencrypted'), findsOneWidget);
    expect(find.textContaining('Anyone on the path'), findsOneWidget);
    expect(find.textContaining('not saved in Recent'), findsOneWidget);

    await t.enterText(find.byType(TextField).last, '127.0.0.1:6666');
    await t.pump();
    expect(find.text('remote, unencrypted'), findsNothing);
  });
}
