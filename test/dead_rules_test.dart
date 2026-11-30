import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/dead_rules.dart';

/// The reasons for [lines] in the root file, with no file above.
List<String?> dead(List<String> lines, {String dir = '', List<IgnoreRuleFile> above = const []}) =>
    DeadRules.analyse(dir: dir, lines: lines, above: above);

/// Every line that is marked, as `line number: reason`.
List<String> marked(List<String?> reasons) => [
  for (var i = 0; i < reasons.length; i++)
    if (reasons[i] != null) '${i + 1}: ${reasons[i]}',
];

void main() {
  group('a negation inside an excluded folder', () {
    test('the folder rule right above it in the same file', () {
      final reasons = dead(['build/', '!build/keep.txt']);
      expect(reasons[0], isNull);
      expect(reasons[1], contains('git never looks inside build/'));
    });

    test('a folder rule further up, with other rules between', () {
      final reasons = dead(['build/', '/src/*.log', '!build/keep.txt']);
      expect(marked(reasons), ['3: ${reasons[2]}']);
      expect(reasons[2], contains('build/'));
    });

    test('a folder rule further down: git does not look inside it either way', () {
      expect(dead(['!build/keep.txt', 'build/'])[0], contains('git never looks inside build/'));
    });

    test('an anchored folder rule', () {
      expect(dead(['/build/', '!/build/keep.txt'])[1], contains('git never looks inside build/'));
    });

    test('a folder rule written without a leading slash, for a path with one', () {
      expect(dead(['build/', '!/build/x/keep.txt'])[1], contains('git never looks inside build/'));
    });

    test('a deeper folder rule of the path', () {
      final reasons = dead(['src/out/', '!src/out/x/keep.txt']);
      expect(reasons[0], isNull);
      expect(reasons[1], contains('git never looks inside src/out/'));
    });

    test('a folder rule in a .gitignore above', () {
      final reasons = dead(
        ['!build/keep.txt'],
        dir: 'docs',
        above: const [IgnoreRuleFile(dir: '', lines: ['build/'])],
      );
      expect(reasons[0], contains('git never looks inside build/'));
    });

    test('the folder rule of a nested file, read from that folder', () {
      final reasons = dead(['build/', '!build/keep.txt'], dir: 'docs');
      expect(reasons[0], isNull);
      expect(reasons[1], contains('build/'));
    });

    test('a wildcard folder rule that covers the path', () {
      expect(dead(['*/cache/', '!x/cache/keep.txt'])[1], contains('git never looks inside x/cache/'));
      expect(dead(['**/out/', '!a/b/out/x.log'])[1], contains('git never looks inside a/b/out/'));
    });

    test('a wildcard folder rule that does not reach that depth', () {
      final reasons = dead(['*/cache/', '/x/y/cache/keep.txt', '!x/y/cache/keep.txt']);
      expect(marked(reasons), isEmpty, reason: 'the file rule keeps the negation from the other reason too');
    });

    test('a pattern that excludes the folder but not as a folder is no proof', () {
      expect(dead(['build/*', '!build/keep.txt'])[1], isNull, reason: 'build/* excludes keep.txt: the negation does something');
    });

    test('a negation of the folder itself brings the folder back', () {
      expect(dead(['src/old/', '!src/old/'])[1], isNull);
    });

    test('and then a negation inside it can act again', () {
      expect(dead(['build/', '!build/', '!build/*.log']), [null, null, null]);
    });
  });

  group('a negation with nothing to re-include', () {
    test('the only rule in the file', () {
      expect(dead(['!x.log'])[0], 'nothing above excludes this');
      expect(dead(['# a comment', '', '!x.log'])[2], 'nothing above excludes this');
    });

    test('a wildcard negation, with no exclusion above at all', () {
      expect(dead(['!*.log'])[0], 'nothing above excludes this');
    });

    test('rules above that exclude other paths only', () {
      expect(dead(['*.tmp', '/src/', '!/x.log'])[2], 'nothing above excludes this');
    });

    test('a negation that matches at any depth is not judged against rules above', () {
      expect(dead(['*.tmp', '!x.log'])[1], isNull, reason: 'x.log at any depth is wider than this check reads');
    });

    test('an exclusion above that covers it: the negation works', () {
      expect(dead(['*.log', '!x.log'])[1], isNull);
      expect(dead(['*.log', '!keep/*.log'])[1], isNull, reason: 'a wildcard can still re-include');
      expect(dead(['x.log', '!x.log'])[1], isNull);
    });

    test('a folder exclusion above makes it dead, not alive', () {
      expect(dead(['x/', '!x/keep.log'])[1], contains('git never looks inside x/'));
    });

    test('an exclusion above in another file', () {
      expect(
        dead(['!/x.log'], above: const [IgnoreRuleFile(dir: '', lines: ['*.log'])]),
        [null],
      );
      expect(
        dead(['!/x.log'], above: const [IgnoreRuleFile(dir: '', lines: ['*.tmp'])]),
        ['nothing above excludes this'],
      );
    });

    test('a shape the check does not read is no proof either way', () {
      expect(dead(['[ab].log', '!/x.log'])[1], isNull, reason: 'a character class may exclude x.log');
    });

    test('a wildcard negation with no exclusion above is dead all the same', () {
      expect(dead(['!x*.log'])[0], 'nothing above excludes this');
      expect(dead(['!*.log', '*.tmp'])[0], 'nothing above excludes this');
    });
  });

  group('a repeated line', () {
    test('right under the same rule', () {
      expect(dead(['/x', '/x']), [null, 'the same rule is on line 1']);
    });

    test('with only comments and blank lines between', () {
      expect(dead(['/x', '# why', '', '/x'])[3], 'the same rule is on line 1');
    });

    test('an exclusion repeated with another exclusion between', () {
      expect(dead(['/x', '/y', '/x'])[2], 'the same rule is on line 1');
    });

    test('a negation repeated with an exclusion between gives the repeat work to do', () {
      expect(dead(['*.log', '!x.log', 'y.log', '!x.log'])[3], isNull);
    });

    test('a negation repeated with nothing between', () {
      expect(dead(['*.log', '!x.log', '!x.log'])[2], 'the same rule is on line 2');
    });

    test('an exclusion repeated with a negation between', () {
      expect(dead(['/x', '!x/keep', '/x'])[2], isNull, reason: 'the repeat excludes keep again');
    });

    test('a different line that means the same is not a repeat', () {
      expect(dead(['/x', 'x'])[1], isNull);
    });
  });

  group('lines that are not rules', () {
    test('comments, blanks, a lone ! and a lone slash stay unmarked', () {
      expect(dead(['# x', '', '   ', '!', '/']), [null, null, null, null, null]);
    });

    test('a rule that can act is left alone', () {
      expect(dead(['/build/', '*.log', '!keep.log']), [null, null, null]);
    });
  });
}
