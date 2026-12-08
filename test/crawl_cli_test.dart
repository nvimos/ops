import 'dart:io';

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

    test('depth and limit take any number; 0 means no limit', () {
      final args = parseCrawlArgs(['--crawl', '--depth', '40', '--limit', '0'])!;
      expect([args.depth, args.limit], [40, 0]);
    });

    test('a bad flag or number says what is wrong', () {
      void bad(List<String> args, String message) =>
          expect(() => parseCrawlArgs(args), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(message))));
      bad(['--crawl', '--depth'], '--depth needs a number');
      bad(['--crawl', '--depth', 'x'], '--depth needs a number');
      bad(['--crawl', '--limit', 'many'], '--limit needs a number');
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
      'C:/fake': [
        dir('C:/fake/zz'),
        dir('C:/fake/app'),
        dir('C:/fake/node_modules'),
        dir('C:/fake/plain'),
        dir('C:/fake/pub-cache'),
      ],
      'C:/fake/zz': [dir('C:/fake/zz/.git')],
      'C:/fake/app': [dir('C:/fake/app/.git'), dir('C:/fake/app/lib')],
      'C:/fake/plain': [dir('C:/fake/plain/deeper')],
      'C:/fake/plain/deeper': [],
    });

    Future<(int, String, String)> run(CrawlArgs args) async {
      final out = StringBuffer(), err = StringBuffer();
      final code = await runCrawl(args, out, err, lister: tree(), env: const Env({}, isWindows: true));
      return (code, out.toString(), err.toString());
    }

    test('the repos as found, then skips per reason, the slowest and widest, and the summary', () async {
      final (code, out, err) = await run(const CrawlArgs(folder: 'C:/fake', depth: 3));
      expect(code, 0);
      expect(err, isEmpty);
      final lines = out.trimRight().split('\n');
      expect(lines.sublist(0, 2), ['  git C:/fake/zz', '  git C:/fake/app'],
          reason: 'printed as the walk finds them, in that order, not sorted');
      expect(lines[2], 'skip-packages      2', reason: 'node_modules and pub-cache, counted in the report at the end');
      expect(lines.where((l) => l.startsWith('  git')), hasLength(2), reason: 'the report does not list the repos again');
      expect(lines.where((l) => l.startsWith(' slow')), isNotEmpty);
      expect(lines.where((l) => l.startsWith(' wide')), isNotEmpty);
      expect(lines.last, matches(RegExp(r'^ done .* ms  depth 3  \d+ folders  2 repos  2 skipped$')));
      expect(out, isNot(contains(' drop ')), reason: 'every skip is listed only with --skips');
    });

    test('--skips lists every skipped folder with its reason', () async {
      final (_, out, _) = await run(const CrawlArgs(folder: 'C:/fake', depth: 3, listSkips: true));
      expect(out, contains('skip-packages C:/fake/node_modules\n'));
      expect(out, contains('skip-packages C:/fake/pub-cache\n'));
      expect(out.indexOf('  git C:/fake/zz'), greaterThan(out.lastIndexOf('skip-packages C:/fake/')),
          reason: 'with --skips the repos wait for the end, after the skips');
      expect(skipTag('checksum names'), 'skip-checksums');
      expect(skipTag('dead-end group'), 'skip-dead-end');
      expect(skipTag('editor settings'), 'skip-editor');
      expect(skipTag('cache'), 'skip-cache');
    });

    test('a depth or limit not given is the one saved in Settings, else the default', () async {
      final dirTemp = Directory.systemTemp.createTempSync('crawl_saved');
      addTearDown(() => dirTemp.deleteSync(recursive: true));
      final file = File('${dirTemp.path}/state.json')..writeAsStringSync('{"settings":{"scanDepth":2,"scanFolderLimit":0}}');
      final saved = savedCrawlSettings(stateFile: file.path);
      expect((saved.depth, saved.limit), (2, 0));
      expect(savedCrawlSettings(stateFile: '${dirTemp.path}/none.json'), (depth: null, limit: null));
      file.writeAsStringSync('not json');
      expect(savedCrawlSettings(stateFile: file.path), (depth: null, limit: null), reason: 'a broken file is left alone');
      expect(file.readAsStringSync(), 'not json');

      final out = StringBuffer();
      await runCrawl(const CrawlArgs(folder: 'C:/fake'), out, StringBuffer(),
          saved: (depth: 2, limit: null), lister: tree(), env: const Env({}, isWindows: true));
      expect(out.toString(), contains('depth 2  '), reason: 'the saved depth');
      final given = StringBuffer();
      await runCrawl(const CrawlArgs(folder: 'C:/fake', depth: 3), given, StringBuffer(),
          saved: (depth: 2, limit: null), lister: tree(), env: const Env({}, isWindows: true));
      expect(given.toString(), contains('depth 3  '), reason: 'a flag wins');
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
