import 'dart:async';
import 'dart:developer';
import 'dart:io';
import 'dart:isolate' as iso;

import 'package:flutter/painting.dart';
import 'package:vm_service/vm_service.dart' as vm;
import 'package:vm_service/vm_service_io.dart';

import 'memory_log.dart';

/// How much memory a snappy run takes: the process's resident set (RSS, the main number) every
/// [every], with what is cheap to break it down by: the Dart heap and its external memory (over the
/// VM service, when the run has one: the profile app always, `flutter test` with
/// `--enable-vmservice`) and the image cache. [mark] names the phase the samples after it belong to
/// (a mode, a view), so the report says which part of the run grew.
///
/// The timer and the VM service calls run in the root zone, so a widget test's fake clock does not
/// hold them; there the samples come while the test waits in real time (`runAsync`), and on each
/// [mark]. Call [stop] from real time too (`t.runAsync`).
class MemorySampler {
  MemorySampler({required this.process, this.every = const Duration(milliseconds: 250)});

  /// What is measured, for the log: `flutter_tester` in a widget test, `ops (profile)` in the app.
  final String process;
  final Duration every;

  final _samples = <_Sample>[];
  final _clock = Stopwatch();
  Timer? _timer;
  var _phase = 'start';
  Future<void>? _sampling, _connecting;
  vm.VmService? _service;
  String? _isolate;

  void start() => Zone.root.run(() {
    _clock.start();
    _connecting = _connect();
    _timer = Timer.periodic(every, (_) => sample());
    sample();
  });

  /// The samples from here on belong to [phase].
  void mark(String phase) {
    _phase = phase;
    Zone.root.run(sample);
  }

  /// One sample now. The RSS and the image cache are read at once; the heap comes over the VM
  /// service, which answers only while the event loop runs in real time. While one heap read is out
  /// (a widget test on its fake clock), a sample has no heap but still its RSS.
  Future<void> sample() {
    final s = _Sample(_phase, _clock.elapsedMilliseconds, ProcessInfo.currentRss,
        PaintingBinding.instance.imageCache.currentSizeBytes);
    _samples.add(s);
    if (_sampling case final busy?) return busy;
    final next = Zone.root.run(() => _heap(s).whenComplete(() => _sampling = null));
    return _sampling = next;
  }

  /// The last sample, then the report (sizes in MB).
  Future<Map<String, Object?>> stop() => Zone.root.run(() async {
    _timer?.cancel();
    await _connecting;
    await _sampling;
    await sample();
    await _service?.dispose();
    _service = null;
    return report;
  });

  /// [stop], print the table, and log the run as [run] when `SNAPPY_MEMORY_LOG` names a folder:
  /// `make snappy` sets it, `make test` does not, so a plain test run writes no file.
  Future<Map<String, Object?>> finish(String run) async {
    final r = await stop();
    // ignore: avoid_print
    print(memoryTable(r));
    final dir = Platform.environment['SNAPPY_MEMORY_LOG'];
    if (dir != null && dir.isNotEmpty) writeMemoryLog(Directory(dir), run: run, report: r);
    return r;
  }

  Future<void> _connect() async {
    try {
      final uri = (await Service.getInfo()).serverWebSocketUri;
      if (uri == null) return;
      _isolate = Service.getIsolateId(iso.Isolate.current);
      _service = await vmServiceConnectUri(uri.toString()).timeout(const Duration(seconds: 5));
    } on Object {
      _service = null; // no breakdown of the heap; the RSS is still measured
    }
  }

  Future<void> _heap(_Sample s) async {
    if ((_service, _isolate) case (final service?, final id?)) {
      try {
        final heap = await service.getMemoryUsage(id).timeout(const Duration(seconds: 2));
        s
          ..heapUsed = heap.heapUsage
          ..heapCapacity = heap.heapCapacity
          ..external = heap.externalUsage;
      } on Object {
        // no heap for this sample
      }
    }
  }

  Map<String, Object?> get report {
    if (_samples.isEmpty) return {'process': process, 'samples': 0};
    _Sample highest(Iterable<_Sample> s) => s.reduce((a, b) => b.rss > a.rss ? b : a);
    final peak = highest(_samples);
    final read = _samples.where((s) => s.heapCapacity != null);
    final split = read.isEmpty ? peak : highest(read);
    final phases = <String, List<_Sample>>{};
    for (final s in _samples) {
      (phases[s.phase] ??= []).add(s);
    }
    return {
      'process': process,
      'interval_ms': every.inMilliseconds,
      'seconds': (_clock.elapsedMilliseconds / 1000).round(),
      'samples': _samples.length,
      'rss': {
        'peak': _mb(peak.rss),
        'avg': _mb(_avg(_samples.map((s) => s.rss))),
        'start': _mb(_samples.first.rss),
        'end': _mb(_samples.last.rss),
      },
      // The OS's peak over the whole process, between two samples too, and before the run began.
      'max_rss': _mb(ProcessInfo.maxRss),
      'heap_used_peak': _mbMax(_samples.map((s) => s.heapUsed)),
      'external_peak': _mbMax(_samples.map((s) => s.external)),
      'image_cache_peak': _mbMax(_samples.map((s) => s.image)),
      // The breakdown of the highest sample that has its heap read (in a widget test the peak
      // itself may have none): its RSS says how near the peak it is.
      'at_peak': {
        'rss': _mb(split.rss),
        'heap_used': _mbOr(split.heapUsed),
        'heap_capacity': _mbOr(split.heapCapacity),
        'external': _mbOr(split.external),
        'image_cache': _mb(split.image),
        'other': split.heapCapacity == null ? null : _mb(split.rss - split.heapCapacity! - split.external!),
      },
      'phases': {
        for (final MapEntry(:key, :value) in phases.entries)
          key: {
            'samples': value.length,
            'rss_peak': _mb(value.map((s) => s.rss).reduce((a, b) => a > b ? a : b)),
            'rss_avg': _mb(_avg(value.map((s) => s.rss))),
            'heap_used_peak': _mbMax(value.map((s) => s.heapUsed)),
          },
      },
    };
  }

  /// [report] as printable lines.
  String get table => memoryTable(report);
}

class _Sample {
  _Sample(this.phase, this.ms, this.rss, this.image);
  final String phase;
  final int ms, rss, image;
  int? heapUsed, heapCapacity, external;
}

double _avg(Iterable<int> v) => v.fold(0, (a, b) => a + b) / v.length;
double _mb(num bytes) => (bytes / (1024 * 1024) * 10).round() / 10;
double? _mbOr(int? bytes) => bytes == null ? null : _mb(bytes);
double? _mbMax(Iterable<int?> v) {
  final known = v.whereType<int>();
  return known.isEmpty ? null : _mb(known.reduce((a, b) => a > b ? a : b));
}
