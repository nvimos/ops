import 'dart:async';

import 'package:flutter/foundation.dart';

import '../backend/repo_backend.dart';
import '../backend/models.dart';
import 'diff_prefs.dart';
import 'nvim_launcher.dart';
import 'overwrites.dart';

/// Runs a backend action; returns the error text, or null (Session.run).
typedef RunAction = Future<String?> Function(Future<void> Function(RepoBackend b) action);

/// A merge that stopped with conflicts, in its worktree (nvimos/merge.lua): the files, which of them
/// are still unresolved, the file open and its hunks. The main checkout is not part of it.
class MergeConflict {
  MergeConflict({required this.base, required this.head, required this.path, required this.files})
    : unresolved = List.of(files);

  final String base, head;

  /// The worktree the merge is in.
  final String path;

  /// Every conflicted file, as the pre-flight named them (during Back into head: the stopped
  /// commit's).
  List<String> files;

  /// Back into head stopped on a conflicting commit: Continue goes on once its files are added.
  bool backing = false;

  /// The files that still have conflicts or are not yet marked resolved.
  List<String> unresolved;

  /// The file open in the conflict view, and its hunks.
  String? file;
  List<ConflictHunk> hunks = const [];

  /// The open file's text as Ops last read or wrote it: a different text on disk is an outside change.
  String? fileText;

  /// Bumped when the open file changed outside Ops, so the merge view reads it again.
  int revision = 0;

  /// Committed in its worktree (Commit), not yet in base: it waits there for testing.
  bool committed = false;

  /// The branch the committed merge is on (`merge/<head>`); empty: on no branch.
  String branch = '';

  /// Commits on top of the merge commit (fixes made while testing).
  int onTop = 0;
}

/// What a merge did: an error, a note for the user, and the conflict it stopped on (the conflict
/// view is then open).
class MergeResult {
  const MergeResult({this.error, this.note, this.conflict, this.waiting, this.gone});

  /// The conflicts went away under a merge that holds work: nothing was done, ask.
  final GoneConflicts? gone;

  final String? error;
  final String? note;
  final MergeConflict? conflict;

  /// A merge is waiting already and nothing was done: ask before it is thrown away.
  final MergeWaiting? waiting;

  /// Base moved while the merge ran (the backends' move_base): nothing was saved, a rebase helps.
  bool get baseMoved => error?.contains(baseMovedText) ?? false;
}

/// An open [merge] whose branches now merge cleanly, and the files of it that hold [work] (null:
/// that cannot be told).
class GoneConflicts {
  const GoneConflicts(this.merge, this.work);

  final MergeConflict merge;
  final List<String>? work;
}

/// The text the backends' merge error carries when base moved during the merge.
const baseMovedText = 'base moved during the merge';

/// The note after a merge: what happened to the folder and to my edits in the merged files.
String mergedNote(String head, String base, MergeOutcome o) {
  final merged = 'Merged $head into $base';
  if (o.behind) return '$merged. Your folder was left behind: $base moved, its files were not brought forward';
  return switch (o.stash) {
    'kept' => '$merged. Your edits clashed with it: the files have conflict markers, the stash '
        '"ops: merge $head" is kept',
    'dropped' => '$merged; your edits are back on top',
    _ => merged,
  };
}

/// The note when a merge stopped on a conflict: which files, and where the merge waits.
String conflictNote(MergeConflict c) =>
    'The merge of ${c.head} into ${c.base} stopped on a conflict in ${c.files.join(', ')}. '
    'It waits in ${c.path}; ${c.base} and your folder are as before';

/// The merges of the app, with conflicts: the pre-flight, the merge worktree, and the open conflict
/// that the conflict layout shows (in Changes and Pull request alike).
class ConflictController extends ChangeNotifier {
  ConflictController(this._run, this._prefs);

  final RunAction _run;
  final DiffPrefs _prefs;

  /// The backend runner, for the merge view of one file (MergeViewState).
  RunAction get run => _run;

  /// The open conflict, or null.
  MergeConflict? current;

  /// Why the open file's hunks could not be read, or null.
  String? loadError;

  /// Why the last abort failed, or null. Shown in the conflict view with retry and leave it.
  String? abortError;

  /// Forgetting the open merge when the backend changes; nothing is written to git.
  void reset() {
    final had = current != null || abortError != null || loadError != null || _prefs.layout == DiffLayout.conflict;
    current = null;
    abortError = null;
    loadError = null;
    _refreshing = false;
    _refreshAgain = false;
    if (had) {
      _prefs.setLayout(DiffLayout.unified);
      notifyListeners();
    }
  }

  void dismissAbortError() {
    if (abortError == null) return;
    abortError = null;
    notifyListeners();
  }

  /// The merge view wrote [file]; the watcher's next hint is not an outside change.
  void noteFileWritten(String file, String text) {
    final c = current;
    if (c != null && c.file == file) c.fileText = text;
  }

