part of 'changes.dart';

/// Diff cache, prefetch, selection and per-file loads (TASK-264).
mixin _ChangesDiffs on _ChangesFields {
  /// The store changed; while an action is pending the diffs it touches are not known: all go.
  void _onStore() {
    if (store.pending > 0) _cache.clear();
    notifyListeners();
  }

  /// The cache, emptied first when the backend is another one than it was filled from.
  DiffCache get _diffs {
    if (_cacheEpoch != session.epoch) {
      _cacheEpoch = session.epoch;
      _cache
        ..clear()
        ..batches = true;
    }
    return _cache;
  }

  /// A git hint: an edit in the work tree drops those files' diffs; the index or a ref moving, or a
  /// hint that names no files (Neovim's), drops them all.
  void _onHint() {
    final h = session.gitHint;
    final paths = h['paths'];
    final refs = h['refs'];
    final narrow = paths is List && paths.isNotEmpty && h['index'] != true && (refs == null || refs == false);
    narrow ? _cache.drop(paths.map(str)) : _cache.clear();
  }

  /// Whether a step to [path] on the side [staged] would draw at once, from the cache.
  @visibleForTesting
  bool debugCached(String path, {required bool staged}) => _diffs.get(path, staged) != null;

  /// Whether the status calls [path] untracked on the side [staged]; null when it is not listed.
  bool? _untracked(String path, bool staged) {
    if (staged) return false;
    for (final f in unstaged) {
      if (f.path == path) return f.untracked;
    }
    return isConflicted(path) ? false : null;
  }

  bool _filling = false, _fillAgain = false;

  /// Reads each side's batch (one `git diff` for all its tracked files) when the cache has none for
  /// what is on disk now. One at a time; a call while one runs makes it go round once more.
  Future<void> _fill() async {
    if (_filling) {
      _fillAgain = true;
      return;
    }
    _filling = true;
    try {
      do {
        _fillAgain = false;
        for (final side in [false, true]) {
          final b = session.backend, c = _diffs;
          if (b == null || _disposed || !c.batches) return;
          if (c.filled(side)) continue;
          final since = c.gen;
          final tracked = side ? staged.isNotEmpty : unstaged.any((f) => !f.untracked);
          if (!tracked) {
            c.fill(side, const [], since: since);
            continue;
          }
          final files = await UiTiming.instance.time('changes.diffAll', () => b.diffAll(staged: side));
          if (files == null) {
            c.batches = false;
            return;
          }
          c.fill(side, files, since: since, skip: {for (final f in conflicted) f.path});
        }
      } while (_fillAgain && !_disposed);
    } catch (_) {
      // A failed batch only costs speed: the files load one by one.
    } finally {
      _filling = false;
    }
  }

  /// How many files on each side of the cursor are loaded ahead of it.
  static const prefetchReach = 3;

  int _prefetchGen = 0, _lastIndex = -1;

  /// Loads the files around the cursor that the cache lacks, nearest first and the way the cursor
  /// went first, one at a time: what the next steps show is there before them. A step starts
  /// it over from the new place; what was loaded is kept. Tracked files wait for their batch.
  Future<void> _prefetch() async {
    final gen = ++_prefetchGen;
    await Future<void>.delayed(Duration.zero);
    final order = _order, i = order.indexWhere((e) => e.$1 == selected && e.$2 == selectedStaged);
    if (i < 0) return;
    final dir = i < _lastIndex ? -1 : 1;
    _lastIndex = i;
    for (var k = 1; k <= prefetchReach; k++) {
      for (final at in [i + dir * k, i - dir * k]) {
        if (gen != _prefetchGen || _disposed) return;
        if (at < 0 || at >= order.length) continue;
        final (path, staged) = order[at];
        final b = session.backend, c = _diffs, untracked = _untracked(path, staged);
        if (b == null || c.get(path, staged) != null || isConflicted(path)) continue;
        if (untracked != true && c.batches) continue;
        final since = c.gen;
        try {
          c.put(path, staged, await b.diffFile(path, staged: staged, untracked: untracked), since: since);
        } catch (_) {
          return;
        }
      }
    }
  }

  /// A new status arrived: keep the selection when its file still has changes on that side, else
  /// pick another, and load the selected file's diff. An answer for a file or side that is no
  /// longer selected is dropped: a click changes those without bumping [_gen].
  Future<void> _reconcile() async {
    final b = session.backend;
    if (b == null || _disposed) return;
    final gen = ++_gen;
    if (store.error != null) {
      error = store.error;
      notifyListeners();
      return;
    }
    // Set once the request is chosen, so a failure after the await can use the same check.
    String? path;
    var requestedStaged = false;
    try {
      _handOverRoom();
      // Keep the selection if the file still has changes on that side; else pick another.
      final side = selectedStaged ? staged : _unstagedSide;
      if (selected == null || !side.any((f) => f.path == selected)) {
        final other = selectedStaged ? _unstagedSide : staged;
        if (selected != null && other.any((f) => f.path == selected)) {
          selectedStaged = !selectedStaged;
        } else if (unstaged.isNotEmpty) {
          selected = unstaged.first.path;
          selectedStaged = false;
        } else if (staged.isNotEmpty) {
          selected = staged.first.path;
          selectedStaged = true;
        } else if (conflicted.isNotEmpty) {
          selected = conflicted.first.path;
          selectedStaged = false;
        } else {
          selected = null;
        }
      }
      // Captured before the await, not read again as what was requested. select() moves the
      // file and the side without starting a new refresh.
      path = selected;
      requestedStaged = selectedStaged;
      final since = _diffs.gen;
      final fetched = path == null
          ? null
          : await b.diffFile(path, staged: requestedStaged, untracked: _untracked(path, requestedStaged));
      if (path != null) _diffs.put(path, requestedStaged, fetched, since: since);
      if (!_stillSelected(gen, path, requestedStaged)) return;
      _setDiff(fetched, path, requestedStaged);
      error = null;
    } catch (e) {
      if (!_stillSelected(gen, path, requestedStaged)) return;
      error = '$e';
    }
    notifyListeners();
  }

  /// The diff just fetched may be stored. A missing selection is unchanged from before: the
  /// generation counter is the only gate, and the pane is cleared. A requested file is kept only
  /// while that path and side are still the ones on screen.
  bool _stillSelected(int gen, String? path, bool requestedStaged) {
    if (gen != _gen) return false;
    if (path == null) return true;
    return path == selected && requestedStaged == selectedStaged;
  }

  /// Select a file: a diff the cache has shows at once; else the previous one stays, dimmed, until
  /// this one is loaded. A step inside a list notifies [selectedIn] and [preview] only; one that
  /// changes the side, the active pane, a CONFLICTS row or a folded folder notifies the whole state.
  void select(String path, {required bool staged}) {
    final wide = staged != selectedStaged || _pane != _paneShown || isConflicted(path) || isConflicted(selected);
    if (path != selected || staged != selectedStaged) hunk = -1;
    selected = path;
    selectedStaged = staged;
    final unfolded = collapsedDirs[staged ? 0 : 1].remove(dirOf(path));    final resting = !_sinceSelect.isRunning || _sinceSelect.elapsed >= diffDelay;
    _sinceSelect
      ..reset()
      ..start();
    final hit = _diffs.get(path, staged);
    if (hit != null) {
      _diffTimer?.cancel();
      _diffGen++; // a load still running for the file before is not shown
      _setDiff(hit, path, staged);
      if (store.error == null) error = null;
      UiTiming.instance.record('changes.diff.hit', Duration.zero);
    } else {
      _loadDiffSoon(now: resting);
    }
    if (wide || unfolded) {
      notifyListeners();
    } else {
      _publishSelection();
      _preview.notify();
    }
    unawaited(_prefetch());
  }

  /// How long the selection must rest before a diff the cache lacks is fetched: holding an arrow
  /// key walks through many files, and only the one it stops on needs a request. A step after a
  /// rest loads at once.
  static const diffDelay = Duration(milliseconds: 120);

  Timer? _diffTimer;
  int _diffGen = 0;
  final _sinceSelect = Stopwatch();

  void _loadDiffSoon({bool now = false}) {
    _diffTimer?.cancel();
    if (now) {
      unawaited(UiTiming.instance.time('changes.diff', _loadDiff));
    } else {
      _diffTimer = Timer(diffDelay, () => UiTiming.instance.time('changes.diff', _loadDiff));
    }
  }

  /// Fetches the diff of the selected file only (not the status again); a result for a file that is
  /// no longer selected is kept in the cache but not shown.
  Future<void> _loadDiff() async {
    final b = session.backend, path = selected;
    if (b == null || path == null || _disposed) return;
    final staged = selectedStaged, gen = ++_diffGen, since = _diffs.gen;
    try {
      final d = await b.diffFile(path, staged: staged, untracked: _untracked(path, staged));
      _diffs.put(path, staged, d, since: since);
      if (gen != _diffGen || _disposed) return;
      _setDiff(d, path, staged);
      error = null;
    } catch (e) {
      if (gen != _diffGen || _disposed) return;
      error = '$e';
    }
    _preview.notify();
  }
}
