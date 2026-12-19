import 'dart:io' show ProcessException;

import 'package:flutter/foundation.dart';

import '../query_filter.dart';

import '../backend/models.dart';
import '../local/editors.dart';
import '../local/git_repo.dart' show GitException;
import '../local/ignore_edits.dart';
import '../local/local_backend.dart';
import '../local/paths.dart';
import '../local/repo.dart';
import '../local/trash.dart';
import '../timing/ui_timing.dart';
import 'action_queue.dart';
import 'delete_target.dart';
import 'prefs.dart' show Settings;
import 'session.dart';
import 'shown_gate.dart';
import 'status_store.dart';

/// The sections of the file-first list; [tracked] (clean tracked files) only while all files show.
enum AddIgnoreSection { conflicts, staged, changed, untracked, tracked }

/// What Ignore and untrack was asked about: the rows, and the files whose staged version untracking
/// drops (`Repo.stagedOnly`).
typedef UntrackTarget = ({List<AddIgnoreRow> rows, Map<String, String> staged});

/// One row of the Add and Ignore list: a file side, not a whole status entry.
class AddIgnoreRow {
  AddIgnoreRow(this.file, this.section);

  final StatusFile file;
  final AddIgnoreSection section;

  String get path => file.path;
  String get key => '${section.name}:${file.path}';

  /// True for a directory row: git prints those with a trailing slash.
  bool get isDirectory => path.endsWith('/');

  /// [path] without the directory's trailing slash, so its base name is not empty.
  String get _clean => isDirectory ? path.substring(0, path.length - 1) : path;

  /// The base name, with a slash for a directory, as in Purrage.
  String get name {
    final slash = _clean.lastIndexOf('/');
    final base = slash < 0 ? _clean : _clean.substring(slash + 1);
    return isDirectory ? '$base/' : base;
  }

  /// The folder before the base name; empty at the repository root.
  String get folder {
    final slash = _clean.lastIndexOf('/');
    return slash < 0 ? '' : _clean.substring(0, slash);
  }

  bool get untracked => section == AddIgnoreSection.untracked;
  bool get conflicted => section == AddIgnoreSection.conflicts;

  /// A clean tracked file, listed only while all files show: nothing to stage.
  bool get clean => section == AddIgnoreSection.tracked;
}

/// An Ignore dialog write: the file it went into, the rules it asked for, and what each one came to
/// (added, or already there). The pane selects the file and centres the first new rule from it.
class IgnoreWrite {
  const IgnoreWrite(this.file, this.patterns, this.appends);

  final IgnoreFileRef file;
  final List<String> patterns;
  final List<IgnoreAppend> appends;
}

/// State for the Add and Ignore mode: one file-first list over the shared
/// status store and action queue. Track, untrack, ignore and delete run through
/// the same queue as Changes; the mode owns only its cursor, selection and
/// filter.
class AddIgnoreState extends ChangeNotifier {
  AddIgnoreState(
    this.session, {
    Future<void> Function(List<String> paths)? remove,
    Future<List<String>> Function()? trackedFiles,
  }) : _remove = remove ?? ((paths) => Trash().send(paths, permanent: !session.deleteToTrash)) {
    _trackedFiles = trackedFiles ?? _gitTrackedFiles;
    store.addListener(notifyListeners);
    _gate = ShownGate(session.shownMode, const {'addIgnore'}, _followStatus);
    store.refreshed.addListener(_onRefreshed);
    store.refresh();
    if (showTracked) _loadTracked();
  }

  final Session session;
  final Future<void> Function(List<String> paths) _remove;
  late final Future<List<String>> Function() _trackedFiles;

  static const allFilesPref = 'addIgnoreAllFiles';

  /// All files: every tracked file shows too, the clean ones in the Tracked section. Remembered.
  bool get showTracked => session.prefs.flag(allFilesPref, fallback: false);

  /// The tracked paths while [showTracked]; null until read. Replaced only when it changed, so the
  /// rows built from it stay cached across refreshes that change nothing.
  List<String>? _tracked;

  /// Turn all files on or off.
  void toggleTracked() {
    session.prefs.setFlag(allFilesPref, !showTracked);
    if (showTracked) {
      _loadTracked();
    } else {
      _tracked = null;
    }
    notifyListeners();
  }

