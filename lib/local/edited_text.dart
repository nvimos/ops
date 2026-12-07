/// A text file as lines to edit, written back with its own line endings and byte order mark.
library;

import 'dart:convert';
import 'dart:io';

/// Whether [file] starts with a UTF-8 byte order mark. A missing file has none.
Future<bool> hasBom(File file) async {
  if (!await file.exists()) return false;
  final head = await file.openRead(0, 3).fold<List<int>>([], (all, part) => all..addAll(part));
  return head.length == 3 && head[0] == 0xEF && head[1] == 0xBB && head[2] == 0xBF;
}

class EditedText {
  EditedText._(this.lines, this._ends, this._bom);

  /// The lines without their endings, as the readers of planning files see them.
  final List<String> lines;

  /// Each line's ending: CRLF, LF, or nothing for a last line without one.
  final List<String> _ends;
  final bool _bom;

  static Future<EditedText> read(File file) async {
    final bom = await hasBom(file);
    // the decoder drops the mark
    final text = utf8.decode(await file.readAsBytes());
    final lines = <String>[];
    final ends = <String>[];
    for (final m in RegExp(r'([^\n]*?)(\r?\n|$)').allMatches(text)) {
      if (m[0]!.isEmpty) break;
      lines.add(m[1]!);
      ends.add(m[2]!);
    }
    return EditedText._(lines, ends, bom);
  }

  /// Put [added] in place of the lines from [first] up to [last]. New lines take the file's usual
  /// ending, and the file keeps having, or lacking, a final one.
  void replace(int first, int last, List<String> added) {
    final usual = _ends.any((e) => e == '\r\n') ? '\r\n' : '\n';
    final hadFinal = _ends.isNotEmpty && _ends.last.isNotEmpty;
    lines.replaceRange(first, last, added);
    _ends.replaceRange(first, last, [for (var i = 0; i < added.length; i++) usual]);
    for (var i = 0; i < _ends.length; i++) {
      if (_ends[i].isEmpty) _ends[i] = usual;
    }
    if (!hadFinal && _ends.isNotEmpty) _ends.last = '';
  }

  String join() => [
    if (_bom) '\uFEFF',
    for (var i = 0; i < lines.length; i++) '${lines[i]}${_ends[i]}',
  ].join();
}
