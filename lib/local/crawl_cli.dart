import 'dart:convert';
import 'dart:io';

import '../state/prefs.dart' show Settings;
import 'browser.dart';
import 'paths.dart';
import 'system.dart';

/// `ops.exe --crawl [folder] [--depth N] [--limit N] [--skips]`: the Repos crawl without the window.
class CrawlArgs {
  const CrawlArgs({this.folder, this.depth, this.limit, this.listSkips = false, this.help = false});

  /// The folder to walk from; null for the current folder.
  final String? folder;
  final int? depth;
  final int? limit;

  /// Print every skipped folder with its reason, not only the counts per reason.
  final bool listSkips;
  final bool help;
}

const crawlUsage = '''
usage: ops.exe --crawl [folder] [--depth N] [--limit N] [--skips]
  folder    where to walk from (default: the current folder)
  --depth   levels below it; 0 = no limit (default: the Settings value, else ${RepoBrowser.depthDefault})
  --limit   folders to open before stopping; 0 = no limit (default: the Settings value, else ${RepoBrowser.folderLimitDefault})
  --skips   print every skipped folder as skip-<reason> <path>, live; the repos come at the end''';

/// The crawl command in [args], or null when [args] is not one (the app starts as usual).
/// Throws [FormatException] with the problem for a bad flag or number.
CrawlArgs? parseCrawlArgs(List<String> args) {
  if (!args.contains('--crawl')) return null;
  String? folder;
  int? depth;
  int? limit;
  var listSkips = false;
  var help = false;

  int number(String flag, int index) {
    final value = index < args.length ? int.tryParse(args[index]) : null;
    if (value == null) throw FormatException('$flag needs a number (0 = no limit)');
    return value;
  }

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    switch (arg) {
      case '--crawl':
        break;
      case '--skips':
        listSkips = true;
      case '--help' || '-h':
        help = true;
      case '--depth':
        depth = number(arg, ++i);
      case '--limit':
        limit = number(arg, ++i);
      default:
        if (arg.startsWith('-')) throw FormatException('unknown flag $arg');
        if (folder != null) throw FormatException('one folder only, got $folder and $arg');
        folder = arg;
    }
  }
  return CrawlArgs(folder: folder, depth: depth, limit: limit, listSkips: listSkips, help: help);
}

/// The first `--flag` on a command line that is not a crawl: the app takes a folder or an address,
/// so a flag there is a typo (`--crawn`), and starting the window would hide it.
String? strayFlag(List<String> args) {
  if (args.contains('--crawl')) return null;
  for (final arg in args) {
    if (arg.startsWith('--')) return arg;
  }
  return null;
}

/// The crawl depth and folder limit saved from Settings, for a flag that is not given. Read only: a
/// missing or broken state file gives nulls (the built-in defaults apply) and is left as it is.
/// [stateFile] replaces `%APPDATA%/nvimos/state.json` (tests).
({int? depth, int? limit}) savedCrawlSettings({String? stateFile}) {
  try {
    final path = stateFile ?? (appDataBase() == null ? null : '${appDataBase()}/nvimos/state.json');
    if (path == null) return (depth: null, limit: null);
    final settings = (jsonDecode(File(path).readAsStringSync()) as Map)['settings'] as Map?;
    int? number(String key) => settings?[key] is int ? settings![key] as int : null;
    return (depth: number(Settings.scanDepthKey), limit: number(Settings.scanFolderLimitKey));
  } catch (_) {
    return (depth: null, limit: null);
  }
}

/// Walk, print the report to [out], and return the exit code: 0 done, 1 the folder is not readable.
/// A depth or limit not given in [args] is the one in [saved] (the Settings values), else the default.
/// [lister] and [env] replace the file system (tests).
Future<int> runCrawl(
  CrawlArgs args,
  StringSink out,
  StringSink err, {
  ({int? depth, int? limit}) saved = (depth: null, limit: null),
  DirectoryLister lister = const SystemDirectoryLister(),
  Env? env,
}) async {
  if (args.help) {
    out.writeln(crawlUsage);
    return 0;
  }
  final folder = args.folder ?? Directory.current.path;
  if (!await lister.exists(folder)) {
    err.writeln('not a folder: $folder');
    return 1;
  }
  ScanReport? report;
  final browser = RepoBrowser(
    startDirectory: folder,
    maxDepth: args.depth ?? saved.depth ?? RepoBrowser.depthDefault,
    maxFolders: args.limit ?? saved.limit ?? RepoBrowser.folderLimitDefault,
    lister: lister,
    env: env,
    onReport: (r) => report = r,
  );
  // What streams while the walk goes on, so the two kinds of lines never mix: with --skips each
  // skipped folder is printed at once and the repos wait for the end (in the order found); without
  // it each repo is printed at once and the skips are counted at the end.
  if (args.listSkips) {
    browser.onSkip = (path, reason) => out.writeln('${skipTag(reason)} $path');
  } else {
    browser.onFound = (path) => out.writeln(_line('git', path));
  }
  try {
    await browser.scan();
    out.write(formatCrawl(report!, args.listSkips ? browser.foundInOrder : const []));
  } finally {
    browser.dispose();
  }
  return 0;
}

