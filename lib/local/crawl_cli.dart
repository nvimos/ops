import 'dart:io';

import 'browser.dart';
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
  --depth   levels below it, ${RepoBrowser.depthMin}-${RepoBrowser.depthMax} (default ${RepoBrowser.depthDefault})
  --limit   folders to open before stopping, ${RepoBrowser.folderLimitMin}-${RepoBrowser.folderLimitMax} (default ${RepoBrowser.folderLimitDefault})
  --skips   list every skipped folder with its reason, not only the counts''';

/// The crawl command in [args], or null when [args] is not one (the app starts as usual).
/// Throws [FormatException] with the problem for a bad flag or number.
CrawlArgs? parseCrawlArgs(List<String> args) {
  if (!args.contains('--crawl')) return null;
  String? folder;
  int? depth;
  int? limit;
  var listSkips = false;
  var help = false;

  int number(String flag, int index, int min, int max) {
    final value = index < args.length ? int.tryParse(args[index]) : null;
    if (value == null || value < min || value > max) {
      throw FormatException('$flag needs a number from $min to $max');
    }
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
        depth = number(arg, ++i, RepoBrowser.depthMin, RepoBrowser.depthMax);
      case '--limit':
        limit = number(arg, ++i, RepoBrowser.folderLimitMin, RepoBrowser.folderLimitMax);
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

/// Walk, print the report to [out], and return the exit code: 0 done, 1 the folder is not readable.
/// [lister] and [env] replace the file system (tests).
Future<int> runCrawl(
  CrawlArgs args,
  StringSink out,
  StringSink err, {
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
    maxDepth: args.depth ?? RepoBrowser.depthDefault,
    maxFolders: args.limit ?? RepoBrowser.folderLimitDefault,
    lister: lister,
    env: env,
    onReport: (r) => report = r,
  )..collectSkips = args.listSkips;
  try {
    await browser.scan();
    out.write(formatCrawl(report!, browser.repos, listSkips: args.listSkips));
  } finally {
    browser.dispose();
  }
  return 0;
}

/// The report: one line per item, the kind first and right-aligned.
///
/// ```
/// match C:/Users/me/ws/app
///  skip     12 packages
///  drop packages  C:/Users/me/node_modules   (only with --skips)
///  slow   20 ms  162 entries  C:/Users/me/Pictures
///  wide   884 entries  10 ms  C:/Users/me/Documents/Saves
///  done 1.8 s  depth 7  2356 folders  48 repos  61 skipped
/// ```
String formatCrawl(ScanReport report, List<String> repos, {bool listSkips = false}) {
  final lines = <String>[];
  String line(String kind, String text) => '${kind.padLeft(5)} $text';
  for (final repo in repos) {
    lines.add(line('match', repo));
  }
  final reasons = report.skipReasons.entries.toList()
    ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
  for (final reason in reasons) {
    lines.add(line('skip', '${reason.value.toString().padLeft(6)} ${reason.key}'));
  }
  if (listSkips) {
    final width = report.skipReasons.keys.fold<int>(0, (n, r) => r.length > n ? r.length : n);
    for (final (path, reason) in report.skips) {
      lines.add(line('drop', '${reason.padRight(width)}  $path'));
    }
  }
  for (final sample in report.slowest) {
    lines.add(line('slow', '${_ms(sample.took).padLeft(7)}  ${sample.entries} entries  ${sample.path}'));
  }
  for (final sample in report.widest) {
    lines.add(line('wide', '${sample.entries.toString().padLeft(5)} entries  ${_ms(sample.took)}  ${sample.path}'));
  }
  lines.add(line(
    'done',
    '${_ms(report.elapsed)}  depth ${report.depth}  ${report.visited} folders  ${report.found} repos  '
        '${report.skipped} skipped',
  ));
  if (report.stopped) {
    lines.add(line('stop', 'at the folder limit; raise it with --limit, or start in a narrower folder'));
  }
  return '${lines.join('\n')}\n';
}

String _ms(Duration d) =>
    d.inMilliseconds < 1000 ? '${d.inMilliseconds} ms' : '${(d.inMilliseconds / 1000).toStringAsFixed(1)} s';