  bool _refreshing = false;
  bool _refreshAgain = false;

  /// Read the merge worktree again after a git hint or watcher event: an outside edit or add follows,
  /// and a merge whose folder is gone closes the view.
  Future<String?> refreshExternal() async {
    final c = current;
    if (c == null) return null;
    if (_refreshing) {
      _refreshAgain = true;
      return null;
    }
    _refreshing = true;
    _refreshAgain = false;
    List<String>? unmerged;
    List<ConflictHunk>? hunks;
    String? text;
    var haveText = false;
    String? err;
    try {
      err = await _run((x) async {
        unmerged = await x.mergeUnmerged(c.path);
        final file = c.file;
        if (file != null) {
          hunks = await x.mergeHunks(c.path, file);
          try {
            text = (await x.mergeSides(c.path, file)).result;
            haveText = true;
          } catch (_) {
            haveText = false;
          }
        }
      });
    } finally {
      _refreshing = false;
      if (_refreshAgain && current == c) {
        _refreshAgain = false;
        unawaited(Future<void>.microtask(refreshExternal));
      }
    }
    if (current != c) return err;
    if (err != null) {
      if (err.contains('merge worktree is gone')) {
        reset();
        return null;
      }
      return err;
    }
    var changed = false;
    final now = unmerged;
    if (now != null && !_sameStrings(c.unresolved, now)) {
      c.unresolved = List.of(now);
      changed = true;
    }
    final file = c.file;
    if (file != null) {
      if (haveText && text != null) {
        final known = c.fileText;
        if (known == null) {
          c.fileText = text;
        } else if (known != text) {
          c.fileText = text;
          c.revision++;
          changed = true;
        }
      }
      final h = hunks;
      if (h != null && !_sameHunks(c.hunks, h)) {
        c.hunks = h;
        if (!haveText) {
          c.revision++;
          changed = true;
        }
      }
    }
    if (changed) notifyListeners();
    return null;
  }

