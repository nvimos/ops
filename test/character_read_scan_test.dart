import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The one entry point that reads `KeyEvent.character` for the modifier rule.
const _entryPoints = {
  // Defines commandChar (the rule) and navKey (direction keys, gated by its own modifier check).
  'lib/ui/nav_keys.dart',
};

/// Files allowed to read `KeyEvent.character` directly, each with its reason:
const _allowlist = {
  // The debug bar names the key as typed (for example "Ctrl+Alt+j") for display only; no command runs from it.
  'lib/ui/debug_bar.dart',
  // The branch picker checks whether the key types a printable character so its field takes it; it is
  // gated by _noModifier() and runs no command.
  'lib/ui/branch_picker.dart',
};

/// Source with comments blanked out, so doc comments that mention `KeyEvent.character` do not count.
String _withoutComments(String source) {
  final out = StringBuffer();
  var i = 0;
  while (i < source.length) {
    final c = source[i];
    if (c == '/' && i + 1 < source.length && source[i + 1] == '/') {
      while (i < source.length && source[i] != '\n') {
        i++;
      }
    } else if (c == '/' && i + 1 < source.length && source[i + 1] == '*') {
      i += 2;
      while (i + 1 < source.length && !(source[i] == '*' && source[i + 1] == '/')) {
        if (source[i] == '\n') out.write('\n');
        i++;
      }
      i += 2;
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString();
}

void main() {
  test('no direct KeyEvent.character reads in lib/ui outside commandChar and its allowlist', () {
    final read = RegExp(r'\.character\b');
    final found = <String>[];
    final files = Directory('lib/ui')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final rel = file.path.replaceAll('\\', '/');
      if (_entryPoints.contains(rel) || _allowlist.contains(rel)) continue;
      final lines = _withoutComments(file.readAsStringSync()).split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (read.hasMatch(lines[i])) found.add('$rel:${i + 1}');
      }
    }
    expect(
      found,
      isEmpty,
      reason: 'pass the key event to KeySequence.press(e) or read commandChar(e) instead of e.character; '
          'a new exception needs an entry with its reason in _allowlist',
    );
  });
}
