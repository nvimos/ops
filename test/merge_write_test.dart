import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/git_command.dart';
import 'package:nvimos_poc/local/merge_beside.dart';

import 'support/temp_dirs.dart';

void main() {
  // The merge view picks the line ending and the final newline (lineEnding, endsWithNewline);
  // the write puts them in the file as they are. Converting here too doubled every CR of a
  // CRLF file (DeepSeek's grade of the trials, 2026-12-10), so this pins the bytes.
  test('a merge write keeps CRLF as single CR, byte for byte', () async {
    final dir = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_mergewrite_'));
    final path = dir.path.replaceAll(r'\', '/');
    final merge = LocalMerge(path, GitCommand());

    merge.write(path, 'f.txt', 'a\r\nb\r\n');
    expect(File('${dir.path}/f.txt').readAsBytesSync(), [97, 13, 10, 98, 13, 10]);

    merge.write(path, 'f.txt', 'no final newline');
    expect(File('${dir.path}/f.txt').readAsStringSync(), 'no final newline');
  });
}
