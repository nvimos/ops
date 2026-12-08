part of 'changes.dart';

/// Stage, unstage, discard, hunk and commit actions.
mixin _ChangesActions on _ChangesPanes {
  Future<String?> toggleCurrent() {
    final h = currentHunk, path = selected;
    if (path == null || isConflicted(path)) return Future.value(null);
    return h != null ? toggleHunk(h) : moveFile(path, staged: selectedStaged);
  }

  /// `s` / `u`: only when the selection is on the side it moves from.
  Future<String?> stageCurrent() => selectedStaged ? Future.value(null) : toggleCurrent();
  Future<String?> unstageCurrent() => selectedStaged ? toggleCurrent() : Future.value(null);

  /// The line `o` opens: the current hunk's first changed line, else the first hunk's, else 1.
  int get currentLine => (currentHunk ?? diff?.hunks.firstOrNull)?.firstChangedLine ?? 1;

  /// Run an action, then refresh; timed as `changes.<name>`. [optimistic] changes what the view
  /// shows before git answers; the refresh after the action keeps it or puts it back. Returns the
  /// error text, or null.
  /// [predict] moves the rows of the shared status, [optimistic] what this view shows around them.
  Future<String?> act(
    String name,
    Future<void> Function(RepoBackend b) action, {
    Prediction? predict,
    void Function()? optimistic,
  }) async {
    final r = await actions.run(
      name,
      action,
      area: 'changes',
      predict: predict,
      optimistic: optimistic,
      settled: () => _reconciling,
    );
    return r.error;
  }

  Future<String?> commit(String message) => act('commit', (b) => b.commit(message));

  /// Stage every file of the unstaged side, or unstage every staged one.
  Future<String?> moveAll({required bool staged}) => _moveSet(staged ? this.staged : unstaged, staged: staged, name: 'All');

  /// Stage (or unstage) the files that sit directly in [dir] of the unstaged (staged) side: the
  /// files the tree shows under that folder row.
  Future<String?> moveDir(String dir, {required bool staged}) {
    final files = [
      for (final f in staged ? this.staged : unstaged)
        if (f.path.substring(0, f.path.lastIndexOf('/') + 1) == '$dir/') f,
    ];
    return _moveSet(files, staged: staged, name: 'Dir');
  }

  Future<String?> _moveSet(Iterable<StatusFile> files, {required bool staged, required String name}) {
    final paths = {for (final f in files) f.path};
    final next = _neighbour(paths, staged: staged);
    return act(
      staged ? 'unstage$name' : 'stage$name',
      (b) async {
        for (final p in paths) {
          staged ? await b.unstage(p) : await b.stage(p);
        }
      },
      predict: (files) => _moved(files, paths, toStaged: !staged),
      optimistic: () => _followMove(paths, toStaged: !staged, next: next),
    );
  }

  /// Stage an unstaged file, or unstage a staged one. The file moves to the other list at once.
  Future<String?> moveFile(String path, {required bool staged}) async {
    if (isConflicted(path)) return null;
    final next = _neighbour({path}, staged: staged);
    return act(
      staged ? 'unstage' : 'stage',
      (b) => staged ? b.unstage(path) : b.stage(path),
      predict: (files) => _moved(files, {path}, toStaged: !staged),
      optimistic: () => _followMove({path}, toStaged: !staged, next: next),
    );
  }

  /// Before [paths] leave the list on side [staged]: the file the selection goes to when it is one
  /// of them — the next file that stays, in the order shown, else the nearest one above. Null: the
  /// selection is not among them, or nothing stays in that list.
  String? _neighbour(Set<String> paths, {required bool staged}) {
    if (selected == null || selectedStaged != staged || !paths.contains(selected)) return null;
    final files = staged ? this.staged : unstaged;
    final i = files.indexWhere((f) => f.path == selected);
    if (i < 0) return null;
    for (final f in files.skip(i + 1)) {
      if (!paths.contains(f.path)) return f.path;
    }
    for (final f in files.take(i).toList().reversed) {
      if (!paths.contains(f.path)) return f.path;
    }
    return null;
  }

  /// What git status will most likely say after staging or unstaging [paths] as whole files.
  static List<StatusFile> _moved(List<StatusFile> files, Set<String> paths, {required bool toStaged}) => [
    for (final f in files) paths.contains(f.path) ? f.moved(toStaged: toStaged) : f,
  ];

  /// The selected file moved: the selection stays in its list on [next] (from [_neighbour]) and
  /// loads that file's diff; with no [next] (the list is empty now) it follows its file to the
  /// other list.
  void _followMove(Set<String> paths, {required bool toStaged, String? next}) {
    if (next != null) {
      select(next, staged: !toStaged);
    } else if (selected != null && paths.contains(selected)) {
      selectedStaged = toStaged;
    }
    _handOverRoom();
  }

  /// What a discard of [hunk] or the whole of [path] (the selected file) is about; take it before
  /// asking. Null: nothing to discard there.
  DiscardTarget? discardTarget({String? path, Hunk? hunk}) {
    final of = path ?? selected, backend = session.backend;
    if (of == null || backend == null || isConflicted(of)) return null;
    final root = backend is LocalBackend ? backend.root : session.repo?.root;
    final untracked = unstaged.any((f) => f.path == of && f.untracked);
    return DiscardTarget(backend, of, untracked: untracked, hunk: hunk, root: root);
  }

  Future<String?> discard(DiscardTarget t) => act(t.hunk == null ? 'discard' : 'discardHunk', t.discard);

  Future<String?> discardFile(String path) async {
    final target = discardTarget(path: path);
    return target == null ? null : discard(target);
  }

  /// Stage a hunk of the selected unstaged file, or unstage one of the selected staged file. Not
  /// optimistic: the other hunks' line numbers shift, only git knows them.
  Future<String?> toggleHunk(Hunk h) async {
    final path = selected!;
    if (isConflicted(path)) return null;
    return act(
      selectedStaged ? 'unstageHunk' : 'stageHunk',
      (b) => selectedStaged ? b.unstageHunk(path, h) : b.stageHunk(path, h),
    );
  }

  /// Open the selected file in Neovim at [line] (new side only; deletions have no line there).
  Future<String?> openLine(int line, {required bool isOld}) async {
    final path = selected;
    if (isOld || path == null || !session.hasEditor) return null;
    return session.runEditor((e) => e.open(path, line));
  }
}
