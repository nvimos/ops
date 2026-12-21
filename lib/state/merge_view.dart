import 'dart:async';

import 'package:flutter/foundation.dart';

import '../backend/models.dart';
import 'merge_chunks.dart';
import 'merge_conflict.dart';

/// How a chunk's result came to be.
enum Resolved {
  /// A conflict nobody resolved: the result holds git's markers.
  open,

  /// Tier 1 took it (only one side changed, or both the same); undo puts the conflict markers back.
  safe,

  /// A pick: ours, theirs, both in one order, or a suggestion.
  picked,

  /// Typed in the result pane.
  edited,
}

/// One chunk and what the result holds for it.
class ChunkResult {
  ChunkResult(this.chunk, this.lines, this.how);

  final MergeChunk chunk;
  List<String> lines;
  Resolved how;

  /// What a pick says it took ("ours", "theirs", "both", the suggestion's source), for the band.
  String took = '';

  bool get isConflict => chunk.kind == ChunkKind.conflict;
  bool get open => how == Resolved.open;
}

/// The merge view of one conflicted file (OpenSpec change `ops-merge-view`): the three-way
/// comparison of base, ours and theirs in chunks, and the result made of one piece per chunk. Tier
/// 1 resolves what needs no judgment on open; conflicts stay open until picked or edited. The
/// result is written to the file in the merge worktree a moment after each change.
class MergeViewState extends ChangeNotifier {
  MergeViewState(
    this._run, {
    required this.path,
    required this.file,
    this.saveDelay = const Duration(milliseconds: 400),
    this.structural,
    this.onWrite,
  });

  final RunAction _run;

  /// Tier 2: a structural merge of the whole file (Mergiraf), or null when there is none; run in
  /// the background after the load, its parts become the conflicts' suggestions.
  final Future<String?> Function(MergeSides sides)? structural;

  /// Called after this view writes [file], so its text is not taken for an outside change.
  final void Function(String text)? onWrite;

  /// The merge worktree and the file in it.
  final String path, file;
  final Duration saveDelay;

  /// Commit the merge on `merge/<head>` once every conflict of every file is resolved. Held in
  /// memory only: off at every start of Ops (the user, 2026-12-10).
  static final autoCommit = ValueNotifier<bool>(false);

  List<ChunkResult> results = const [];

  /// The file had no conflict markers when it was read: resolved outside this view (nvim). The
  /// result is then shown whole, [outside], not per chunk.
  bool resolvedOutside = false;
  String outside = '';

  String? error;
  bool loaded = false;

  /// Show the base column.
  bool showBase = false;

  /// The conflict the keys act on (an index into [results]), or null.
  int? cursor;

  /// Undo steps: the chunk index and what it held before.
  final _undo = <(int, List<String>, Resolved, String)>[];

  Timer? _save;
  bool _disposed = false;

  /// The file's text as last read or written here.
  String? _diskText;

  Future<void> load() async {
    MergeSides? sides;
    error = await _run((x) async => sides = await x.mergeSides(path, file));
    final s = sides;
    if (s != null) _build(s);
    loaded = true;
    _notify();
    if (s != null && structural != null && openCount > 0) unawaited(_suggest(s));
  }

  // Tier 2 in the background; a state thrown away meanwhile (another file) ignores the answer.
  Future<void> _suggest(MergeSides s) async {
    String? whole;
    try {
      whole = await structural!(s);
    } on Object catch (e) {
      debugPrint('structural merge of $file: $e');
    }
    if (whole == null || _disposed) return;
    suggestFromWhole([for (final r in results) r.chunk], splitLines(whole),
        source: 'mergiraf', reason: 'Mergiraf merged both sides by syntax');
    _notify();
  }

  void _build(MergeSides s) {
    final result = splitLines(s.result);
    resolvedOutside = !hasMarkers(result);
    if (resolvedOutside) outside = s.result;
    _diskText = s.result;
    results = [
      for (final c in diff3(splitLines(s.base), splitLines(s.ours), splitLines(s.theirs)))
        c.kind == ChunkKind.conflict
            ? ChunkResult(c, conflictMarkers(c), Resolved.open)
            : ChunkResult(c, List.of(c.safe!), c.kind == ChunkKind.stable ? Resolved.picked : Resolved.safe),
    ];
    finalNewline = endsWithNewline(s.base, s.ours, s.theirs);
    eol = lineEnding(s.base, s.ours, s.theirs);
    cursor = _next(-1);
    _undo.clear();
  }

  /// Read the file again after it changed outside Ops; a pending save is dropped.
  Future<void> reloadFromDisk() async {
    _save?.cancel();
    _save = null;
    MergeSides? sides;
    final err = await _run((x) async => sides = await x.mergeSides(path, file));
    final s = sides;
    if (s != null) {
      _build(s);
      error = null;
    } else if (err != null) {
      error = err;
    }
    loaded = true;
    _notify();
    if (s != null && structural != null && openCount > 0) unawaited(_suggest(s));
  }

  /// The merged file ends with a newline ([endsWithNewline]).
  bool finalNewline = true;

  /// The merged file's line ending ([lineEnding]).
  String eol = '\n';

  /// The result file as the chunks make it.
  String get text {
    final lines = [for (final r in results) ...r.lines];
    if (lines.isEmpty) return '';
    return '${lines.join(eol)}${finalNewline ? eol : ''}';
  }

  /// Conflicts still open in this file.
  int get openCount => resolvedOutside ? 0 : results.where((r) => r.open).length;

