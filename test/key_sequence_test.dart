import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/ui/key_sequence.dart';

KeyDownEvent key(LogicalKeyboardKey logical, String? ch) =>
    KeyDownEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: logical, character: ch, timeStamp: Duration.zero);

void main() {
  test('single keys, two-key sequences, unknown keys, and a prefix that times out', () async {
    final log = <String>[];
    final k = KeySequence({
      'v': () => log.add('v'),
      'gs': () => log.add('gs'),
      ']f': () => log.add(']f'),
    }, timeout: const Duration(milliseconds: 20));

    expect(k.press(key(LogicalKeyboardKey.keyV, 'v')), isTrue);
    expect(k.press(key(LogicalKeyboardKey.keyG, 'g')), isTrue); // waits for the second key
    expect(k.press(key(LogicalKeyboardKey.keyS, 's')), isTrue);
    expect(k.press(key(LogicalKeyboardKey.keyX, 'x')), isFalse);
    expect(k.press(key(LogicalKeyboardKey.bracketRight, ']')), isTrue);
    expect(k.press(key(LogicalKeyboardKey.keyX, 'x')), isFalse); // ]x is no command; the prefix is gone
    expect(k.press(key(LogicalKeyboardKey.keyG, 'g')), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(k.press(key(LogicalKeyboardKey.keyS, 's')), isFalse); // too late: a plain s
    expect(
      k.press(
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.keyA,
          logicalKey: LogicalKeyboardKey.enter,
          timeStamp: Duration.zero,
        ),
      ),
      isFalse,
    );
    expect(log, ['v', 'gs']);
    k.dispose();
  });

  test('pressLogical maps letter keys; clear drops a pending prefix', () {
    final log = <String>[];
    final k = KeySequence({'gi': () => log.add('gi')});
    expect(k.pressLogical(LogicalKeyboardKey.keyG), isTrue);
    expect(k.pending, isTrue);
    k.clear();
    expect(k.pending, isFalse);
    expect(k.pressLogical(LogicalKeyboardKey.keyG), isTrue);
    expect(k.pressLogical(LogicalKeyboardKey.keyI), isTrue);
    expect(log, ['gi']);
    k.dispose();
  });

  testWidgets('press reads commandChar: Alt or Meta with a letter is not a command; AltGr types', (t) async {
    final log = <String>[];
    final k = KeySequence({'v': () => log.add('v'), '}': () => log.add('}')});
    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Focus(
          autofocus: true,
          onKeyEvent: (node, e) {
            if (e is KeyDownEvent) k.press(e);
            return KeyEventResult.ignored;
          },
          child: const SizedBox(),
        ),
      ),
    );
    Future<void> press(LogicalKeyboardKey logical, String ch, [List<LogicalKeyboardKey> mods = const []]) async {
      for (final m in mods) {
        await t.sendKeyDownEvent(m);
      }
      await t.sendKeyDownEvent(logical, character: ch);
      await t.sendKeyUpEvent(logical);
      for (final m in mods.reversed) {
        await t.sendKeyUpEvent(m);
      }
    }

    await press(LogicalKeyboardKey.keyV, 'v');
    expect(log, ['v'], reason: 'a plain letter still runs its command');
    await press(LogicalKeyboardKey.keyV, 'v', [LogicalKeyboardKey.altLeft]);
    await press(LogicalKeyboardKey.keyV, 'v', [LogicalKeyboardKey.metaLeft]);
    expect(log, ['v'], reason: 'Alt and Meta with a letter do not run the plain command');
    await press(LogicalKeyboardKey.digit0, '}', [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.altRight]);
    expect(log, ['v', '}'], reason: 'Ctrl+Alt is AltGr and counts as typing');
    k.dispose();
  });
}
