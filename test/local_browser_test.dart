import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/browser.dart';
import 'package:nvimos_poc/local/paths.dart';
import 'package:nvimos_poc/local/system.dart';

/// A directory tree in memory: [tree] maps a directory to its subdirectories,
/// [repos] are the ones holding a `.git`. A listing in [blocked] waits for its
/// completer, so a test can act while the walk is in the middle.
class BlockingLister implements DirectoryLister {
  BlockingLister(this.tree, {this.repos = const {}});

  final Map<String, List<DirEntry>> tree;
  final Set<String> repos;
  final Map<String, Completer<void>> blocked = {};
  final List<String> listed = [];

  /// The paths [exists] was asked about.
  final List<String> probed = [];

  static String _clean(String path) => path.replaceAll(r'\', '/');

  @override
  Future<List<DirEntry>> list(String path) async {
    final clean = _clean(path);
    listed.add(clean);
    final gate = blocked[clean];
    if (gate != null) await gate.future;
    return [...?tree[clean], if (repos.contains(clean)) dir('$clean/.git')];
  }

  @override
  Future<bool> exists(String path) async {
    final clean = _clean(path);
    probed.add(clean);
    return clean.endsWith('/.git') && repos.contains(clean.substring(0, clean.length - 5));
  }

  RepoBrowser browser(String start, {void Function(ScanReport)? onReport}) => RepoBrowser(
        startDirectory: start,
        lister: this,
        onReport: onReport,
        env: const Env({}, isWindows: true),
      );
}

DirEntry dir(String path) => DirEntry(path, isDirectory: true);
DirEntry file(String path) => DirEntry(path, isDirectory: false);

/// Let the walk run until [done] holds, without a real timer racing it.
Future<void> until(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await pumpEventQueue();
  }
  expect(done(), isTrue);
}

