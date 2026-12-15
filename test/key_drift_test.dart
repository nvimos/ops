import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/gen_keys.dart' show keysEnd, keysSection, keysStart;

void main() {
  test('plan-md/keys.md Keys tables are generated from keyTable', () {
    final plan = File('plan-md/keys.md').readAsStringSync();
    final start = plan.indexOf(keysStart);
    expect(start, isNot(-1), reason: 'plan-md/keys.md has the start marker $keysStart');
    final end = plan.indexOf(keysEnd, start);
    expect(end, isNot(-1), reason: 'plan-md/keys.md has the end marker $keysEnd');
    final actual = plan.substring(start + keysStart.length, end).trim();
    expect(
      actual,
      keysSection(),
      reason: 'run `dart tool/gen_keys.dart` to regenerate the Keys tables from lib/ui/key_catalog.dart',
    );
  });
}
