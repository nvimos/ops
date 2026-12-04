import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The mouse pointer's size, for placing tooltips just above it (`lib/ui/pointer_tooltip.dart`).
///
/// The Windows runner reads `HKCU\Control Panel\Cursors\CursorBaseSize` (the Accessibility
/// pointer size in px at 100 % scale: 32 by default, 16 × (slider + 1) for the 1–15 slider, so 1
/// → 32, 6 → 112, 15 → 256); the `CursorSize` slider is the fallback. Windows draws the pointer
/// at that size times the display scale, so in Flutter's logical px the pointer is the base size
/// itself, at any scale. (Until 2026-12-04 Automatic divided by the scale as well, and at 125 %
/// took an 80 px pointer for 64.)
class PointerSize extends ChangeNotifier {
  PointerSize({MethodChannel? channel, this.readBasePx}) : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'nvimos/pointer';

  /// Windows' pointer size when nothing says otherwise.
  static const defaultPx = 32;

  final MethodChannel _channel;

  /// Test inject: the base size without the method channel.
  final int? Function()? readBasePx;

  /// The pointer's base size from Windows (px at 100 % scale); null off Windows / unread.
  int? basePx;

  /// A Settings override in logical px; null means Automatic.
  int? overrideLogicalPx;

  bool _listening = false;

  /// Listen for `cursorBaseSizeChanged` and read the current size once.
  Future<void> start() async {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler(_onCall);
    await refresh();
  }

  /// Re-read the pointer size (channel or [readBasePx]).
  Future<void> refresh() async {
    final next = readBasePx?.call() ?? await _invoke();
    if (next == basePx) return;
    basePx = next;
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
    if (n == null || n == basePx) return null;
    basePx = n;
    notifyListeners();
    return null;
  }

  /// Apply a Settings override (null = Automatic) and notify.
  void setOverride(int? logicalPx) {
    if (logicalPx == overrideLogicalPx) return;
    overrideLogicalPx = logicalPx;
    notifyListeners();
  }

  /// Automatic: the pointer as Windows draws it, in logical px (the base size; see the class).
  double get automaticPx => (basePx ?? defaultPx).toDouble();

  /// The pointer size tooltips go by: the Settings number, or Automatic.
  double get pointerLogicalPx => overrideLogicalPx?.toDouble() ?? automaticPx;

  /// What Automatic found, for the Settings hint.
  String get automaticLabel =>
      basePx == null ? 'pointer size unknown, taken as $defaultPx px' : 'pointer $basePx px (Windows Accessibility)';

  @override
  void dispose() {
    if (_listening) {
      _channel.setMethodCallHandler(null);
      _listening = false;
    }
    super.dispose();
  }
}