void main() {
  test('the first repositories show before the scan ends', () async {
    final fake = BlockingLister({
      'C:/fake': [dir('C:/fake/a'), dir('C:/fake/slow')],
      'C:/fake/slow': [dir('C:/fake/slow/b')],
    }, repos: {'C:/fake/a', 'C:/fake/slow/b'});
    fake.blocked['C:/fake/slow'] = Completer<void>();
    final browser = fake.browser('C:/fake');
    addTearDown(browser.dispose);

    final scan = browser.scan();
    await until(() => fake.listed.contains('C:/fake/slow'));
    expect(browser.scanning, isTrue);
    expect(browser.repos, ['C:/fake/a']);

    fake.blocked['C:/fake/slow']!.complete();
    await scan;
    expect(browser.scanning, isFalse);
    expect(browser.repos, ['C:/fake/a', 'C:/fake/slow/b']);
  });

  test('up during a scan cancels it: the old walk lists nothing more', () async {
    final reports = <ScanReport>[];
    final fake = BlockingLister({
      'C:/fake': [dir('C:/fake/other')],
      'C:/fake/deep': [dir('C:/fake/deep/x')],
      'C:/fake/deep/x': [dir('C:/fake/deep/x/y')],
      'C:/fake/deep/x/y': [dir('C:/fake/deep/x/y/z')],
    }, repos: {'C:/fake/other'});
    fake.blocked['C:/fake/deep/x'] = Completer<void>();
    final browser = fake.browser('C:/fake/deep', onReport: reports.add);
    addTearDown(browser.dispose);

    final old = browser.scan();
    await until(() => fake.listed.contains('C:/fake/deep/x'));
    final up = browser.up();
    fake.blocked['C:/fake/deep/x']!.complete();
    await Future.wait([old, up]);
    await browser.idle();

    expect(fake.listed, isNot(contains('C:/fake/deep/x/y')));
    expect(browser.directory, 'C:/fake');
    expect(browser.repos, ['C:/fake/other']);
    expect(browser.scanning, isFalse);
    expect(reports.map((report) => report.directory), ['C:/fake']);
  });

  test('a finished scan reports the slowest and the widest listings', () async {
    ScanReport? report;
    final fake = BlockingLister({
      'C:/fake': [dir('C:/fake/a'), dir('C:/fake/b'), dir('C:/fake/c')],
      'C:/fake/a': [dir('C:/fake/a/1'), dir('C:/fake/a/2')],
    });
    final browser = fake.browser('C:/fake', onReport: (r) => report = r);
    addTearDown(browser.dispose);
    await browser.scan();
    expect(report, isNotNull);
    expect(report!.widest.first.path, 'C:/fake');
    expect(report!.widest.first.entries, 3);
    expect(report!.slowest, isNotEmpty);
    expect(report!.detail, contains('slowest listings:'));
    expect(report!.detail, contains('widest directories:'));
  });

  test('a link is never walked', () async {
    final fake = BlockingLister({
      'C:/fake': [
        const DirEntry('C:/fake/junction', isDirectory: true, isLink: true),
        const DirEntry('C:/fake/f.txt', isDirectory: false),
      ],
    });
    final browser = fake.browser('C:/fake');
    addTearDown(browser.dispose);
    await browser.scan();
    expect(fake.listed, ['C:/fake']);
  });

  test('a repository is told from its listing; only the last level is probed', () async {
    final fake = BlockingLister({
      'C:/fake': [dir('C:/fake/a'), dir('C:/fake/plain')],
      'C:/fake/plain': [dir('C:/fake/plain/deep')],
    }, repos: {'C:/fake/a', 'C:/fake/plain/deep'});
    final browser = fake.browser('C:/fake')..maxDepth = 2;
    addTearDown(browser.dispose);
    await browser.scan();
    expect(browser.repos, ['C:/fake/a', 'C:/fake/plain/deep']);
    expect(fake.probed, ['C:/fake/plain/deep/.git'], reason: 'one stat, for the folder at the depth limit');
    expect(fake.listed, isNot(contains('C:/fake/plain/deep')));
  });

  test('caches are skipped by name, place or layout; build is walked', () async {
    final fake = BlockingLister({
      'C:/fake': [
        dir('C:/fake/node_modules'),
        dir('C:/fake/AppData'),
        dir('C:/fake/Windows'),
        dir('C:/fake/build'),
        dir('C:/fake/target'),
        dir('C:/fake/profile'),
        dir('C:/fake/store'),
        dir('C:/fake/bin'),
        dir('C:/fake/vendor'),
        dir('C:/fake/wp-includes'),
        dir('C:/fake/wp-admin'),
        dir('C:/fake/wp-content'),
        dir('C:/fake/php'),
        dir('C:/fake/gomods'),
      ],
      'C:/fake/wp-includes': [dir('C:/fake/wp-includes/blocks')],
      'C:/fake/wp-admin': [dir('C:/fake/wp-admin/css')],
      // plugins and themes are the user's: walked, and a checkout in there is found
      'C:/fake/wp-content': [dir('C:/fake/wp-content/my-plugin')],
      'C:/fake/bin': [dir('C:/fake/bin/tool')],
      'C:/fake/vendor': [dir('C:/fake/vendor/lib')],
      // Composer's vendor folder and Go's, under other names.
      'C:/fake/php': [file('C:/fake/php/autoload.php'), dir('C:/fake/php/composer'), dir('C:/fake/php/acme')],
      'C:/fake/gomods': [file('C:/fake/gomods/modules.txt'), dir('C:/fake/gomods/golang.org')],
      'C:/fake/AppData': [dir('C:/fake/AppData/Local')],
      'C:/fake/AppData/Local': [dir('C:/fake/AppData/Local/Temp')],
      // An output folder that happens to hold a checkout: must be found.
      'C:/fake/build': [dir('C:/fake/build/tool')],
      // A Rust build cache under a name people use themselves.
      'C:/fake/target': [
        dir('C:/fake/target/deps'),
        dir('C:/fake/target/incremental'),
        dir('C:/fake/target/build'),
        dir('C:/fake/target/examples'),
      ],
      'C:/fake/profile': [file('C:/fake/profile/Local State'), dir('C:/fake/profile/Default')],
      // A store keyed by checksum: folders 00-ff.
      'C:/fake/store': [for (final h in '0123456789abcdef'.split('')) dir('C:/fake/store/$h$h')],
    }, repos: {'C:/fake/build/tool', 'C:/fake/wp-content/my-plugin'});
    final browser = fake.browser('C:/fake');
    addTearDown(browser.dispose);
    await browser.scan();
    expect(browser.repos, ['C:/fake/build/tool', 'C:/fake/wp-content/my-plugin']);
    for (final name in ['node_modules', 'bin', 'vendor', 'wp-includes', 'wp-admin']) {
      expect(fake.listed, isNot(contains('C:/fake/$name')), reason: name);
    }
    expect(fake.listed, isNot(contains('C:/fake/AppData/Local/Temp')));
    expect(fake.listed, contains('C:/fake/Windows'), reason: 'only a drive root\'s Windows is the system');
    for (final cache in ['target', 'profile', 'store', 'php', 'gomods']) {
      expect(fake.listed.where((path) => path.startsWith('C:/fake/$cache/')), isEmpty, reason: cache);
    }
  });

  test('the folder limit stops the walk, and says how to go on', () async {
    final fake = BlockingLister({
      'C:/fake': [for (var i = 0; i < 10; i++) dir('C:/fake/d$i')],
    }, repos: {'C:/fake/d9'});
    final browser = fake.browser('C:/fake')..maxFolders = 4;
    addTearDown(browser.dispose);
    await browser.scan();
    expect(fake.listed.length, 4, reason: 'the root and three more; the fifth folder is over the limit');
    expect(browser.error, contains('stopped after 4 folders'));
    expect(browser.error, contains('Settings'));

    browser.maxFolders = RepoBrowser.folderLimitDefault;
    await browser.scan();
    expect(browser.error, isNull);
    expect(browser.repos, ['C:/fake/d9']);
  });

  test('a limit or depth of 0 means no limit', () async {
    final fake = BlockingLister({
      'C:/fake': [for (var i = 0; i < 10; i++) dir('C:/fake/d$i')],
      'C:/fake/d0': [dir('C:/fake/d0/a')],
      'C:/fake/d0/a': [dir('C:/fake/d0/a/b')],
      'C:/fake/d0/a/b': [dir('C:/fake/d0/a/b/c')],
    }, repos: {'C:/fake/d0/a/b/c'});
    final browser = fake.browser('C:/fake')
      ..maxFolders = 0
      ..maxDepth = 0;
    addTearDown(browser.dispose);
    await browser.scan();
    expect(browser.error, isNull);
    expect(browser.repos, ['C:/fake/d0/a/b/c'], reason: 'deeper than any default, found');
    browser.maxDepth = 2;
    await browser.scan();
    expect(browser.repos, isEmpty, reason: 'a depth of 2 stops above it');
  });

  test('a catalogue (a folder per letter) is skipped; a few letter folders are not', () async {
    final fake = BlockingLister({
      'C:/fake': [dir('C:/fake/roms'), dir('C:/fake/mine'), dir('C:/fake/pub-cache')],
      'C:/fake/roms': [for (final c in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('')) dir('C:/fake/roms/$c')],
      'C:/fake/mine': [dir('C:/fake/mine/a'), dir('C:/fake/mine/b'), dir('C:/fake/mine/src')],
    }, repos: {'C:/fake/mine/a'});
    final browser = fake.browser('C:/fake');
    addTearDown(browser.dispose);
    await browser.scan();
    expect(fake.listed.where((path) => path.startsWith('C:/fake/roms/')), isEmpty);
    expect(fake.listed, isNot(contains('C:/fake/pub-cache')));
    expect(browser.repos, ['C:/fake/mine/a']);
  });

  test('many dead-end folders are sampled, then skipped; one with something in it stops that', () async {
    String game(int i) => 'C:/fake/games/g$i';
    String other(int i) => 'C:/fake/other/o$i';
    final fake = BlockingLister({
      'C:/fake': [dir('C:/fake/games'), dir('C:/fake/other'), dir('C:/fake/few')],
      'C:/fake/games': [for (var i = 0; i < 60; i++) dir(game(i))],
      for (var i = 0; i < 60; i++) game(i): [file('${game(i)}/a.z80')],
      'C:/fake/other': [for (var i = 0; i < 60; i++) dir(other(i))],
      // the third folder has a subfolder: the group is not dead ends
      other(2): [dir('${other(2)}/saves')],
      'C:/fake/few': [for (var i = 0; i < 30; i++) dir('C:/fake/few/f$i')],
    });
    final browser = fake.browser('C:/fake');
    addTearDown(browser.dispose);
    await browser.scan();
    expect(fake.listed.where((path) => path.startsWith('C:/fake/games/')).length, 8, reason: 'the sample');
    expect(fake.listed.where((path) => path.startsWith('C:/fake/other/o')).length, 60 + 1, reason: '60 and saves');
    expect(fake.listed.where((path) => path.startsWith('C:/fake/few/')).length, 30, reason: 'under 40: all');
  });

  test('a repository among the first folders keeps the whole group walked', () async {
    final fake = BlockingLister({
      'C:/fake': [dir('C:/fake/many')],
      'C:/fake/many': [for (var i = 0; i < 50; i++) dir('C:/fake/many/m$i')],
    }, repos: {'C:/fake/many/m1', 'C:/fake/many/m45'});
    final browser = fake.browser('C:/fake');
    addTearDown(browser.dispose);
    await browser.scan();
    expect(browser.repos, ['C:/fake/many/m1', 'C:/fake/many/m45']);
  });

  test('an installed program is skipped by its marker or its libraries; a plain folder with a repo is not', () async {
    List<DirEntry> dlls(String folder, int n) => [for (var i = 0; i < n; i++) file('$folder/lib$i.dll')];
    final fake = BlockingLister({
      'C:/fake': [
        dir('C:/fake/inno'),
        dir('C:/fake/unity'),
        dir('C:/fake/steam'),
        dir('C:/fake/libs16'),
        dir('C:/fake/libs15'),
        dir('C:/fake/libs20'),
        dir('C:/fake/prefix'),
        dir('C:/fake/twodirs'),
      ],
      'C:/fake/inno': [file('C:/fake/inno/unins000.exe'), dir('C:/fake/inno/inner')],
      'C:/fake/unity': [file('C:/fake/unity/UnityPlayer.dll'), dir('C:/fake/unity/inner')],
      'C:/fake/steam': [file('C:/fake/steam/steam_api64.dll'), dir('C:/fake/steam/inner')],
      'C:/fake/libs16': [...dlls('C:/fake/libs16', 16), file('C:/fake/libs16/app.exe'), dir('C:/fake/libs16/inner')],
      // 15 libraries with a program, and 20 without one: both are walked
      'C:/fake/libs15': [...dlls('C:/fake/libs15', 15), file('C:/fake/libs15/app.exe'), dir('C:/fake/libs15/mod')],
      'C:/fake/libs20': [...dlls('C:/fake/libs20', 20), dir('C:/fake/libs20/mod')],
      'C:/fake/prefix': [dir('C:/fake/prefix/bin'), dir('C:/fake/prefix/lib'), dir('C:/fake/prefix/share')],
      'C:/fake/twodirs': [dir('C:/fake/twodirs/bin'), dir('C:/fake/twodirs/lib'), dir('C:/fake/twodirs/proj')],
    }, repos: {'C:/fake/libs15/mod', 'C:/fake/libs20/mod', 'C:/fake/twodirs/proj'});
    final browser = fake.browser('C:/fake');
    addTearDown(browser.dispose);
    await browser.scan();
    for (final skipped in ['inno', 'unity', 'steam', 'libs16', 'prefix']) {
      expect(fake.listed.where((path) => path.startsWith('C:/fake/$skipped/')), isEmpty, reason: skipped);
    }
    expect(browser.repos, ['C:/fake/libs15/mod', 'C:/fake/libs20/mod', 'C:/fake/twodirs/proj']);
  });

  test('a coding tool\'s state folder is skipped, but not the worktrees in it', () async {
    final fake = BlockingLister({
      'C:/fake': [dir('C:/fake/.claude'), dir('C:/fake/.grok'), dir('C:/fake/proj')],
      'C:/fake/.claude': [dir('C:/fake/.claude/projects'), dir('C:/fake/.claude/plugins'), dir('C:/fake/.claude/worktrees')],
      'C:/fake/.claude/worktrees': [dir('C:/fake/.claude/worktrees/job1')],
      'C:/fake/.grok': [dir('C:/fake/.grok/vendor'), dir('C:/fake/.grok/cache'), dir('C:/fake/.grok/worktrees')],
      'C:/fake/.grok/worktrees': [dir('C:/fake/.grok/worktrees/job2')],
      // a project's own `.claude` is not the tool's: nothing to skip here, and no `.claude` parent
      'C:/fake/proj': [dir('C:/fake/proj/plugins')],
    }, repos: {'C:/fake/.claude/worktrees/job1', 'C:/fake/.grok/worktrees/job2', 'C:/fake/proj/plugins'});
    final browser = fake.browser('C:/fake');
    addTearDown(browser.dispose);
    await browser.scan();
    expect(browser.repos, [
      'C:/fake/.claude/worktrees/job1',
      'C:/fake/.grok/worktrees/job2',
      'C:/fake/proj/plugins',
    ]);
    for (final skipped in ['.claude/projects', '.claude/plugins', '.grok/vendor', '.grok/cache']) {
      expect(fake.listed, isNot(contains('C:/fake/$skipped')), reason: skipped);
    }
  });

  test('game saves under Documents are skipped; the same names elsewhere are walked', () async {
    final fake = BlockingLister({
      'C:/fake': [dir('C:/fake/documents'), dir('C:/fake/ws')],
      'C:/fake/documents': [dir('C:/fake/documents/My Games'), dir('C:/fake/documents/proj')],
      'C:/fake/documents/My Games': [dir('C:/fake/documents/My Games/Fo'), dir('C:/fake/documents/My Games/Game Save')],
      'C:/fake/documents/My Games/Fo': [dir('C:/fake/documents/My Games/Fo/Saves')],
      'C:/fake/documents/My Games/Fo/Saves': [dir('C:/fake/documents/My Games/Fo/Saves/_keep')],
      'C:/fake/ws': [dir('C:/fake/ws/saves')],
      'C:/fake/ws/saves': [dir('C:/fake/ws/saves/tool')],
    }, repos: {'C:/fake/documents/proj', 'C:/fake/ws/saves/tool'});
    final browser = fake.browser('C:/fake');
    addTearDown(browser.dispose);
    await browser.scan();
    expect(browser.repos, ['C:/fake/documents/proj', 'C:/fake/ws/saves/tool']);
    expect(fake.listed, isNot(contains('C:/fake/documents/My Games/Fo/Saves')));
    expect(fake.listed, isNot(contains('C:/fake/documents/My Games/Game Save')));
    expect(fake.listed, contains('C:/fake/ws/saves'), reason: 'not under Documents');
  });

  test('system folders are skipped at the root of any drive', () async {
    final fake = BlockingLister({
      'D:/': [dir('D:/Windows'), dir(r'D:/$Recycle.Bin'), dir('D:/Program Files'), dir('D:/src')],
    });
    final browser = fake.browser('D:/');
    addTearDown(browser.dispose);
    await browser.scan();
    expect(fake.listed, ['D:/', 'D:/src']);
  });

  test('canonicalPath follows the injected platform, not the host', () {
    expect(canonicalPath('D:/', windows: true), 'D:/');
    expect(canonicalPath('D:/', windows: false), 'D:');
    expect(canonicalPath(r'C:\Users\me', windows: true), 'C:/Users/me');
    expect(canonicalPath('a//b/./c', windows: false), 'a/b/c');
  });
}