  Future<void> _loadTracked() async {
    final List<String> paths;
    try {
      paths = await _trackedFiles();
    } on GitException {
      return; // not a git folder here: the Tracked section stays empty
    } on ProcessException {
      return; // git could not start there: the folder went away meanwhile
    }
    if (_disposed || !showTracked || listEquals(paths, _tracked)) return;
    _tracked = paths;
    notifyListeners();
  }

  Future<List<String>> _gitTrackedFiles() async => await (await ensureRepo())?.trackedFiles() ?? const [];

  StatusStore get store => session.store;
  ActionQueue get actions => session.actions;

  String filter = '';
  bool Function(String) _filterMatcher = (_) => true;
  int cursor = 0;
  final Set<String> _selection = {};
  int? _anchor;
  bool _disposed = false;

  /// Fires on every change of the cursor or the highlight, and on every data change too. The state
  /// itself ([addListener]) fires only when the rows change, so a cursor move rebuilds the two rows
  /// whose highlight changed, not the header, the filter and the list (TASK-251).
  Listenable get selection => _selectionNotice;
  final _selectionNotice = _Notice();

  /// The cursor or the highlight moved; the rows are the same.
  void _moved() {
    if (!_disposed) _selectionNotice.notify();
  }

  /// The last Ignore dialog write, for the panes: select that file, centre its new rule.
  final ignoreWrites = ValueNotifier<IgnoreWrite?>(null);

  /// What the last ignore write did to the list (rows back or now ignored), from the status the
  /// action queue already read; no extra git call.
  IgnoreEffect? lastIgnoreEffect;

  /// The repository on disk the rules engine (ignore, delete) works on: the local backend's own, or,
  /// connected to Neovim, one opened on the root Neovim reports ([ensureRepo]), since Neovim runs on
  /// this machine. Null until that has opened, or when the root is not a git folder here.
  Repo? get repo {
    final b = session.backend;
    if (b is LocalBackend) return b.repo;
    final root = session.repo?.root;
    return root != null && root == _nvimRoot ? _nvimRepo : null;
  }

  Repo? _nvimRepo;
  String? _nvimRoot;
  Future<void>? _opening;

  /// [repo], opening the Neovim session's root first when it changed; a caller that comes while
  /// the open runs waits for the same one.
  Future<Repo?> ensureRepo() async {
    if (session.backend is LocalBackend) return repo;
    final root = session.repo?.root;
    if (root == null) return null;
    if (root != _nvimRoot) {
      _nvimRoot = root;
      _nvimRepo = null;
      _opening = _open(root);
    }
    await _opening;
    return repo;
  }

  Future<void> _open(String root) async {
    try {
      final opened = await Repo.open(root);
      if (_nvimRoot == root) _nvimRepo = opened;
    } on GitException {
      // not a git folder on this machine: ignore and delete stay off
    }
  }

  /// Open [path] (relative to the repository root) in the editor Settings names; a folder (a path
  /// ending in `/`) goes where Settings sends folders: the system's opener unless it says editor.
  /// The error text, or null.
  Future<String?> openInEditor(String path) async {
    final root = session.repo?.root;
    if (root == null) return 'Open needs a local repository.';
    try {
      if (path.endsWith('/')) {
        final inEditor = session.prefs.text(Settings.folderOpenerKey) == 'editor';
        await session.editors.openFolderAs('$root/${path.substring(0, path.length - 1)}', inEditor: inEditor);
      } else {
        await session.editors.open(file: '$root/$path');
      }
      return null;
    } on EditorException catch (e) {
      return '$e';
    }
  }

  /// Every row, in section order and tree order. Built once per status: the store replaces the
  /// [Status] object on every change and never edits one, so the identity is the cache key. Before,
  /// this getter rebuilt and sorted every row on each read, and one cursor move read it a dozen
  /// times (move, selected, actionRows, headersAbove, the build, the pane and the preview).
  List<AddIgnoreRow> get rows {
    final status = store.status;
    final tracked = showTracked ? _tracked : null;
    if (_rows == null || !identical(status, _rowsOf) || !identical(tracked, _rowsTracked)) {
      _rowsOf = status;
      _rowsTracked = tracked;
      _rows = _buildRows(status?.files ?? const <StatusFile>[], tracked ?? const []);
    }
    return _rows!;
  }

