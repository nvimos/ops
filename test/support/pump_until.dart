import 'package:flutter_test/flutter_test.dart';

/// For a widget test over real I/O: let real time pass and pump frames until [done] holds. A busy
/// machine takes longer than any fixed wait, and a quiet one is not made to wait.
///
/// At [timeout] it gives up without failing, so the `expect` that follows says what is missing.
/// Something that must *not* happen cannot be waited for: check it after a fixed time.
Future<void> pumpUntil(WidgetTester t, bool Function() done, {Duration timeout = const Duration(seconds: 8)}) async {
  final end = DateTime.now().add(timeout);
  do {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 100)); // post-frame callbacks and lists chain over frames
    }
  } while (!done() && DateTime.now().isBefore(end));
}