String _line(String kind, String text) => '${kind.padLeft(5)} $text';

/// One word for a skip reason, for the report: `skip-packages`, `skip-dead-end`. The generic noun of a
/// reason (names, group, settings, files, data, state) is left out where the rest says it.
String skipTag(String reason) => 'skip-${_skipWords[reason] ?? reason.replaceAll(' ', '-')}';

const _skipWords = {
  'bare repository': 'bare',
  'browser cache': 'browser-cache',
  'browser profile': 'browser-profile',
  'catalogue': 'catalogue',
  'checksum folders': 'checksum-folders',
  'checksum names': 'checksums',
  'dead-end group': 'dead-end',
  'editor settings': 'editor',
  'game saves': 'saves',
  'go packages': 'go',
  'install prefix': 'prefix',
  'installed program': 'installed',
  'php packages': 'php',
  'python environment': 'python',
  'temporary files': 'temp',
  'tool state': 'tool-state',
  'version control data': 'vcs',
  'wordpress core': 'wordpress',
};

/// The report, printed when the walk is over: one line per item, the kind first and right-aligned.
/// The skips per reason come first, then the repositories in [repos] order (the order the walk found
/// them), then the timings and the summary. Without `--skips` the `git` lines were printed as the walk
/// found them, and [repos] is empty; with `--skips` every `drop` line was printed as the walk skipped
/// the folder, and the repositories are held back for here.
///
/// ```
/// skip-packages C:/Users/me/node_modules   (only with --skips, live)
/// skip-packages     12
///   git C:/Users/me/ws/app
///  slow  20 ms   162 entries  C:/Users/me/Pictures
///  wide  10 ms   884 entries  C:/Users/me/Documents/Saves
///  done 1.8 s  depth 7  2356 folders  48 repos  61 skipped
/// ```
String formatCrawl(ScanReport report, List<String> repos) {
  final lines = <String>[];
  const line = _line;
  final reasons = report.skipReasons.entries.toList()
    ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
  for (final reason in reasons) {
    lines.add('${skipTag(reason.key)} ${reason.value.toString().padLeft(6)}');
  }
  for (final repo in repos) {
    lines.add(line('git', repo));
  }
  // slow and wide share one layout, time then entries, each right-aligned to the longest of both lists
  final samples = [...report.slowest, ...report.widest];
  final msWidth = samples.fold<int>(0, (n, s) => _ms(s.took).length > n ? _ms(s.took).length : n);
  final entriesWidth = samples.fold<int>(0, (n, s) => '${s.entries}'.length > n ? '${s.entries}'.length : n);
  String sampleLine(String kind, ScanSample s) =>
      line(kind, '${_ms(s.took).padLeft(msWidth)}  ${'${s.entries}'.padLeft(entriesWidth)} entries  ${s.path}');
  for (final sample in report.slowest) {
    lines.add(sampleLine('slow', sample));
  }
  for (final sample in report.widest) {
    lines.add(sampleLine('wide', sample));
  }
  lines.add(line(
    'done',
    '${_ms(report.elapsed)}  depth ${report.depth <= 0 ? 'unlimited' : report.depth}  ${report.visited} folders  ${report.found} repos  '
        '${report.skipped} skipped',
  ));
  if (report.stopped) {
    lines.add(line('stop', 'at the folder limit; raise it with --limit, or start in a narrower folder'));
  }
  return '${lines.join('\n')}\n';
}

String _ms(Duration d) =>
    d.inMilliseconds < 1000 ? '${d.inMilliseconds} ms' : '${(d.inMilliseconds / 1000).toStringAsFixed(1)} s';