  List<AddIgnoreRow>? _rows;
  Status? _rowsOf;
  List<String>? _rowsTracked;

  List<AddIgnoreRow> _buildRows(List<StatusFile> files, List<String> tracked) {
    final out = <AddIgnoreRow>[];
    for (final file in files) {
      if (file.conflicted) {
        out.add(AddIgnoreRow(file, AddIgnoreSection.conflicts));
      } else {
        if (file.staged) out.add(AddIgnoreRow(file, AddIgnoreSection.staged));
        if (file.unstaged) out.add(AddIgnoreRow(file, AddIgnoreSection.changed));
        if (file.untracked) out.add(AddIgnoreRow(file, AddIgnoreSection.untracked));
      }
    }
    if (tracked.isNotEmpty) {
      final listed = {for (final file in files) file.path};
      for (final path in tracked) {
        if (!listed.contains(path)) out.add(AddIgnoreRow(StatusFile({'path': path}), AddIgnoreSection.tracked));
      }
    }
    out.sort((a, b) {
      final bySection = a.section.index.compareTo(b.section.index);
      return bySection != 0 ? bySection : a.path.compareTo(b.path);
    });
    return out;
  }

  /// [rows] that pass the filter, cached for the same rows and filter.
  List<AddIgnoreRow> get visible {
    final all = rows;
    if (_visible == null || !identical(all, _visibleOf) || filter != _visibleFilter) {
      _visibleOf = all;
      _visibleFilter = filter;
      _visible = filter.trim().isEmpty ? all : [for (final row in all) if (_filterMatcher(row.path.toLowerCase())) row];
    }
    return _visible!;
  }

  List<AddIgnoreRow>? _visible, _visibleOf;
  String? _visibleFilter;

  /// The list's items: a section header before the first row of each section, else a row index into
  /// [visible]. Cached for the same [visible], like the section counts beside it.
  List<({AddIgnoreSection? header, int row})> get items {
    final rows = visible;
    if (_items == null || !identical(rows, _itemsOf)) {
      _itemsOf = rows;
      final out = <({AddIgnoreSection? header, int row})>[];
      final counts = <AddIgnoreSection, int>{};
      AddIgnoreSection? last;
      for (var i = 0; i < rows.length; i++) {
        final s = rows[i].section;
        if (s != last) out.add((header: s, row: -1));
        last = s;
        out.add((header: null, row: i));
        counts[s] = (counts[s] ?? 0) + 1;
      }
      _items = out;
      _sectionCounts = counts;
    }
    return _items!;
  }

  List<({AddIgnoreSection? header, int row})>? _items;
  List<AddIgnoreRow>? _itemsOf;
  Map<AddIgnoreSection, int> _sectionCounts = const {};

  /// How many shown rows [section] has.
  int sectionCount(AddIgnoreSection section) {
    items;
    return _sectionCounts[section] ?? 0;
  }

  AddIgnoreRow? get selected => visible.isEmpty ? null : visible[cursor.clamp(0, visible.length - 1)];

  bool isSelected(AddIgnoreRow row) => _selection.contains(row.key);

  List<AddIgnoreRow> get selectedRows => [for (final row in visible) if (isSelected(row)) row];

  int get selectionCount => _selection.length;

  /// The rows an action works on: the highlighted ones, or the cursor row.
  List<AddIgnoreRow> get actionRows {
    final picked = selectedRows;
    if (picked.isNotEmpty) return picked;
    final row = selected;
    return row == null ? const [] : [row];
  }

  void setFilter(String query) {
    filter = query;
    _filterMatcher = compileQueryMatcher(query.trim().toLowerCase());
    cursor = 0;
    _anchor = null;
    _selection.clear();
    _selectCursor();
    notifyListeners();
  }

  void move(int delta) {
    if (visible.isEmpty) return;
    UiTiming.instance.span('addIgnore.move').markPainted(); // the key press -> the frame with the new cursor
    cursor = (cursor + delta).clamp(0, visible.length - 1);
    _selection
      ..clear()
      ..add(visible[cursor].key);
    _anchor = cursor;
    _moved();
  }

