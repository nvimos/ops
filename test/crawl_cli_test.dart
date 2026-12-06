import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/browser.dart';
import 'package:nvimos_poc/local/crawl_cli.dart';
import 'package:nvimos_poc/local/system.dart';

import 'support/fake_system.dart';

DirEntry dir(String path) => DirEntry(path, isDirectory: true);

void main() {
  group('arguments', () {
    test('without --crawl the app starts as usual', () {
      expect(parseCrawlArgs([]), isNull);
      expect(parseCrawlArgs(['C:/work']), isNull);
      expect(parseCrawlArgs(['localhost:6666']), isNull);
    });

    test('a folder and the flags, in any order', () {
      final args = parseCrawlArgs(['--depth', '4', '--crawl', 'C:/work', '--skips', '--limit', '5000'])!;
      expect(args.folder, 'C:/work');
      expect(args.depth, 4);
      expect(args.limit, 5000);
      expect(args.listSkips, isTrue);
      final bare = parseCrawlArgs(['--crawl'])!;
      expect([bare.folder, bare.depth, bare.limit, bare.listSkips, bare.help], [null, null, null, false, false]);
      expect(parseCrawlArgs(['--crawl', '-h'])!.help, isTrue);
    });

    test('a bad flag or number says what is wrong', () {
      void bad(List<String> args, String message) =>
          expect(() => parseCrawlArgs(args), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(message))));
      bad(['--crawl', '--depth'], '--depth needs a number');
      bad(['--crawl', '--depth', '0'], 'from 1 to 12');
      bad(['--crawl', '--depth', 'x'], '--depth needs a number');
      bad(['--crawl', '--limit', '10'], 'from 1000 to 1000000');
      bad(['--crawl', '--nope'], 'unknown flag --nope');
      bad(['--crawl', 'a', 'b'], 'one folder only');
    });
  });

  test('a flag that is not --crawl is a typo, not a Neovim address', () {
    expect(strayFlag(['--crawn', 'C:/Users']), '--crawn');
    expect(strayFlag(['C:/work', '--depth', '3']), '--depth');
    expect(strayFlag(['--crawl', '--depth', '3']), isNull);
    expect(strayFlag(['C:/work']), isNull);
    expect(strayFlag(['localhost:6666']), isNull);
    expect(strayFlag([]), isNull);
  });

  group('report', () {
    FakeLister tree() => FakeLister(dirs: {
      'C:/fake': [dir('C:/fake/app'), dir('C:/fake/node_modules'), dir('C:/fake/plain'), dir('C:/fake/pub-cache')],
      'C:/fake/app': [dir('C:/fake/app/.git'), dir('C:/fake/app/lib')],
      'C:/fake/plain': [dir('C:/fake/plain/deeper')],
      'C:/fake/plain/deeper': [],
    });

    Future<(int, String, String)> run(CrawlArgs args) async {
      final out = StringBuffer(), err = StringBuffer();
      final code = await runCrawl(args, out, err, lister: tree(), env: const Env({}, isWindows: true));
      return (code, out.toString(), err.toString());
    }

    test('matches, skips per reason, the slowest and widest, and the summary', () async {
      final (code, out, err) = await run(const CrawlArgs(folder: 'C:/fake', depth: 3));
      expect(code, 0);
      expect(err, isEmpty);
      final lines = out.trimRight().split('\n');
      expect(lines.first, 'match C:/fake/app');
      expect(lines, contains(' skip      2 packages'), reason: 'node_modules and pub-cache');
      expect(lines.where((l) => l.startsWith(' slow')), isNotEmpty);
      expect(lines.where((l) => l.startsWith(' wide')), isNotEmpty);
      expect(lines.last, matches(RegExp(r'^ done .* ms  depth 3  \d+ folders  1 repos  2 skipped$')));
      expect(out, isNot(contains(' drop ')), reason: 'every skip is listed only with --skips');
    });

    test('--skips lists every skipped folder with its reason', () async {
      final (_, out, _) = await run(const CrawlArgs(folder: 'C:/fake', depth: 3, listSkips: true));
      expect(out, contains(' drop packages  C:/fake/node_modules\n'));
      expect(out, contains(' drop packages  C:/fake/pub-cache\n'));
    });

    test('a folder that is not there is an error with exit code 1; --help prints the usage', () async {
      final (code, out, err) = await run(const CrawlArgs(folder: 'C:/nowhere'));
      expect(code, 1);
      expect(out, isEmpty);
      expect(err, 'not a folder: C:/nowhere\n');
      final (helpCode, helpOut, _) = await run(const CrawlArgs(help: true));
      expect(helpCode, 0);
      expect(helpOut, contains('usage: ops.exe --crawl'));
    });

    test('a walk cut off by the limit says how to go on', () {
      const report = ScanReport(
        directory: 'C:/',
        depth: 7,
        visited: 20000,
        found: 0,
        skipped: 0,
        elapsed: Duration(seconds: 3),
        slowest: [],
        widest: [],
        stopped: true,
      );
      expect(formatCrawl(report, const []), contains(' stop at the folder limit; raise it with --limit'));
    });
  });
}
