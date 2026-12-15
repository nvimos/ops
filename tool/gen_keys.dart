import 'dart:io';

import 'package:nvimos_poc/ui/key_catalog.dart';

/// Regenerates the Keys tables in plan-md/keys.md from `keyTable` (lib/ui/key_catalog.dart).
/// Run from the repository root: `dart tool/gen_keys.dart`.
const keysStart = '<!-- {{{ keys -->';
const keysEnd = '<!-- }}} -->';

String _cell(String text) => text.replaceAll('|', r'\|');

/// The Keys tables between the fold markers, generated from `keyTable`.
String keysSection() {
  final out = StringBuffer();
  for (final (group, rows) in keyTable) {
    out.writeln('$group\n');
    out.writeln('| Key | Action |');
    out.writeln('| --- | --- |');
    for (final (keys, what) in rows) {
      out.writeln('| `${_cell(keys)}` | ${_cell(what)} |');
    }
    if (group != keyTable.last.$1) out.writeln();
  }
  return out.toString().trimRight();
}

String keysBlock() => '$keysStart\n\n${keysSection()}\n\n$keysEnd';

void main(List<String> args) {
  final path = args.isEmpty ? 'plan-md/keys.md' : args.first;
  final file = File(path);
  if (!file.existsSync()) {
    stderr.writeln('$path does not exist; run from the repository root');
    exitCode = 1;
    return;
  }
  final text = file.readAsStringSync();
  final start = text.indexOf(keysStart), end = text.indexOf(keysEnd, start);
  if (start < 0 || end < 0) {
    stderr.writeln('$path has no $keysStart ... $keysEnd block');
    exitCode = 1;
    return;
  }
  final next = '${text.substring(0, start)}${keysBlock()}${text.substring(end + keysEnd.length)}';
  if (next != text) file.writeAsStringSync(next);
}
