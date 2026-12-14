import 'dart:async';

import 'package:flutter/services.dart';

import 'nav_keys.dart';

/// Vim-style key commands: single keys ("v"), sequences ("gs", "]f") and sequences with a count
/// ("2gi"), the keys typed within a second of each other. [press] returns whether the key was used
/// (the start of a longer sequence is).
class KeySequence {
  KeySequence(this.commands, {this.timeout = const Duration(seconds: 1)});

  /// Command keys -> action. A command is one or more characters.
  final Map<String, void Function()> commands;
  final Duration timeout;

  String _typed = '';
  Timer? _timer;

  /// Runs a command from the key event, applying the modifier rule through [commandChar]. A letter
  /// with no character is looked up by its logical key when no modifier is held (some live Windows
  /// key paths omit the character; widget tests always set it).
  bool press(KeyEvent e) {
    final ch = commandChar(e);
    if (ch != null) return _press(ch);
    final hw = HardwareKeyboard.instance;
    if (hw.isShiftPressed || hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed) return false;
    return pressLogical(e.logicalKey);
  }

  bool _press(String? ch) {
    if (ch == null || ch.isEmpty) return false;
    final seq = _typed + ch;
    _clear();
    if (commands.keys.any((c) => c.length > seq.length && c.startsWith(seq))) {
      _typed = seq;
      _timer = Timer(timeout, _clear);
      return true;
    }
    final action = commands[seq];
    action?.call();
    return action != null;
  }

  /// From a letter's [LogicalKeyboardKey], the fallback when [KeyEvent.character] is null.
  bool pressLogical(LogicalKeyboardKey key) {
    final ch = _letter(key);
    return ch == null ? false : _press(ch);
  }

  /// The start of a longer sequence was typed: the next key belongs to it (the `w` of `zw`).
  bool get pending => _typed.isNotEmpty;

  /// Drop a half-typed sequence (e.g. when focus moves to a text field).
  void clear() => _clear();

  void _clear() {
    _timer?.cancel();
    _typed = '';
  }

  void dispose() => _clear();
}

/// a–z for a letter key, else null. Used when [KeyEvent.character] is missing.
String? _letter(LogicalKeyboardKey key) => switch (key) {
      LogicalKeyboardKey.keyA => 'a',
      LogicalKeyboardKey.keyB => 'b',
      LogicalKeyboardKey.keyC => 'c',
      LogicalKeyboardKey.keyD => 'd',
      LogicalKeyboardKey.keyE => 'e',
      LogicalKeyboardKey.keyF => 'f',
      LogicalKeyboardKey.keyG => 'g',
      LogicalKeyboardKey.keyH => 'h',
      LogicalKeyboardKey.keyI => 'i',
      LogicalKeyboardKey.keyJ => 'j',
      LogicalKeyboardKey.keyK => 'k',
      LogicalKeyboardKey.keyL => 'l',
      LogicalKeyboardKey.keyM => 'm',
      LogicalKeyboardKey.keyN => 'n',
      LogicalKeyboardKey.keyO => 'o',
      LogicalKeyboardKey.keyP => 'p',
      LogicalKeyboardKey.keyQ => 'q',
      LogicalKeyboardKey.keyR => 'r',
      LogicalKeyboardKey.keyS => 's',
      LogicalKeyboardKey.keyT => 't',
      LogicalKeyboardKey.keyU => 'u',
      LogicalKeyboardKey.keyV => 'v',
      LogicalKeyboardKey.keyW => 'w',
      LogicalKeyboardKey.keyX => 'x',
      LogicalKeyboardKey.keyY => 'y',
      LogicalKeyboardKey.keyZ => 'z',
      _ => null,
    };
