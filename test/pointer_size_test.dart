import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/state/settings.dart';
import 'package:nvimos_poc/state/pointer_size.dart';
import 'package:nvimos_poc/ui/pointer_tooltip.dart';
import 'package:nvimos_poc/ui/theme.dart';

TooltipPositionContext ctx({
  Offset target = const Offset(400, 300),
  Size targetSize = const Size(40, 30),
  Size tooltip = const Size(120, 24),
  Size overlay = const Size(1000, 800),
}) => TooltipPositionContext(
  target: target,
  targetSize: targetSize,
  tooltipSize: tooltip,
  verticalOffset: 24,
  preferBelow: false,
  overlaySize: overlay,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Automatic: the pointer size Windows draws, in logical px', () {
    // CursorBaseSize for the Accessibility slider: 16 × (n + 1), so 1 → 32, 6 → 112, 15 → 256.
    // Windows draws it times the display scale, so in logical px it is the base size at any scale.
    for (final (slider, base) in [(1, 32), (4, 80), (6, 112), (15, 256)]) {
      test('slider $slider: $base px', () {
        final p = PointerSize(readBasePx: () => base)..basePx = base;
        expect(p.automaticPx, base.toDouble());
        expect(p.pointerLogicalPx, base.toDouble(), reason: 'no division by the display scale (was 64 for 80 at 125 %)');
        expect(p.automaticLabel, 'pointer $base px (Windows Accessibility)');
      });
    }

    test('unknown (off Windows): 32, said so', () {
      final p = PointerSize(readBasePx: () => null);
      expect(p.pointerLogicalPx, 32);
      expect(p.automaticLabel, contains('unknown'));
    });

    test('a Settings number wins; clearing it restores Automatic', () {
      final p = PointerSize(readBasePx: () => 128)..basePx = 128;
      p.setOverride(48);
      expect(p.pointerLogicalPx, 48);
      p.setOverride(null);
      expect(p.pointerLogicalPx, 128);
    });
  });

  test('cursorBaseSizeChanged from the channel updates the size', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel(PointerSize.channelName);
    final p = PointerSize(channel: channel);
    addTearDown(p.dispose);
    await p.start();
    expect(p.basePx, isNull, reason: 'no handler yet in tests without a mock reply');

    // Push a change the way the Windows runner does on WM_SETTINGCHANGE.
    final codec = const StandardMethodCodec();
    await messenger.handlePlatformMessage(
      PointerSize.channelName,
      codec.encodeMethodCall(const MethodCall('cursorBaseSizeChanged', 112)),
      (_) {},
    );
    expect(p.basePx, 112);
    expect(p.pointerLogicalPx, 112);
  });

  test('SettingsState saves a fixed pointer size and Automatic clears it', () {
    final prefs = Prefs.memory();
    final pointer = PointerSize(readBasePx: () => 80)..basePx = 80;
    final session = Session(prefs: prefs, pointerSize: pointer);
    addTearDown(session.dispose);
    final state = SettingsState(session);
    addTearDown(state.dispose);

    expect(state.tooltipDistanceAutomatic, isTrue);
    expect(session.pointerSize.pointerLogicalPx, 80);
    expect(state.tooltipAutomaticHint, 'pointer 80 px (Windows Accessibility)');

    state.setTooltipDistance(36);
    expect(prefs.number(Settings.tooltipDistanceKey), 36);
    expect(state.tooltipDistanceAutomatic, isFalse);
    expect(session.pointerSize.pointerLogicalPx, 36);

    state.setTooltipDistanceAutomatic();
    expect(prefs.number(Settings.tooltipDistanceKey), isNull);
    expect(session.pointerSize.pointerLogicalPx, 80);
  });

  test('parseTooltipDistance accepts the range only', () {
    expect(SettingsState.parseTooltipDistance('0'), 0);
    expect(SettingsState.parseTooltipDistance('500'), 500);
    expect(SettingsState.parseTooltipDistance('501'), isNull);
    expect(SettingsState.parseTooltipDistance(''), isNull);
    expect(SettingsState.parseTooltipDistance('x'), isNull);
  });

  group('placement: just above the pointer', () {
    test('the gap is half the pointer, at most 8 px', () {
      expect(tooltipGap(10), 5);
      expect(tooltipGap(16), 8);
      expect(tooltipGap(32), 8);
      expect(tooltipGap(256), 8);
    });

    for (final size in [10.0, 32.0, 80.0, 256.0]) {
      test('pointer $size px: the tooltip ends ${tooltipGap(size)} px above the tip, centred on it', () {
        const p = Offset(410, 305);
        final at = placeTooltip(pointer: p, pointerSize: size, context: ctx());
        expect(at.dy + 24, p.dy - tooltipGap(size), reason: 'bottom edge');
        expect(at.dx + 60, p.dx, reason: 'centred across');
      });
    }

    test('near the top edge: below the whole pointer instead', () {
      const p = Offset(410, 20);
      final at = placeTooltip(pointer: p, pointerSize: 80, context: ctx(target: const Offset(400, 18)));
      expect(at.dy, p.dy + 80 + 8, reason: 'clear of an 80 px pointer, then the gap');
    });

    test('kept inside the window across', () {
      final left = placeTooltip(pointer: const Offset(10, 300), pointerSize: 32, context: ctx(target: const Offset(12, 300)));
      expect(left.dx, 0);
      final right = placeTooltip(pointer: const Offset(995, 300), pointerSize: 32, context: ctx(target: const Offset(990, 300)));
      expect(right.dx, 1000 - 120);
    });

    test('no pointer over the control (a keyboard focus): Flutter\'s own place, above the control', () {
      final none = placeTooltip(pointer: null, pointerSize: 32, context: ctx());
      expect(none.dy, 300 - 24 - 24, reason: 'preferBelow false: verticalOffset above the centre');
      final elsewhere = placeTooltip(pointer: const Offset(10, 10), pointerSize: 32, context: ctx());
      expect(elsewhere, none);
    });
  });

  testWidgets('a hovered Tooltip shows just above the mouse', (t) async {
    PointerTooltips.instance
      ..install()
      ..pointerSize = 32;
    addTearDown(PointerTooltips.instance.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: Center(
          child: Tooltip(
            positionDelegate: pointerTooltipPosition,
            message: 'Stage the file',
            child: const SizedBox(key: ValueKey('target'), width: 60, height: 30),
          ),
        ),
      ),
    ));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    final at = t.getCenter(find.byKey(const ValueKey('target'))) + const Offset(5, 4);
    await mouse.addPointer(location: at);
    await mouse.moveTo(at);
    await t.pump(const Duration(seconds: 1));
    final bubble = t.getRect(find.text('Stage the file'));
    expect(bubble.bottom, lessThanOrEqualTo(at.dy - 8), reason: 'above the tip, 8 px or more');
    expect(bubble.bottom, greaterThan(at.dy - 8 - 12), reason: 'close: the text sits in a padded box');
    expect((bubble.center.dx - at.dx).abs(), lessThan(1), reason: 'centred on the pointer');
  });

  test('every Tooltip in lib places itself by the pointer', () {
    final missing = <String>[];
    // the argument may sit on the next line of a wrapped call
    final call = RegExp(r'(?<![\w.])Tooltip\((?!\s*positionDelegate: pointerTooltipPosition)');
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final code = f.readAsLinesSync().map((l) => l.trimLeft().startsWith('//') ? '' : l).join('\n');
      for (final m in call.allMatches(code)) {
        missing.add('${f.path}:${'\n'.allMatches(code.substring(0, m.start)).length + 1}');
      }
    }
    expect(missing, isEmpty, reason: 'pass positionDelegate: pointerTooltipPosition (lib/ui/pointer_tooltip.dart)');
  });
}
