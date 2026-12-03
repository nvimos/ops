// Unpack test/fixtures/files_snappy.json into a real git repo and optionally open Ops on it.
//
//   dart run tool/show_files_fixture.dart [--out <dir>] [--unpack-only]
//   make show-files
//
// Same materialization as the snappy file-mode checks: tracked on main, feature branch commits,
// working tree matching the fixture rows. Paths without stored text get filler lines
// (`line N of <path>`). The app is the normal debug build; pass the repo as the first argument
// so local mode opens it (see lib/main.dart launchTarget).
import 'dart:io';

import 'files_snappy_fixture.dart';

Future<void> main(List<String> argv) async {
  var out = 'out/files-snappy-repo';
  var fixturePath = FilesSnappyFixture.defaultPath;
  var unpackOnly = false;
  for (var i = 0; i < argv.length; i++) {
    final a = argv[i];
    if (a == '--out' && i + 1 < argv.length) {
      out = argv[++i];
    } else if (a == '--fixture' && i + 1 < argv.length) {
      fixturePath = argv[++i];
    } else if (a == '--unpack-only') {
      unpackOnly = true;
    } else if (a == '-h' || a == '--help') {
      stdout.writeln(
        'usage: dart run tool/show_files_fixture.dart [--out dir] [--fixture json] [--unpack-only]',
      );
      exit(0);
    } else {
      stderr.writeln('unknown arg: $a');
      exit(2);
    }
  }

  final fixture = FilesSnappyFixture.load(fixturePath);
  stdout.writeln('fixture $fixturePath');
  if (fixture.captured != null) stdout.writeln('captured ${fixture.captured}');
  stdout.writeln('tracked ${fixture.tracked.length}');
  stdout.writeln('   rows ${fixture.rows.length}');
  stdout.writeln('   text ${fixture.contents.length} paths with real bodies (rest: filler on unpack)');
  stdout.writeln('unpack → $out');

  final sw = Stopwatch()..start();
  final dir = await fixture.unpackTo(out);
  stdout.writeln('unpacked in ${sw.elapsedMilliseconds} ms → ${dir.absolute.path}');

  // Point at a couple of real-text files so you know what to open in the preview.
  final samples = fixture.contents.keys.take(5).toList();
  if (samples.isNotEmpty) {
    stdout.writeln('sample paths with real text (open in Add and Ignore / Changes preview):');
    for (final p in samples) {
      final vers = fixture.contents[p]!.keys.join(',');
      stdout.writeln('  $p ($vers)');
    }
  }
  stdout.writeln(
    'Most untracked rows are names-only or filler: look for the samples above to see real content.',
  );

  // Flutter treats a bare path as -t (main library). Desktop app args need -a.
  final repo = dir.absolute.path;
  final openHint = 'flutter run -d windows -a "$repo"';
  if (unpackOnly) {
    stdout.writeln('unpack-only: open with:  $openHint');
    return;
  }

  stdout.writeln('starting app on $repo …');
  exit(await _launchApp(repo));
}

/// PUB_CACHE on this machine sometimes still points at a missing H: drive; make uses
/// C:/tmp/flutter-pub-cache (mk/local.mk). Prefer a cache that exists.
Map<String, String> _flutterEnv() {
  final env = Map<String, String>.from(Platform.environment);
  final cache = env['PUB_CACHE'];
  final ok = cache != null && cache.isNotEmpty && Directory(cache).existsSync();
  if (!ok) {
    for (final c in ['C:/tmp/flutter-pub-cache', 'C:/tools/pub-cache']) {
      if (Directory(c).existsSync()) {
        env['PUB_CACHE'] = c;
        stderr.writeln('PUB_CACHE → $c (was ${cache ?? "(unset)"})');
        break;
      }
    }
  }
  return env;
}

/// Prefer an already-built debug exe (no pub get); else flutter run with -a.
Future<int> _launchApp(String repo) async {
  final env = _flutterEnv();
  for (final rel in [
    'build/windows/x64/runner/Debug/ops.exe',
    'build/windows/x64/runner/Debug/nvimos_poc.exe',
  ]) {
    final exe = File(rel);
    if (!exe.existsSync()) continue;
    stdout.writeln('using ${exe.path}');
    // Detached: a make/agent parent exiting must not take the window with it.
    final run = await Process.start(
      exe.absolute.path,
      [repo],
      mode: ProcessStartMode.detached,
      workingDirectory: Directory.current.path,
      environment: env,
    );
    stdout.writeln('started pid ${run.pid} (detached); close the Ops window when done');
    return 0;
  }

  final flutter = env['FLUTTER'] ??
      (File('C:/tools/flutter/bin/flutter.bat').existsSync()
          ? 'C:/tools/flutter/bin/flutter.bat'
          : 'flutter');
  final run = await Process.start(
    flutter,
    ['run', '-d', 'windows', '-a', repo],
    mode: ProcessStartMode.inheritStdio,
    workingDirectory: Directory.current.path,
    environment: env,
  );
  return run.exitCode;
}
