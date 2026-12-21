import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:nvimos_poc/local/paths.dart';

/// Plays an agent at work on a planning folder (TASK-266): at a random interval it ticks or unticks
/// one checkbox (`- [ ]` / `- [x]`) in a random task file (`backlog/tasks/*.md`) or open change
/// (`openspec/changes/*/tasks.md`, `proposal.md`), the way an editor saves: the whole file, in place.
///
/// `make planning-churn dir=<folder>` runs it by hand; `make snappy-app` runs [PlanningChurn] in the
/// app against its unpacked fixture while the Tasks mode is measured.
///
///     dart run tool/planning_churn.dart <folder> [--seed=N] [--min=200] [--max=800]
///         [--seconds=60] [--dry-run] [--force]
///
/// A folder outside the temp folder is refused without `--force`, so the real planning repository
/// is not churned by accident.
Future<void> main(List<String> args) async {
  final opts = {for (final a in args.where((a) => a.startsWith('--'))) a.split('=').first: a.contains('=') ? a.split('=').last : ''};
  final dirs = args.where((a) => !a.startsWith('--')).toList();
  if (dirs.length != 1) {
    stderr.writeln('usage: planning_churn.dart <folder> [--seed=N] [--min=ms] [--max=ms] [--seconds=N] [--dry-run] [--force]');
    exit(2);
  }
  final root = Directory(dirs.single).absolute.path;
  if (!opts.containsKey('--force') && !PlanningChurn.insideTemp(root)) {
    stderr.writeln('refused $root: not under ${Directory.systemTemp.path} (--force to churn it anyway)');
    exit(2);
  }
  final churn = PlanningChurn(
    root,
    seed: int.tryParse(opts['--seed'] ?? ''),
    minMs: int.tryParse(opts['--min'] ?? '') ?? 200,
    maxMs: int.tryParse(opts['--max'] ?? '') ?? 800,
    dryRun: opts.containsKey('--dry-run'),
    onWrite: (path, ticked) => stdout.writeln('${(ticked ? 'ticked' : 'unticked').padLeft(8)} $path'),
  );
  if (churn.files.isEmpty) {
    stderr.writeln('no task or change files with checkboxes under $root');
    exit(1);
  }
  churn.start();
  final seconds = int.tryParse(opts['--seconds'] ?? '');
  final done = Completer<void>();
  final timer = seconds == null ? null : Timer(Duration(seconds: seconds), done.complete);
  final sigint = ProcessSignal.sigint.watch().listen((_) {
    if (!done.isCompleted) done.complete();
  });
  await done.future;
  timer?.cancel();
  await sigint.cancel();
  await churn.stop();
}

/// The churn itself, usable in-process (the snappy-app test) or from [main].
class PlanningChurn {
  PlanningChurn(this.root, {int? seed, this.minMs = 200, this.maxMs = 800, this.dryRun = false, this.onWrite})
    : _rng = Random(seed),
      files = _candidates(root);

  final String root;
  final int minMs, maxMs;
  final bool dryRun;

  /// Called after each write: the path relative to [root], and whether the box is now ticked.
  final void Function(String path, bool ticked)? onWrite;

  /// The files it may touch, relative to [root].
  final List<String> files;

  final Random _rng;
  Timer? _timer;
  Future<void>? _busy;

  /// Boxes toggled so far.
  int writes = 0;

  /// The distinct files written.
  final touched = <String>{};

  static final _box = RegExp(r'^(\s*[-*] )\[( |x|X)\]');

  /// [path] lies under the system temp folder (case-insensitive on Windows).
  static bool insideTemp(String path) {
    String norm(String p) {
      final s = Directory(p).absolute.path.replaceAll('\\', '/');
      final t = s.endsWith('/') ? s : '$s/';
      return Platform.isWindows ? t.toLowerCase() : t;
    }

    final temp = resolvedPathSync(Directory.systemTemp.path);
    return norm(path).startsWith(norm(temp)) || norm(path).startsWith(norm(Directory.systemTemp.path));
  }

  static List<String> _candidates(String root) {
    final out = <String>[];
    void add(Directory d, bool Function(String name) take) {
      if (!d.existsSync()) return;
      for (final e in d.listSync(recursive: true)) {
        if (e is! File) continue;
        final rel = e.path.substring(root.length + 1).replaceAll('\\', '/');
        if (take(rel) && e.readAsStringSync().split('\n').any(_box.hasMatch)) out.add(rel);
      }
    }

    add(Directory('$root/backlog/tasks'), (p) => p.endsWith('.md'));
    add(
      Directory('$root/openspec/changes'),
      (p) => !p.contains('/archive/') && (p.endsWith('/tasks.md') || p.endsWith('/proposal.md')),
    );
    return out..sort();
  }

  /// Toggles at random intervals until [stop].
  void start() {
    if (files.isEmpty || _timer != null) return;
    _schedule();
  }

  void _schedule() {
    _timer = Timer(Duration(milliseconds: minMs + _rng.nextInt(max(1, maxMs - minMs + 1))), () {
      // A file the app holds open just now (Windows) is skipped; the next tick picks again.
      _busy = step().catchError((Object _) {}).whenComplete(() {
        if (_timer != null) _schedule();
      });
    });
  }

  /// One toggle: a random box in a random file.
  Future<void> step() async {
    final rel = files[_rng.nextInt(files.length)];
    final f = File('$root/$rel');
    final text = await f.readAsString();
    final lines = text.split('\n');
    final boxes = [for (var i = 0; i < lines.length; i++) if (_box.hasMatch(lines[i])) i];
    if (boxes.isEmpty) return;
    final i = boxes[_rng.nextInt(boxes.length)];
    final m = _box.firstMatch(lines[i])!;
    final ticked = m.group(2) == ' ';
    lines[i] = '${m.group(1)}[${ticked ? 'x' : ' '}]${lines[i].substring(m.end)}';
    if (!dryRun) await f.writeAsString(lines.join('\n'), flush: true);
    writes++;
    touched.add(rel);
    onWrite?.call(rel, ticked);
  }

  /// Stops and waits for a write in flight.
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    await _busy;
  }
}