  static bool _sameStrings(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameHunks(List<ConflictHunk> a, List<ConflictHunk> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameStrings(a[i].ours, b[i].ours) || !_sameStrings(a[i].theirs, b[i].theirs)) return false;
    }
    return true;
  }

  /// Merge head into base. The pre-flight looks for conflicts first: without one the merge runs at
  /// once; with one, the merge is started in its worktree and the conflict layout opens. [how]
  /// says what happens to my edits in the merged files when base is checked out here. A merge that
  /// waits already is thrown away only when [over] is what is there; else it comes back unharmed.
  Future<MergeResult> merge(String base, String head, {MergeHow how = MergeHow.refuse, MergeWaiting? over}) async {
    String? note;
    MergeConflict? stopped;
    MergeWaiting? waiting;
    final err = await _run((x) async {
      if ((await x.mergePreflight(base, head)).isEmpty) {
        note = mergedNote(head, base, await x.merge(base, head, how: how));
        return;
      }
      final there = await x.mergeWaiting(base, head);
      if (there != null && !there.isStill(over)) {
        waiting = there;
        return;
      }
      final s = await x.mergeStart(base, head);
      if (s.files.isEmpty) {
        // clean after all: commit it, and say so
        note = '${mergedNote(head, base, await x.mergeFinish(base, head, s.path, how: how))}: no conflicts after all';
        return;
      }
      stopped = current = MergeConflict(base: base, head: head, path: s.path, files: s.files);
    });
    if (stopped != null) {
      await _show(stopped!.files.first);
      note = conflictNote(stopped!);
    }
    notifyListeners();
    return MergeResult(error: err, note: note, conflict: stopped, waiting: waiting);
  }

  Future<String?> _show(String file) {
    abortError = null;
    _prefs.setLayout(DiffLayout.conflict);
    return openFile(file);
  }

  /// Open the merge that [waiting] describes, as it was left.
  Future<String?> goOn(String base, String head, MergeWaiting waiting) {
    current = MergeConflict(base: base, head: head, path: waiting.path, files: waiting.files)
      ..unresolved = List.of(waiting.unresolved)
      ..committed = waiting.committed
      ..branch = waiting.branch
      ..onTop = waiting.onTop;
    return _show(waiting.unresolved.firstOrNull ?? waiting.files.first);
  }

  /// What merging head into base (or finishing the open merge, with [path]) would run into in the
  /// main checkout; a failed check reads as nothing in the way (the merge itself still refuses).
  Future<MergeCheck> check(String base, String head, [String? path]) async {
    var result = const MergeCheck();
    await _run((x) async => result = await x.mergeCheck(base, head, path));
    return result;
  }

  /// What throwing away the merge at [path] loses (RepoBackend.mergeWork); null: cannot be told.
  Future<List<String>?> work(String path) async {
    List<String>? files;
    final err = await _run((x) async => files = await x.mergeWork(path));
    return err == null ? files : null;
  }

  /// Why an answer about [shown] must not be acted on: the merge at [path] holds more by now.
  /// Null: nothing new, or the question said it could not tell.
  Future<String?> unshownWork(String path, List<String>? shown) async {
    if (shown == null) return null;
    final now = await work(path);
    final fresh = now?.where((f) => !shown.contains(f)).toList();
    if (fresh != null && fresh.isEmpty) return null;
    return fresh == null ? 'the merge could not be checked again' : '${fresh.join(', ')} changed while you were asked';
  }

  /// Rebase head onto base beside the checkout, for a merge whose base moved; the error text or null.
  /// A head checked out here is rebased in the folder instead (see [rebaseInPlace]).
  Future<String?> rebaseBeside(String base, String head) => _run((x) => x.mergeRebase(base, head));

  /// What [rebaseBeside] writes over in the folder when [head] is checked out here; null: it is
  /// not, and nothing of the folder is touched.
  Future<Overwrites?> rebaseInPlace(String base, String head) async {
    Overwrites? over;
    final err = await _run((x) async {
      if ((await x.status()).branch == head) over = await rebaseOverwritesOf(x, base, head);
    });
    return err == null ? over : const Overwrites(null);
  }

  /// Show the unsaved buffer a merge refused on in a new editor tab.
  Future<String?> openBuffer(int buf) => _run((x) => x.openBufferInTab(buf));

  /// Both modes build a conflict view: one check, and one question, at a time.
  bool _rechecking = false;

  /// Run again when the conflict view opens: a conflict that is gone turns the merge into a plain one
  /// (the worktree is thrown away), and the user is told so. A merge that holds work is left alone:
  /// [MergeResult.gone] then asks for [mergeCleanly] or [keepMerge].
  Future<MergeResult> recheck() async {
    final c = current;
    // a committed merge is the result to test: a clean merge now would drop it and its fixes
    if (c == null || c.committed || _rechecking) return const MergeResult();
    _rechecking = true;
    var clean = false;
    List<String>? held;
    final err = await _run((x) async {
      if ((await x.mergePreflight(c.base, c.head)).isNotEmpty) return;
      held = await x.mergeWork(c.path);
      clean = true;
    });
    if (clean && (held == null || held!.isNotEmpty)) return MergeResult(gone: GoneConflicts(c, held));
    final result = clean ? await _plain(c, holdsWork: false) : MergeResult(error: err);
    _rechecking = false;
    return result;
  }

  /// The answer "keep the merge": the folder and my edits stay.
  void keepMerge() => _rechecking = false;

  /// The answer "merge cleanly": refused when the merge holds more than the question named.
  Future<MergeResult> mergeCleanly(GoneConflicts gone) async {
    final changed = await unshownWork(gone.merge.path, gone.work);
    final result = changed == null
        ? await _plain(gone.merge, holdsWork: true)
        : MergeResult(error: 'Not merged: $changed.');
    _rechecking = false;
    return result;
  }

  /// A merge that [holdsWork] is thrown away only after the plain one went through.
  Future<MergeResult> _plain(MergeConflict c, {required bool holdsWork}) async {
    Future<void> drop(RepoBackend x) async {
      await x.mergeAbort(c.path);
      current = null;
    }

    final err = await _run((x) async {
      if (!holdsWork) await drop(x);
      await x.merge(c.base, c.head);
      if (holdsWork) await drop(x);
    });
    if (current == null) _prefs.setLayout(DiffLayout.unified);
    notifyListeners();
    return MergeResult(error: err, note: 'The conflicts are gone: ${c.head} merges into ${c.base} without them');
  }

  Future<String?> _action(Future<void> Function(RepoBackend x, MergeConflict c) action) async {
    final c = current;
    if (c == null) return 'no merge with conflicts is open';
    final err = await _run((x) => action(x, c));
    notifyListeners();
    return err;
  }

  /// Open a conflicted file: its hunks are read again (a failure shows in the view).
  Future<String?> openFile(String file) async {
    final err = await _action((x, c) async {
      c.file = file;
      c.hunks = await x.mergeHunks(c.path, file);
      try {
        c.fileText = (await x.mergeSides(c.path, file)).result;
      } catch (_) {
        c.fileText = null;
      }
    });
    loadError = err;
    notifyListeners();
    return err;
  }

  /// Take one side of hunk [index] of the open file, then read the file again.
  Future<String?> pickHunk(int index, String side) => _action((x, c) async {
    await x.mergePick(c.path, c.file!, index, side);
    c.hunks = await x.mergeHunks(c.path, c.file!);
    try {
      c.fileText = (await x.mergeSides(c.path, c.file!)).result;
    } catch (_) {
      c.fileText = null;
    }
  });

  /// Mark a file resolved (refused while it has a conflict marker).
  Future<String?> addFile(String file) => _action((x, c) async {
    await x.mergeAdd(c.path, file);
    c.unresolved = await x.mergeUnmerged(c.path);
  });

  /// Complete the merge: commit in the worktree, move base, remove the worktree. [how] as for [merge].
  Future<MergeResult> finish({MergeHow how = MergeHow.refuse}) async {
    final c = current;
    String? note;
    final err = await _action((x, _) async {
      note = mergedNote(c!.head, c.base, await x.mergeFinish(c.base, c.head, c.path, how: how));
      current = null;
    });
    if (current == null) _prefs.setLayout(DiffLayout.unified);
    notifyListeners();
    return MergeResult(error: err, note: note);
  }

  /// Commit the merge in its worktree on `merge/<head>` and keep the worktree for testing; base
  /// does not move. The conflict view stays open, now offering Merge into base.
  Future<MergeResult> commit() async {
    String? note;
    final err = await _action((x, c) async {
      c.branch = await x.mergeCommit(c.base, c.head, c.path);
      c.committed = true;
      note = 'Committed the merge on ${c.branch} in ${c.path}; test it there, then Merge into ${c.base}';
    });
    return MergeResult(error: err, note: note);
  }

  /// Fast-forward base to the committed merge and what is on top of it; the worktree and its branch
  /// go. Base that moved meanwhile is refused ([MergeResult.baseMoved]): [rebaseCommitted] helps.
  Future<MergeResult> mergeInto({MergeHow how = MergeHow.refuse}) async {
    final c = current;
    String? note;
    final err = await _action((x, _) async {
      note = mergedNote(c!.head, c.base, await x.mergeInto(c.base, c.head, c.path, how: how));
      current = null;
    });
    if (current == null) _prefs.setLayout(DiffLayout.unified);
    notifyListeners();
    return MergeResult(error: err, note: note);
  }

  /// Make the committed merge again on base as it is now, with its resolution and the commits on
  /// top; nothing goes into base. The note says to test again.
  Future<MergeResult> rebaseCommitted() async {
    String? note;
    final err = await _action((x, c) async {
      final next = await x.mergeRebaseCommitted(c.base, c.head, c.path);
      note = next == RepoBackend.upToDate
          ? '${c.branch.isEmpty ? 'The merge' : c.branch} is on ${c.base} already'
          : 'Rebased ${c.branch.isEmpty ? 'the merge' : c.branch} onto ${c.base}; test it again, then Merge into ${c.base}';
    });
    return MergeResult(error: err, note: note);
  }

  /// Back into head the [way] picked; a stop on a conflicting commit shows its files here.
  Future<MergeResult> back(BackWay way) =>
      _backStep((x, c) => x.mergeBack(c.base, c.head, c.path, way), way == BackWay.fastForward ? 'Moved' : 'Rebased');

  /// Go on with Back into head after the stopped commit's files are added.
  Future<MergeResult> backContinue() => _backStep((x, c) => x.mergeBackContinue(c.base, c.head, c.path), 'Rebased');

  Future<MergeResult> _backStep(Future<BackStep> Function(RepoBackend x, MergeConflict c) step, String verb) async {
    final c = current;
    String? note;
    BackStep? s;
    final err = await _action((x, m) async => s = await step(x, m));
    if (err == null && s != null && c != null) {
      if (s!.done) {
        current = null;
        _prefs.setLayout(DiffLayout.unified);
        note = '$verb the work of the merge into ${c.head}; the merge folder and ${c.branch.isEmpty ? 'its branch' : c.branch} are gone';
      } else {
        c
          ..backing = true
          ..files = s!.files
          ..unresolved = List.of(s!.files);
        await openFile(s!.files.first);
        note = 'A commit of ${c.head} conflicts in ${s!.files.join(', ')}: resolve and add them, then Continue';
      }
    }
    notifyListeners();
    return MergeResult(error: err, note: note);
  }

  /// Stop Back into head: the merge folder is back on the committed merge, head untouched.
  Future<String?> backAbort() async {
    final err = await _action((x, c) async {
      await x.mergeBackAbort(c.head, c.path);
      c
        ..backing = false
        ..unresolved = [];
    });
    return err;
  }

  /// Throw the merge away: the worktree is removed, base is not touched.
  Future<String?> abort() async {
    abortError = null;
    final err = await _action((x, c) async {
      await x.mergeAbort(c.path);
      current = null;
    });
    if (err != null) abortError = err;
    if (current == null) _prefs.setLayout(DiffLayout.unified);
    notifyListeners();
    return err;
  }
}

/// Open a conflicted file in a new nvim-qt window (not in diff mode). Returns the error text, or null.
Future<String?> openInNvimQt(String fullPath) => startNvimQt([fullPath]);
