import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/merge_tools.dart';

void main() {
  // The seam only: nothing here starts Meld.
  test('meld args: ours | base | theirs, the merge into the target', () {
    expect(
      meldArgs(target: 'C:/repo/f.txt', ours: 'o/f.txt', base: 'b/f.txt', theirs: 't/f.txt'),
      ['--auto-merge', '--output=C:/repo/f.txt', 'o/f.txt', 'b/f.txt', 't/f.txt'],
    );
  });

  test('meld args: a flag the Meld does not know is left out', () {
    expect(
      meldArgs(target: 't', ours: 'o', base: 'b', theirs: 'x', autoMerge: false),
      ['--output=t', 'o', 'b', 'x'],
    );
    expect(meldArgs(target: 't', ours: 'o', base: 'b', theirs: 'x', output: false), ['--auto-merge', 'o', 'b', 'x']);
  });
}
