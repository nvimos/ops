import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/state/settings.dart';
import 'package:nvimos_poc/state/pointer_size.dart';
import 'package:nvimos_poc/ui/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Automatic offset is max(24, physicalPx / dpr); unknown is 24', () {
    final p = PointerSize(readPhysicalPx: () => null);
    expect(p.automaticOffset(devicePixelRatio: 1), PointerSize.defaultOffset);
    expect(p.verticalOffset(devicePixelRatio: 1), PointerSize.defaultOffset);

    p.physicalPx = 32;
    expect(p.automaticOffset(devicePixelRatio: 1), 32);
    expect(p.automaticOffset(devicePixelRatio: 2), PointerSize.defaultOffset, reason: '32/2 = 16 floors at 24');

    p.physicalPx = 80;
    expect(p.automaticOffset(devicePixelRatio: 1), 80);
    expect(p.automaticOffset(devicePixelRatio: 2), 40);
    expect(p.automaticLabel(devicePixelRatio: 2), 'pointer 80 px → 40 px');
  });

  test('a Settings override wins over Automatic; clearing restores it', () {
    final p = PointerSize(readPhysicalPx: () => 128);
    p.physicalPx = 128;
    expect(p.verticalOffset(devicePixelRatio: 1), 128);

    p.setOverride(48);
    expect(p.verticalOffset(devicePixelRatio: 1), 48);
    expect(p.verticalOffset(devicePixelRatio: 2), 48, reason: 'fixed is already logical');

    p.setOverride(null);
    expect(p.verticalOffset(devicePixelRatio: 2), 64);
  });

  test('cursorBaseSizeChanged from the channel updates the size', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel(PointerSize.channelName);
    final p = PointerSize(channel: channel);
    addTearDown(p.dispose);
    await p.start();
    expect(p.physicalPx, isNull, reason: 'no handler yet in tests without a mock reply');

    // Push a change the way the Windows runner does on WM_SETTINGCHANGE.
    final codec = const StandardMethodCodec();
    await messenger.handlePlatformMessage(
      PointerSize.channelName,
      codec.encodeMethodCall(const MethodCall('cursorBaseSizeChanged', 112)),
      (_) {},
    );
    expect(p.physicalPx, 112);
    expect(p.automaticOffset(devicePixelRatio: 1), 112);
  });

  test('SettingsState saves a fixed distance and Automatic clears it', () {
    final prefs = Prefs.memory();
    final pointer = PointerSize(readPhysicalPx: () => 80)..physicalPx = 80;
    final session = Session(prefs: prefs, pointerSize: pointer);
    addTearDown(session.dispose);
    final state = SettingsState(session);
    addTearDown(state.dispose);

    expect(state.tooltipDistanceAutomatic, isTrue);
    expect(session.pointerSize.verticalOffset(devicePixelRatio: 1), 80);

    state.setTooltipDistance(36);
    expect(prefs.number(Settings.tooltipDistanceKey), 36);
    expect(state.tooltipDistanceAutomatic, isFalse);
    expect(session.pointerSize.verticalOffset(devicePixelRatio: 1), 36);

    state.setTooltipDistanceAutomatic();
    expect(prefs.number(Settings.tooltipDistanceKey), isNull);
    expect(state.tooltipDistanceAutomatic, isTrue);
    expect(session.pointerSize.verticalOffset(devicePixelRatio: 1), 80);
  });

  test('buildTheme puts the offset on TooltipThemeData', () {
    final theme = buildTheme(tooltipVerticalOffset: 64);
    expect(theme.tooltipTheme.verticalOffset, 64);
  });

  test('parseTooltipDistance accepts the range only', () {
    expect(SettingsState.parseTooltipDistance('0'), 0);
    expect(SettingsState.parseTooltipDistance('500'), 500);
    expect(SettingsState.parseTooltipDistance('501'), isNull);
    expect(SettingsState.parseTooltipDistance(''), isNull);
    expect(SettingsState.parseTooltipDistance('x'), isNull);
  });
}
