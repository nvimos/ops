import 'package:nvimos_poc/backend/models.dart';

/// The diffs of the Changes files, by path and side, so a cursor step shows a diff it already has
/// at once (TASK-264).
///
/// Two kinds of entries:
/// - a side's batch: one `git diff` (or `git diff --cached`) for every changed tracked file of
///   that side ([fill]); kept whole, unless it is bigger than [batchLines]
/// - single files: what was loaded for the selection or ahead of it (untracked files are never in
///   a batch); the oldest go past [singles]
///
/// Every drop bumps [gen]. Work started before a drop is stale: [put] and [fill] take the [gen]
/// they started at and store nothing when it moved since.
class DiffCache {
  /// The most single-file entries kept.
  static const singles = 400;

  /// The most diff lines a batch may hold; a bigger one is not kept (the files then load one by one).
  static const batchLines = 200000;

  final _batch = [<String, DiffFile>{}, <String, DiffFile>{}];
  final _single = <(String, bool), DiffFile>{}; // in insertion order: the oldest go first
  final _filledAt = [-1, -1];

  /// Bumped on every drop.
  int get gen => _gen;
  int _gen = 0;

  /// False once the backend said it cannot batch (an older relay): files then load one by one.
  bool batches = true;

  /// The diff of [path] on the side [staged], or null when there is none in store.
  DiffFile? get(String path, bool staged) => _single[(path, staged)] ?? _batch[_side(staged)][path];

  /// Keep the diff of one file, loaded when the cache was at [since].
  void put(String path, bool staged, DiffFile? diff, {required int since}) {
    if (since != _gen || diff == null) return;
    final key = (path, staged);
    _single.remove(key);
    _single[key] = diff;
    while (_single.length > singles) {
      _single.remove(_single.keys.first);
    }
  }

  /// Whether the side [staged] has a batch for the current [gen].
  bool filled(bool staged) => _filledAt[_side(staged)] == _gen;

  /// A batch for the side [staged], read when the cache was at [since]; [skip] (unmerged files)
  /// stays out. One over [batchLines] is left out, but the side counts as filled.
  ///
  /// A rename stays out too: the whole-tree diff pairs the old and the new path, where the one-file
  /// diff (a path limit) sees an added file, and the hunk actions work on the one-file form.
  void fill(bool staged, List<DiffFile> files, {required int since, Set<String> skip = const {}}) {
    if (since != _gen) return;
    final side = _side(staged);
    _filledAt[side] = _gen;
    var lines = 0;
    for (final f in files) {
      for (final h in f.hunks) {
        lines += h.lines.length;
      }
    }
    final batch = _batch[side]..clear();
    if (lines > batchLines) return;
    for (final f in files) {
      if (!skip.contains(f.path) && f.status != 'renamed') batch[f.path] = f;
    }
  }

  /// Drop what [paths] had, on both sides (an edit in the work tree).
  void drop(Iterable<String> paths) {
    _gen++;
    for (final p in paths) {
      _single.remove((p, false));
      _single.remove((p, true));
      _batch[0].remove(p);
      _batch[1].remove(p);
    }
  }

  /// Drop everything (the index or a ref moved, an action ran, another repository).
  void clear() {
    _gen++;
    _single.clear();
    _batch[0].clear();
    _batch[1].clear();
  }

  static int _side(bool staged) => staged ? 0 : 1;
}