  /// Shift + arrow: move the cursor and highlight every row from the anchor to it.
  void extend(int delta) {
    if (visible.isEmpty) return;
    click(cursor + delta, shift: true);
  }

  /// Space: add the cursor row to the highlighted ones, or take it out again.
  void toggleCursor() => click(cursor, ctrl: true);

  /// How many rows sit above [index] in the list with its section headers (for scrolling to it).
  int headersAbove(int index) {
    final rows = visible;
    if (rows.isEmpty) return 0;
    var headers = 0;
    AddIgnoreSection? last;
    for (var i = 0; i <= index.clamp(0, rows.length - 1); i++) {
      if (rows[i].section != last) headers++;
      last = rows[i].section;
    }
    return headers;
  }

  void click(int index, {bool ctrl = false, bool shift = false}) {
    if (visible.isEmpty) return;
    final next = index.clamp(0, visible.length - 1);
    final row = visible[next];
    if (shift) {
      final from = _anchor ?? cursor;
      final low = from < next ? from : next;
      final high = from < next ? next : from;
      _selection.clear();
      for (var i = low; i <= high; i++) {
        _selection.add(visible[i].key);
      }
    } else if (ctrl) {
      if (!_selection.remove(row.key)) _selection.add(row.key);
      _anchor = next;
    } else {
      _selection
        ..clear()
        ..add(row.key);
      _anchor = next;
    }
    cursor = next;
    _selectCursor();
    _moved();
  }

  void selectAll() {
    _selection
      ..clear()
      ..addAll(visible.map((row) => row.key));
    _anchor = 0;
    _moved();
  }

  void collapseSelection() {
    final row = selected;
    if (row == null) return;
    _selection
      ..clear()
      ..add(row.key);
    _anchor = cursor;
    _moved();
  }

  /// Taken just before an action changes the rows; the step it returns runs once the predicted rows
  /// are in. The cursor row left (staged, untracked, ignored, deleted): the cursor and the highlight
  /// go to the next row that is still there, else the nearest one above, else the cursor row's file
  /// wherever it went. A row that stayed keeps the cursor, at its new index.
  void Function() _keepPlace() {
    final before = visible, row = selected;
    return () {
      if (row == null) return;
      final now = {for (final (i, r) in visible.indexed) r.key: i};
      var at = now[row.key];
      if (at == null) {
        final i = before.indexWhere((r) => r.key == row.key);
        final after = before.skip(i + 1).map((r) => now[r.key]).nonNulls;
        final above = before.take(i).toList().reversed.map((r) => now[r.key]).nonNulls;
        at = after.firstOrNull ?? above.firstOrNull;
        if (at == null) {
          final same = visible.indexWhere((r) => r.path == row.path);
          if (same >= 0) at = same;
        }
        if (at == null) return;
        _selection
          ..clear()
          ..add(visible[at].key);
        _anchor = at;
      }
      cursor = at;
      notifyListeners();
    };
  }

  /// Space: add the highlighted rows, or untrack them when they are all staged rows (a toggle, as
  /// Space stages or unstages in Changes).
  Future<ActionResult> addOrUntrackSelected() {
    final rows = actionRows;
    final staged = rows.isNotEmpty && rows.every((row) => row.section == AddIgnoreSection.staged);
    return staged ? untrackSelected() : trackSelected();
  }

  Future<ActionResult> trackSelected() {
    final paths = {for (final row in actionRows) if (!row.conflicted && !row.clean) row.path}.toList();
    if (paths.isEmpty) {
      final rows = actionRows;
      final tracked = rows.isNotEmpty && rows.every((row) => row.clean);
      return Future.value(ActionResult('track', tracked ? 'already tracked' : 'nothing to add'));
    }
    return actions.run(
      'track',
      (b) async {
        for (final path in paths) {
          await b.stage(path);
        }
      },
      predict: (files) => [for (final file in files) paths.contains(file.path) ? file.moved(toStaged: true) : file],
      optimistic: _keepPlace(),
      origin: 'Add and Ignore.track -> LocalBackend.stage',
      command: 'git add -- ${paths.take(8).join(' ')}',
      changed: paths.length,
    );
  }

