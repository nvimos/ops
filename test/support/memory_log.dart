import 'dart:convert';
import 'dart:io';

/// The memory log of the snappy runs, apart from their timings: pure Dart (no Flutter), so the
/// `make snappy-app` driver on the host writes it too. A report is the map
/// `MemorySampler.report` builds (`test/support/memory_sampler.dart`), sizes in MB.
///
/// Writes, in [dir]:
/// - `<stamp>-<run>.memory.json`: the whole report, with the per-phase breakdown
/// - `memory.tsv`: one line per run (date, commit, run, process, peak, avg, max RSS, Dart heap
///   peak, external peak, image cache peak, samples), the trend over runs
void writeMemoryLog(Directory dir, {required String run, required Map<String, Object?> report, String? commit}) {
  dir.createSync(recursive: true);
  final now = DateTime.now();
  final stamp = '${now.year}-${_two(now.month)}-${_two(now.day)}-${_two(now.hour)}${_two(now.minute)}';
  final rev = commit ?? gitCommit();
  File('${dir.path}/$stamp-$run.memory.json').writeAsStringSync(
    const JsonEncoder.withIndent(' ').convert({'date': now.toIso8601String(), 'commit': rev, 'run': run, ...report}),
  );
  final tsv = File('${dir.path}/memory.tsv');
  if (!tsv.existsSync()) {
    tsv.writeAsStringSync('date\tcommit\trun\tprocess\tpeak_mb\tavg_mb\tmax_rss_mb\theap_peak_mb\texternal_peak_mb\t'
        'image_cache_peak_mb\tsamples\n');
  }
  final rss = report['rss'] as Map? ?? const {};
  tsv.writeAsStringSync(
    '$stamp\t$rev\t$run\t${report['process']}\t${rss['peak']}\t${rss['avg']}\t${report['max_rss']}\t'
    '${report['heap_used_peak'] ?? ''}\t${report['external_peak'] ?? ''}\t${report['image_cache_peak']}\t'
    '${report['samples']}\n',
    mode: FileMode.append,
  );
}

/// The report as a few printable lines: the main numbers first, then each phase.
String memoryTable(Map<String, Object?> report) {
  String mb(Object? v) => v == null ? '    -' : (v as num).toStringAsFixed(0).padLeft(5);
  final rss = report['rss'] as Map? ?? const {};
  final at = report['at_peak'] as Map? ?? const {};
  final phases = (report['phases'] as Map? ?? const {}).cast<String, Map>();
  final width = phases.keys.fold(5, (w, k) => k.length > w ? k.length : w);
  return [
    'memory, ${report['process']} process, MB (${report['samples']} samples over ${report['seconds']} s)',
    '${'total'.padRight(width)}  peak ${mb(rss['peak'])}  avg ${mb(rss['avg'])}  max RSS ${mb(report['max_rss'])}'
        '  start ${mb(rss['start'])}  end ${mb(rss['end'])}',
    for (final MapEntry(:key, :value) in phases.entries)
      '${key.padRight(width)}  peak ${mb(value['rss_peak'])}  avg ${mb(value['rss_avg'])}  heap ${mb(value['heap_used_peak'])}',
    'at ${mb(at['rss']).trim()}: Dart heap ${mb(at['heap_used'])} used of ${mb(at['heap_capacity'])}, external ${mb(at['external'])}, '
        'image cache ${mb(at['image_cache'])}, the rest (engine, GPU, code) ${mb(at['other'])}',
  ].join('\n');
}

/// `abc1234`, `+` when tracked files are changed; empty outside a git checkout.
String gitCommit() {
  try {
    final r = Process.runSync('git', ['rev-parse', '--short', 'HEAD']);
    final dirty = Process.runSync('git', ['status', '--porcelain', '--untracked-files=no']).stdout.toString().trim();
    return '${r.stdout.toString().trim()}${dirty.isEmpty ? '' : '+'}';
  } on ProcessException {
    return '';
  }
}

String _two(int n) => '$n'.padLeft(2, '0');
