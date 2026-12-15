import 'package:flutter_test/flutter_test.dart';

import '../tool/analyze_baseline.dart';

void main() {
  test('parses analyzer lines, normalizing paths and ignoring summaries', () {
    const out = '\x1B[1mAnalyzing...\x1B[0m\n'
        "   info - 'package:flutter/material.dart' is deprecated - packages\\ops_html_on\\lib\\ops_html.dart:1:1 - deprecated_member_use\n"
        '   warning - unused variable - lib\\local\\merge_beside.dart:12:3 - unused_local_variable\n'
        'error - Undefined name - test\\a_test.dart:4:9 - undefined_identifier\n'
        '3 issues found. (ran in 18.1s)\n';
    final issues = parseAnalyzerOutput(out);
    expect(issues.map((i) => '${i.severity}|${i.path}:${i.line}:${i.column}|${i.code}').toList(), [
      'info|packages/ops_html_on/lib/ops_html.dart:1:1|deprecated_member_use',
      'warning|lib/local/merge_beside.dart:12:3|unused_local_variable',
      'error|test/a_test.dart:4:9|undefined_identifier',
    ]);
  });

  test('baseline accepts matching infos; new, gone and fatal issues are reported', () {
    final issues = parseAnalyzerOutput('   info - msg - test/a.dart:1:2 - code_one\n');
    expect(checkAgainstBaseline(issues: issues, baseline: ['test/a.dart:1:2 code_one']).ok, isTrue);

    final newInfo = checkAgainstBaseline(issues: issues, baseline: const []);
    expect(newInfo.ok, isFalse);
    expect(newInfo.newInfos, ['test/a.dart:1:2 code_one']);

    final gone = checkAgainstBaseline(issues: const [], baseline: ['test/a.dart:1:2 code_one']);
    expect(gone.ok, isFalse);
    expect(gone.gone, ['test/a.dart:1:2 code_one']);

    final warning = parseAnalyzerOutput('   warning - msg - test/a.dart:1:2 - code_one\n');
    final fatal = checkAgainstBaseline(issues: warning, baseline: ['test/a.dart:1:2 code_one']);
    expect(fatal.ok, isFalse);
    expect(fatal.fatal.single.severity, 'warning');
  });

  test('ignores blank lines and comments in the baseline', () {
    final issues = parseAnalyzerOutput('   info - msg - test/a.dart:1:2 - code_one\n');
    final diff = checkAgainstBaseline(issues: issues, baseline: ['# accepted', '', '  test/a.dart:1:2 code_one  ']);
    expect(diff.ok, isTrue);
  });
}