  Future<ActionResult> untrackSelected() {
    final paths = {
      for (final row in actionRows)
        if (!row.conflicted && row.section != AddIgnoreSection.untracked) row.path,
    }.toList();
    if (paths.isEmpty) return Future.value(const ActionResult('untrack', 'nothing to stop tracking'));
    return actions.run(
      'untrack',
      (b) async {
        for (final path in paths) {
          await b.unstage(path);
        }
      },
      predict: (files) => [for (final file in files) paths.contains(file.path) ? file.moved(toStaged: false) : file],
      optimistic: _keepPlace(),
      origin: 'Add and Ignore.untrack -> LocalBackend.unstage',
      command: 'git restore --staged -- ${paths.take(8).join(' ')}',
      changed: paths.length,
    );
  }

  /// What a delete is about; take it before asking.
  DeleteTarget<AddIgnoreRow> deleteTarget() {
    final rows = actionRows;
    return DeleteTarget(rows, ensureRepo().then((r) {
      return r == null ? null : [for (final row in rows) if (!row.conflicted) pathIn(r.path, row.path)];
    }));
  }

  /// Delete the rows of [asked] (else the selected ones), or none of them if one changed since.
  Future<ActionResult> deleteSelected([DeleteTarget<AddIgnoreRow>? asked]) async {
    final target = asked ?? deleteTarget();
    final rows = target.rows.where((row) => !row.conflicted).toList();
    if (rows.isEmpty) return const ActionResult('delete', 'nothing to delete');
    final paths = await target.paths;
    if (paths.isEmpty) return const ActionResult('delete', 'delete needs a local repository');
    final listed = {for (final row in this.rows) row.key};
    if (!rows.every((row) => listed.contains(row.key)) || !await target.unchanged()) {
      return const ActionResult('delete', 'Nothing deleted: the files changed while you were asked.');
    }
    return actions.run(
      'delete',
      (b) async => _remove(paths),
      predict: (files) => [for (final file in files) if (!rows.any((row) => row.path == file.path)) file],
      optimistic: _keepPlace(),
      origin: 'Add and Ignore.delete -> Trash',
      command: 'trash ${paths.length} item(s)',
      changed: paths.length,
    );
  }

  /// Write a literal ignore rule for each untracked selected row into [target], through the
  /// backend. Tracked rows stay: a rule does not untrack.
  Future<ActionResult> ignoreSelected(IgnoreFileRef target) => _ignoreRows(target, untrack: false);

  /// The row's eye: [ignoreSelected] for every selected row, and a tracked one is stopped as well
  /// (`git rm --cached`; the file stays on disk), so it leaves the list - an untracked row at once,
  /// a tracked one as a staged deletion until the commit that stops tracking it.
  /// A staged version that untracking would drop is dropped only when [asked] names it as it is
  /// now ([untrackTarget]); else nothing happens and the error says so.
  Future<ActionResult> ignoreAndUntrackSelected(IgnoreFileRef target, [UntrackTarget? asked]) =>
      _ignoreRows(target, untrack: true, asked: asked);

  /// What [ignoreAndUntrackSelected] is about; take it before asking.
  Future<UntrackTarget> untrackTarget() async {
    final rows = _ignorable(untrack: true);
    final tracked = _trackedPaths(rows);
    final r = tracked.isEmpty ? null : await ensureRepo();
    return (rows: rows, staged: await r?.stagedOnly(tracked) ?? const <String, String>{});
  }

  List<AddIgnoreRow> _ignorable({required bool untrack}) =>
      actionRows.where((row) => row.untracked || (untrack && !row.conflicted)).toList();

  static List<String> _trackedPaths(List<AddIgnoreRow> rows) => {for (final row in rows) if (!row.untracked) row.path}.toList();

