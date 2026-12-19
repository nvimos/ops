// retire: after 2026-12-19, smoke test of the verify suite itself (TASK-414); archive with the task.
@Tags(['verify', 'oneoff'])
library;

import 'package:flutter_test/flutter_test.dart';

// `make test-verify` runs this; `make test` must not (it passes --exclude-tags=verify).
void main() {
  test('the verify suite runs a tagged one-off', () {
    expect(1 + 1, 2);
  });
}
