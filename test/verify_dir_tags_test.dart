import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every test file in test/verify carries the `verify` tag, or `make test` would run it
/// (`make test` leaves the tag out, so an untagged file there is a plain test by mistake).
void main() {
  test('every file in test/verify is tagged verify', () {
    final dir = Directory('test/verify');
    final untagged = [
      for (final f in dir.listSync().whereType<File>())
        if (f.path.endsWith('_test.dart') && !RegExp(r"@Tags\(\[[^\]]*'verify'").hasMatch(f.readAsStringSync()))
          f.path,
    ];
    expect(untagged, isEmpty, reason: 'add @Tags([\'verify\']) and `library;` to these files');
  });

  test('a one-off in test/verify says when it retires', () {
    final dir = Directory('test/verify');
    final missing = [
      for (final f in dir.listSync().whereType<File>())
        if (f.path.endsWith('_test.dart') &&
            f.readAsStringSync().contains("'oneoff'") &&
            !f.readAsLinesSync().first.startsWith('// retire: after '))
          f.path,
    ];
    expect(missing, isEmpty, reason: 'first line: // retire: after <yyyy-mm-dd>, <reason>');
  });
}