  Future<ActionResult> _ignoreRows(IgnoreFileRef target, {required bool untrack, UntrackTarget? asked}) async {
    final rows = asked?.rows ?? _ignorable(untrack: untrack);
    if (rows.isEmpty) return const ActionResult('ignore', 'nothing to ignore');
    final tracked = untrack ? _trackedPaths(rows) : const <String>[];
    final r = tracked.isEmpty ? null : await ensureRepo();
    if (tracked.isNotEmpty && r == null) {
      return const ActionResult('ignore', 'untracking a tracked row needs a local repository');
    }
    final paths = rows.map((row) => row.path).toSet().toList();
    final before = store.status?.files ?? const <StatusFile>[];
    var appends = const <IgnoreAppend>[];
    final result = await actions.run(
      'ignore',
      (b) async {
        final staged = tracked.isEmpty ? const <String, String>{} : await r!.stagedOnly(tracked);
        final unasked = [for (final e in staged.entries) if (asked?.staged[e.key] != e.value) e.key];
        if (unasked.isNotEmpty) {
          throw GitException('Nothing ignored: untracking would drop the staged version of ${unasked.join(', ')}.');
        }
        appends = await b.appendIgnoreLines(target, paths);
        // The rule first, then the untrack, so the file stops showing as tracked and starts to be
        // ignored in the same trip; `git rm --cached` leaves the file where it is.
        if (tracked.isNotEmpty) await r!.untrack(tracked);
      },
      predict: (files) => [for (final file in files) if (!paths.contains(file.path)) file],
      optimistic: _keepPlace(),
      settled: () async => _noteWrite(target, paths, appends),
      origin: 'Add and Ignore.ignore -> RepoBackend.appendIgnoreLines, Repo.untrack',
      command: tracked.isEmpty
          ? '${_targetName(target)} += ${paths.length} rule(s)'
          : '${_targetName(target)} += ${paths.length} rule(s), git rm --cached -- ${tracked.take(8).join(' ')}',
      changed: paths.length,
    );
    lastIgnoreEffect = IgnoreEffect.between(before, store.status?.files ?? const <StatusFile>[]);
    return result;
  }

  /// Write [patterns] (built by the Ignore dialog) into [target]; the rows in [covered] leave the
  /// list at once, a failure puts them back. The write's file and rules reach the open ignore pane,
  /// which selects the file and centres the first new rule.
  Future<ActionResult> ignoreWith(IgnoreFileRef target, List<String> patterns, {required List<String> covered}) async {
    if (patterns.isEmpty) return const ActionResult('ignore', 'nothing to ignore');
    final before = store.status?.files ?? const <StatusFile>[];
    var appends = const <IgnoreAppend>[];
    final result = await actions.run(
      'ignore',
      (b) async => appends = await b.appendIgnoreLines(target, patterns),
      predict: (files) => [for (final file in files) if (!covered.contains(file.path)) file],
      optimistic: _keepPlace(),
      settled: () async => _noteWrite(target, patterns, appends),
      origin: 'Add and Ignore.ignore -> RepoBackend.appendIgnoreLines',
      command: '${_targetName(target)} += ${patterns.join(' ')}',
      changed: covered.length,
    );
    lastIgnoreEffect = IgnoreEffect.between(before, store.status?.files ?? const <StatusFile>[]);
    return result;
  }

  void _noteWrite(IgnoreFileRef target, List<String> patterns, List<IgnoreAppend> appends) {
    if (appends.isEmpty) return;
    ignoreWrites.value = IgnoreWrite(target, patterns, appends);
  }

  static String _targetName(IgnoreFileRef f) => f.exclude ? 'exclude' : f.path.split('/').last;

  /// Hidden, a new status only marks the mode stale: the tracked list and the selection follow it
  /// once when shown (TASK-192). The status itself stays live in the shared store.
  late final ShownGate _gate;

  void _onRefreshed() {
    if (!_gate.defer()) _followStatus();
  }

  void _followStatus() {
    if (_disposed) return;
    if (showTracked) _loadTracked();
    final keys = {for (final row in visible) row.key};
    _selection.retainWhere(keys.contains);
    _selectCursor();
    notifyListeners();
  }

  void _selectCursor() {
    if (_selection.isNotEmpty || visible.isEmpty) return;
    _selection.add(visible[cursor.clamp(0, visible.length - 1)].key);
  }

  /// A data change: the rows may be others, so the highlight's listeners hear it too.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
    _selectionNotice.notify();
  }

  @override
  void dispose() {
    _disposed = true;
    store.removeListener(notifyListeners);
    store.refreshed.removeListener(_onRefreshed);
    _gate.dispose();
    ignoreWrites.dispose();
    _selectionNotice.dispose();
    super.dispose();
  }
}

/// A notice with no value: the selection moved.
class _Notice extends ChangeNotifier {
  void notify() => notifyListeners();
}
