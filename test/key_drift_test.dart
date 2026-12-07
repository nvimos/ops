import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/key_drift.dart';

void main() {
  test('Help keyTable chords match PLAN.md Keys after aliases', () {
    final plan = File('PLAN.md');
    expect(plan.existsSync(), isTrue, reason: 'flutter test cwd should be the package root');
    final drift = compareKeyDrift(plan.readAsStringSync());
    expect(drift.isClean, isTrue, reason: drift.message());
  });

  test('aliases map vim Meta and S-Tab to Help spellings', () {
    expect(canonicalize('M-]'), 'Alt+]');
    expect(canonicalize('M-['), 'Alt+[');
    expect(canonicalize('S-Tab'), 'Shift+Tab');
    expect(tokensFromHelpLabel('Alt+[]'), ['Alt+]', 'Alt+[']);
  });

  test('a PLAN-only chord fails the comparison', () {
    const stub = '''
### Keys
| Key | Action |
|-----|--------|
| `M-]` / `M-[` | modes |
| `OnlyInPlan` | made up |
<!-- }}} -->
''';
    final drift = compareKeyDrift(stub);
    expect(drift.planOnly, contains('OnlyInPlan'));
  });
}
