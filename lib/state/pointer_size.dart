import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Windows Accessibility pointer size for tooltip placement.
///
/// Prefer `HKCU\Control Panel\Cursors\CursorBaseSize` (pixels; default ~32).
/// `Software\Microsoft\Accessibility\CursorSize` is the 1–15 slider scale —
/// fallback only when BaseSize is missing (runner maps N → 16*(N+1) px).
/// Live try-out of sizes 1 / 6 / 15 is Phase 1; values here are inferred from docs.
class PointerSize extends ChangeNotifier {
  PointerSize({MethodChannel? channel, this.readPhysicalPx})
      : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'nvimos/pointer';

  /// Flutter's default [TooltipThemeData.verticalOffset].
  static const defaultOffset = 24.0;

  final MethodChannel _channel;

  /// Test inject: return a physical size without the method channel.
  final int? Function()? readPhysicalPx;

  /// Last physical cursor size in pixels from Windows; null off Windows / unread.
  int? physicalPx;

  /// Settings override in logical px; null means Automatic.
  int? overrideLogicalPx;

  bool _listening = false;

  /// Listen for `cursorBaseSizeChanged` and read the current size once.
  Future<void> start() async {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler(_onCall);
    await refresh();
  }

  /// Re-read the pointer size (channel or [readPhysicalPx]).
  Future<void> refresh() async {
    final next = readPhysicalPx?.call() ?? await _invoke();
    if (next == physicalPx) return;
    physicalPx = next;
    notifyListeners();
  }

  Future<int?> _invoke() async {
    if (kIsWeb || !Platform.isWindows) return null;
    try {
      return await _channel.invokeMethod<int>('cursorBaseSize');
    } catch (_) {
      return null;
    }
  }

  Future<dynamic> _onCall(MethodCall call) async {
    if (call.method != 'cursorBaseSizeChanged') return null;
    final v = call.arguments;
    final n = v is int ? v : int.tryParse('$v');
    if (n == null || n == physicalPx) return null;
    physicalPx = n;
    notifyListeners();
    return null;
  }

  /// Apply a Settings override (null = Automatic) and notify.
  void setOverride(int? logicalPx) {
    if (logicalPx == overrideLogicalPx) return;
    overrideLogicalPx = logicalPx;
    notifyListeners();
  }

  /// Automatic distance: `max(24, physicalPx / dpr)`; non-Windows / unknown → 24.
  double automaticOffset({required double devicePixelRatio}) {
    final px = physicalPx;
    if (px == null || devicePixelRatio <= 0) return defaultOffset;
    return math.max(defaultOffset, px / devicePixelRatio);
  }

  /// Effective [TooltipThemeData.verticalOffset]: override or Automatic.
  double verticalOffset({required double devicePixelRatio}) {
    final fixed = overrideLogicalPx;
    if (fixed != null) return fixed.toDouble();
    return automaticOffset(devicePixelRatio: devicePixelRatio);
  }

  /// What Automatic found, for the Settings hint ("pointer 80 px → 40 px").
  String automaticLabel({required double devicePixelRatio}) {
    final px = physicalPx;
    if (px == null) return 'pointer size unknown → ${defaultOffset.round()} px';
    final off = automaticOffset(devicePixelRatio: devicePixelRatio);
    return 'pointer $px px → ${off.round()} px';
  }

  @override
  void dispose() {
    if (_listening) {
      _channel.setMethodCallHandler(null);
      _listening = false;
    }
    super.dispose();
  }
}
