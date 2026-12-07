import 'dart:async';

import '../backend/models.dart';
import '../backend/repo_backend.dart';
import 'planning_watcher.dart';

/// Planning-folder watcher wiring for [LocalBackend]: outside the repo a [PlanningWatcher],
/// inside it the repo watcher's paths.
class LocalPlanning {
  LocalPlanning._(this.rootOf, this.tracking, this.isClosed, this._changes);

  factory LocalPlanning({
    required String Function() rootOf,
    required Future<Tracking> Function() tracking,
    required bool Function() isClosed,
  }) {
    late final LocalPlanning planning;
    planning = LocalPlanning._(
      rootOf,
      tracking,
      isClosed,
      StreamController<PlanningChange>.broadcast(onListen: () => unawaited(planning.watch())),
    );
    return planning;
  }

  /// Current repository root (forward slashes); read on each watch start / cd.
  final String Function() rootOf;

  /// Planning folder for this repo (`.nvimos` / repo root).
  final Future<Tracking> Function() tracking;

  final bool Function() isClosed;

  final StreamController<PlanningChange> _changes;

  /// Makes the planning watcher; tests replace it.
  PlanningWatcher Function(String root) makeWatcher = PlanningWatcher.new;

  PlanningWatcher? _watcher;
  StreamSubscription<PlanningChange>? _sub;

  /// The planning folder being watched; null while it is the repo itself (the repo watcher's paths
  /// serve) or before the first listener.
  String? _planningRoot;
  bool _inRepo = false;

  Stream<PlanningChange> get changes => _changes.stream;

  bool get hasListener => _changes.hasListener;

  /// The planning folder the watcher is on (null: none, or the repo itself). For tests.
  String? get planningRoot => _planningRoot;

  void add(PlanningChange change) {
    if (!isClosed()) _changes.add(change);
  }

  Future<void> watch() async {
    final t = await tracking();
    if (isClosed()) return;
    await stop();
    final root = rootOf();
    _inRepo = t.root.toLowerCase() == root.toLowerCase();
    if (_inRepo) return;
    _planningRoot = t.root;
    final w = _watcher = makeWatcher(t.root);
    _sub = w.changes.listen((c) {
      if (!isClosed()) _changes.add(c);
    });
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    await _watcher?.close();
    _watcher = null;
    _planningRoot = null;
  }

  /// Repo watcher paths: planning paths when the planning is in the repo; `.nvimos` edited moves
  /// the planning folder, so the watch starts again and everything is read again.
  void fromRepo(Set<String> paths) {
    if (!_changes.hasListener) return;
    if (paths.contains('.nvimos')) {
      unawaited(watch().then((_) {
        if (!isClosed()) _changes.add(const PlanningChange.all());
      }));
      return;
    }
    if (!_inRepo) return;
    final mine = paths.where(PlanningWatcher.isPlanning).toSet();
    if (mine.isNotEmpty) _changes.add(PlanningChange(mine));
  }

  Future<void> close() async {
    await stop();
    await _changes.close();
  }
}