  /// What the result column shows for chunk [i]: its lines, except an open conflict, which shows the
  /// base's lines (in the conflict colour, with the pick buttons), as Meld's middle pane does. The
  /// file still gets git's markers for it ([text]); on screen they only repeated the ours and
  /// theirs columns (the user, 2026-12-10, `ops-merge-view-trials` task 2.1).
  List<String> shownLines(int i) => shownOf(results[i]);

  static List<String> shownOf(ChunkResult r) => r.open ? r.chunk.base : r.lines;

  /// Lines one row of [r] takes: the longest of the columns shown.
  int rowLines(ChunkResult r) {
    var n = shownOf(r).length;
    if (r.chunk.ours.length > n) n = r.chunk.ours.length;
    if (r.chunk.theirs.length > n) n = r.chunk.theirs.length;
    if (showBase && r.chunk.base.length > n) n = r.chunk.base.length;
    return n == 0 ? 1 : n;
  }

  void toggleBase() {
    showBase = !showBase;
    _notify();
  }

  // Picks ----------------------------------------------------------------------------------------

  void takeOurs(int i) => _set(i, results[i].chunk.ours, Resolved.picked, 'ours');
  void takeTheirs(int i) => _set(i, results[i].chunk.theirs, Resolved.picked, 'theirs');

  /// Both sides combined line by line ([combineLines]): each side's change, not its old copy of the
  /// other side's lines.
  void takeCombined(int i) => _set(i, combineLines(results[i].chunk), Resolved.picked, 'combined');

  /// Both sides, ours first unless [theirsFirst].
  void takeBoth(int i, {bool theirsFirst = false}) {
    final c = results[i].chunk;
    _set(i, theirsFirst ? [...c.theirs, ...c.ours] : [...c.ours, ...c.theirs], Resolved.picked,
        theirsFirst ? 'both, theirs first' : 'both, ours first');
  }

  void takeSuggestion(int i) {
    final s = results[i].chunk.suggestion;
    if (s != null) _set(i, s.lines, Resolved.picked, s.source);
  }

  /// Typed text for chunk [i]: resolved unless it still has conflict markers.
  void edit(int i, String value) {
    final lines = value.isEmpty ? <String>[] : value.split('\n');
    _set(i, lines, hasMarkers(lines) ? Resolved.open : Resolved.edited, 'edited', record: results[i].how != Resolved.edited);
  }

  /// Put chunk [i] back to an open conflict (undoes tier 1 and any pick).
  void reopen(int i) {
    final c = results[i].chunk;
    _set(i, conflictMarkers(c), Resolved.open, '');
  }

  bool get canUndo => _undo.isNotEmpty;

  void undo() {
    if (_undo.isEmpty) return;
    final (i, lines, how, took) = _undo.removeLast();
    results[i]
      ..lines = lines
      ..how = how
      ..took = took;
    _changed();
  }

  void _set(int i, List<String> lines, Resolved how, String took, {bool record = true}) {
    final r = results[i];
    if (record) _undo.add((i, r.lines, r.how, r.took));
    r
      ..lines = List.of(lines)
      ..how = how
      ..took = took;
    _changed();
  }

  void _changed() {
    _save?.cancel();
    _save = Timer(saveDelay, save);
    _notify();
  }

  /// Write the result to the file in the merge worktree now.
  Future<String?> save() async {
    _save?.cancel();
    _save = null;
    if (resolvedOutside) return null;
    final value = text;
    if (_diskText != null) {
      MergeSides? now;
      final readErr = await _run((x) async => now = await x.mergeSides(path, file));
      if (readErr != null) {
        error = readErr;
        _notify();
        return readErr;
      }
      if (now != null && now!.result != _diskText) {
        final msg = 'nvimos: $file changed in the merge folder outside Ops; the stale view was not saved';
        _build(now!);
        error = msg;
        _notify();
        return msg;
      }
    }
    final err = await _run((x) => x.mergeWrite(path, file, value));
    if (err != null) {
      error = err;
      _notify();
    } else {
      _diskText = value;
      if (error != null) {
        error = null;
        _notify();
      }
      onWrite?.call(value);
    }
    return err;
  }

  /// The whole result typed when it was resolved outside this view.
  void editOutside(String value) {
    outside = value;
    _save?.cancel();
    _save = Timer(saveDelay, _saveOutside);
  }

  Future<void> _saveOutside() async {
    final value = outside;
    final err = await _run((x) => x.mergeWrite(path, file, value));
    if (err != null) {
      error = err;
      _notify();
    } else {
      _diskText = value;
      if (error != null) {
        error = null;
        _notify();
      }
      onWrite?.call(value);
    }
  }

  // Moves ----------------------------------------------------------------------------------------

  int? _next(int from) {
    for (var i = from + 1; i < results.length; i++) {
      if (results[i].isConflict) return i;
    }
    return null;
  }

  int? _previous(int from) {
    for (var i = from - 1; i >= 0; i--) {
      if (results[i].isConflict) return i;
    }
    return null;
  }

  /// The next conflict (`]c`); stays on the last one.
  void nextConflict() {
    cursor = _next(cursor ?? -1) ?? cursor;
    _notify();
  }

  /// The previous conflict (`[c`); stays on the first one.
  void previousConflict() {
    cursor = _previous(cursor ?? results.length) ?? cursor;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_save?.isActive ?? false) save();
    super.dispose();
  }
}
