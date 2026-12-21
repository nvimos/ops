import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/query_filter.dart';

/// True when query [q] matches text [t]. Callers pass lowercased text (every app call site
/// does), so literal cases below use lowercase texts; regex, glob, brace and keyword cases
/// also run on mixed-case texts.
bool hits(String q, String t) => compileQueryMatcher(q)(t);

void main() {
  group('brace ranges', () {
    test('same-width range matches inside', () {
      expect(hits('TASK-{407..413}', 'xx task-410 yy'), isTrue);
      expect(hits('TASK-{407..413}', 'task-407'), isTrue);
      expect(hits('TASK-{407..413}', 'task-414'), isFalse);
    });

    test('crossing width without padding stays unpadded', () {
      expect(hits('^{98..102}\$', '98'), isTrue);
      expect(hits('^{98..102}\$', '100'), isTrue);
      expect(hits('^{98..102}\$', '098'), isFalse);
      expect(hits('^{98..102}\$', '103'), isFalse);
    });

    test('zero-padded endpoints pad to their width', () {
      expect(hits('^{08..10}\$', '08'), isTrue);
      expect(hits('^{08..10}\$', '09'), isTrue);
      expect(hits('^{08..10}\$', '10'), isTrue);
      expect(hits('^{08..10}\$', '8'), isFalse);
      expect(hits('^{098..102}\$', '098'), isTrue);
      expect(hits('^{098..102}\$', '100'), isTrue);
      expect(hits('^{098..102}\$', '98'), isFalse);
    });

    test('no endpoint padded means no padding', () {
      expect(hits('^{8..10}\$', '8'), isTrue);
      expect(hits('^{8..10}\$', '9'), isTrue);
      expect(hits('^{8..10}\$', '08'), isFalse);
    });

    test('descending ranges work, padded or not', () {
      expect(hits('^{413..407}\$', '410'), isTrue);
      expect(hits('^{413..407}\$', '406'), isFalse);
      expect(hits('^{010..08}\$', '008'), isTrue);
      expect(hits('^{010..08}\$', '009'), isTrue);
      expect(hits('^{010..08}\$', '010'), isTrue);
      expect(hits('^{010..08}\$', '08'), isFalse);
      expect(hits('^{010..08}\$', '8'), isFalse);
    });

    test('negative ranges work', () {
      expect(hits('^{-3..-1}\$', '-2'), isTrue);
      expect(hits('^{-3..-1}\$', '2'), isFalse);
      expect(hits('^{-08..-06}\$', '-08'), isTrue);
      expect(hits('^{-08..-06}\$', '-07'), isTrue);
      expect(hits('^{-08..-06}\$', '-7'), isFalse);
      expect(hits('^{-2..1}\$', '-1'), isTrue);
      expect(hits('^{-2..1}\$', '0'), isTrue);
      expect(hits('^{-2..1}\$', '1'), isTrue);
      expect(hits('^{-2..1}\$', '-02'), isFalse);
    });

    test('a range over the 10000 cap falls back to digits and returns promptly', () {
      final sw = Stopwatch()..start();
      final match = compileQueryMatcher('x{1..2000000000}');
      sw.stop();
      expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
      expect(match('x123456'), isTrue);
      expect(match('x'), isFalse);
      // 10001 entries: over the cap, so any digits match; 10000 entries: expanded, so only these.
      expect(hits('^{1..10001}\$', '123456'), isTrue);
      expect(hits('^{1..10000}\$', '10000'), isTrue);
      expect(hits('^{1..10000}\$', '123456'), isFalse);
    });

    test('endpoints past int64 neither throw nor hang', () {
      expect(hits('^x{99999999999999999999..100000000000000000000}\$', 'x99999999999999999999'), isTrue);
      expect(hits('x{1..99999999999999999999}', 'x42'), isTrue);
    });
  });

  group('boolean composition', () {
    test('precedence: NOT, then AND, then OR', () {
      expect(hits('alpha or beta and gamma', 'alpha'), isTrue);
      expect(hits('alpha or beta and gamma', 'beta'), isFalse);
      expect(hits('alpha or beta and gamma', 'beta gamma'), isTrue);
      expect(hits('alpha or beta and gamma', 'gamma'), isFalse);
      expect(hits('not alpha and beta', 'beta'), isTrue);
      expect(hits('not alpha and beta', 'alpha beta'), isFalse);
    });

    test('parentheses override precedence and give implicit AND', () {
      expect(hits('(alpha or beta) and gamma', 'alpha'), isFalse);
      expect(hits('(alpha or beta) and gamma', 'alpha gamma'), isTrue);
      expect(hits('alpha (gamma)', 'gamma alpha'), isTrue);
      expect(hits('not done', 'open'), isTrue);
      expect(hits('not done', 'done'), isFalse);
    });

    test('a dangling OR or NOT keeps the rest', () {
      expect(hits('alpha or', 'alpha'), isTrue);
      expect(hits('alpha or', 'beta'), isFalse);
      expect(hits('(alpha or)', 'alpha'), isTrue);
      expect(hits('alpha not', 'alpha'), isTrue);
      expect(hits('alpha not', 'beta'), isFalse);
      expect(hits('not', 'anything'), isTrue);
    });

    test('unbalanced parentheses are tolerated', () {
      expect(hits('(alpha or beta', 'beta'), isTrue);
      expect(hits('((alpha)', 'alpha'), isTrue);
      expect(hits('alpha)', 'alpha'), isTrue);
      expect(hits('alpha)', 'beta'), isFalse);
    });
  });

  group('phrases and keywords', () {
    test('spaces inside an atom are one phrase, in order', () {
      expect(hits('task 410', 'xx task 410 yy'), isTrue);
      expect(hits('task 410', '410 task'), isFalse);
      expect(hits('task 410', 'task410'), isFalse);
      expect(hits('alpha gamma', 'gamma alpha'), isFalse);
      expect(hits('alpha and gamma', 'gamma alpha'), isTrue);
    });

    test('a keyword inside a word is not a keyword', () {
      expect(hits('orange', 'orange juice'), isTrue);
      expect(hits('android', 'android phone'), isTrue);
    });
  });

  group('slash literals and literal paths', () {
    test('a slash-wrapped regex may hold parentheses', () {
      expect(hits('/TASK-4(0[9]|1[0-3])/', 'xx task-412 yy'), isTrue);
      expect(hits('/task-4[0-9]/', 'xx task-45 yy'), isTrue);
      expect(hits('/task-4[0-9]/', 'task-4x'), isFalse);
    });

    test('a leading slash that does not close is a literal path', () {
      expect(hits('/usr/lib/foo', '/usr/lib/foo/bar'), isTrue);
      expect(hits('/usr/lib/foo', 'a/usr/libx'), isFalse);
      expect(hits('/a/b', '/a/b'), isTrue);
      expect(hits('/a/b', 'zzz a b'), isFalse);
      expect(hits('//srv/share', '//srv/share/x'), isTrue);
    });

    test('a drive path and a backslash path are literal', () {
      expect(hits('c:/work/repo', 'c:/work/repo/src'), isTrue);
      expect(hits('c:/work/repo', 'c:/work'), isFalse);
      expect(hits(r'src\state\history.dart', r'src\state\history.dart'), isTrue);
      expect(hits(r'src\state\history.dart', 'src/state/history.dart'), isFalse);
    });

    test('a path atom is not globbed', () {
      expect(hits('/a/b*', '/a/b*'), isTrue);
      expect(hits('/a/b*', '/a/bxyz'), isFalse);
    });

    test('a mid-path slash stays a plain substring', () {
      expect(hits('fake/b', 'c:/fake/b'), isTrue);
      expect(hits('origin/', 'origin/main'), isTrue);
    });
  });

  group('globs', () {
    test('star and question mark, dots literal', () {
      expect(hits('task-4*', 'xx task-45 yy'), isTrue);
      expect(hits('task-?0?', 'task-405'), isTrue);
      expect(hits('task-?0?', 'task-45'), isFalse);
      expect(hits('*.md', 'a/b.md'), isTrue);
      expect(hits('*.md', 'a/bxmd'), isFalse);
    });
  });

  group('invalid regex fallback', () {
    test('an invalid bare regex is a literal substring', () {
      expect(hits('foo[', 'foo[x'), isTrue);
      expect(hits('foo[', 'foobar'), isFalse);
    });

    test('an invalid slash regex is a literal substring and does not throw', () {
      expect(hits('/foo(/', '/foo(/'), isTrue);
      expect(hits('/foo(/', 'foo('), isFalse);
    });
  });

  group('case-insensitivity through the public API', () {
    test('the query is lowercased inside compileQueryMatcher', () {
      expect(hits('HELLO', 'xxhelloxx'), isTrue);
      expect(hits('FOO OR BAR', 'xxbarxx'), isTrue);
      expect(hits('Not Done', 'open'), isTrue);
    });

    test('regex, glob and brace atoms match mixed-case text', () {
      expect(hits('Task-4[0-9]', 'XXTASK-45XX'), isTrue);
      expect(hits('TASK-4*', 'XXTASK-45XX'), isTrue);
      expect(hits('TASK-{407..413}', 'xx task-410 xx'), isTrue);
    });

    test('an empty query matches everything', () {
      expect(hits('', 'anything'), isTrue);
      expect(hits('   ', 'anything'), isTrue);
    });
  });
}
