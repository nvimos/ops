import 'dart:convert';
import 'dart:io';

import '../backend/models.dart';
import '../backend/repo_backend.dart';
import 'git_command.dart';
import 'git_repo.dart';
import 'paths.dart';
import 'repo.dart';
import 'system.dart';

/// Merging beside the main checkout, for the local backend: the same flow as the relay's
/// `nvimos/merge.lua` (OpenSpec change `merge-beside-checkout`), without Neovim, so there are no
/// buffers to refuse on or reload.
///
/// - a merge into a base that is not checked out is made without a work tree (`merge-tree`,
///   `commit-tree`) and base moves with `update-ref`, guarded by its old commit
/// - with base checked out and the folder clean, it is a plain `git merge`
/// - with base checked out and changes in the folder, it is made without a work tree too and the
///   folder is brought forward (`read-tree -m -u`); [MergeHow] says what happens to my changes in
///   the files the merge changes
/// - a merge with conflicts waits in a worktree of its own: `<temp>/nvimos-ops/<repo>/merge-<branch>`,
///   or beside the main checkout, `<parent>/<repo>-merge-<branch>` (Settings: Merge worktrees)
/// - committed there, it is on the branch `merge/<head>` until it goes into base: commits on top of
///   it (a fix found while testing) go with it
class LocalMerge {
  LocalMerge(this.root, this._git, {String? tempRoot, this.beside = false})
    : tempRoot = tempRoot ?? Platform.environment['TEMP'] ?? Directory.systemTemp.path;

  /// The main checkout, forward slashes.
  final String root;

  /// Where the `nvimos-ops` folder of merge worktrees goes (tests pass a temp folder).
  final String tempRoot;

  /// A new merge worktree goes beside the main checkout, not into [tempRoot].
  final bool beside;

  final GitCommand _git;

  static final _marker = RegExp(r'^(<<<<<<<|\|{7}( |\r?$)|=======\r?$|>>>>>>>)');

  /// The start of the base section of merge.conflictStyle diff3 and zdiff3.
  static bool _isBase(String bare) => bare == '|||||||' || bare.startsWith('||||||| ');

  Future<ProcessOutput> _run(List<String> args, {String? cwd, String? stdin, Set<int> ok = const {0}}) async {
    final r = await _git.run(['-c', 'core.quotepath=false', ...args], cwd: cwd ?? root, stdin: stdin);
    if (!ok.contains(r.exitCode)) {
      final text = r.stderr.trim().isNotEmpty ? r.stderr.trim() : r.stdout.trim();
      final verb = args.firstWhere((a) => !a.startsWith('-') && !a.contains('='), orElse: () => args.first);
      throw GitException('nvimos: git $verb: $text', detail: 'command: git ${args.join(' ')}\ncwd: ${cwd ?? root}');
    }
    return r;
  }

  Future<String> _out(List<String> args, {String? cwd}) async => (await _run(args, cwd: cwd)).stdout.trim();

  Future<bool> _ok(List<String> args, {String? cwd}) async =>
      (await _git.run(args, cwd: cwd ?? root)).exitCode == 0;

  static List<String> _lines(String s) => const LineSplitter().convert(s).where((l) => l.isNotEmpty).toList();

  Future<String?> _current() async {
    final b = await _out(['branch', '--show-current']);
    return b.isEmpty ? null : b;
  }

  // The worktree a new merge of [head] goes to: '/' in the branch name becomes '-'.
  String pathFor(String head) => _places(head)[beside ? 1 : 0];

  // Every place a merge of [head] may wait in: the temp folder, beside the checkout, and the flat
  // temp layout of older versions.
  List<String> _places(String head) {
    final name = root.split('/').last, branch = head.replaceAll('/', '-');
    final temp = '${tempRoot.replaceAll('\\', '/')}/nvimos-ops';
    final parent = root.substring(0, root.lastIndexOf('/'));
    return ['$temp/$name/merge-$branch', '$parent/$name-merge-$branch', '$temp/merge.$name.$branch'];
  }

  /// The branch a committed merge of [head] is on until it goes into base.
  static String branchFor(String head) => 'merge/$head';

  // Short pauses before a removal that found the folder held is tried again.
  static const _removeWaits = [Duration(milliseconds: 40), Duration(milliseconds: 80), Duration(milliseconds: 160)];

  static String _worktreeKey(String path) {
    final normalized = canonicalPath(path);
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  static bool _isLiveWorktree(String path) =>
      Directory(path).existsSync() && FileSystemEntity.typeSync('$path/.git') != FileSystemEntityType.notFound;

  // Worktrees git lists, by normalized folder, with the branch each has checked out (empty when detached).
  Future<Map<String, String>> _worktreePaths() async {
    final map = <String, String>{};
    String? path;
    var branch = '';
    void flush() {
      if (path != null) map[_worktreeKey(path!)] = branch;
      path = null;
      branch = '';
    }
    for (final line in [..._lines(await _out(['worktree', 'list', '--porcelain'])), '']) {
      if (line.startsWith('worktree ')) {
        flush();
        path = line.substring(9);
      } else if (line.startsWith('branch refs/heads/')) {
        branch = line.substring('branch refs/heads/'.length);
      } else if (line.isEmpty) {
        flush();
      }
    }
    return map;
  }

  static String _briefReason(String? text) {
    if (text == null) return '';
    final lines = _lines(text);
    return lines.isEmpty ? text.trim() : lines.last;
  }

  // A folder another process uses as its working directory cannot be renamed on Windows. Check
  // that before git worktree remove touches it, so a refused abort leaves the worktree whole.
  Future<void> _checkRemovable(String path) async {
    final probe = '$path.nvimos-check-${DateTime.now().microsecondsSinceEpoch}';
    try {
      Directory(path).renameSync(probe);
    } on FileSystemException catch (e) {
      final why = e.osError?.message ?? e.message;
      throw GitException(
        'nvimos: cannot remove merge worktree $path: the folder is in use ($why); '
        'close any program using it and retry',
        detail: '$e',
      );
    }
    try {
      Directory(probe).renameSync(path);
    } on FileSystemException catch (e) {
      throw GitException('nvimos: the merge worktree was moved to $probe and could not be put back: ${e.message}', detail: '$e');
    }
  }

  /// Remove the merge worktree at [path] without half-deleting one git still lists: a held folder
  /// is retried briefly, then reported by name; an empty one left when the holder has gone is removed.
  Future<void> _removeWorktree(String path, {bool checked = false}) async {
    final normalized = canonicalPath(path);
    final dir = Directory(normalized);
    final key = _worktreeKey(normalized);
    if (!dir.existsSync()) {
      await _git.run(['worktree', 'prune'], cwd: root);
      return;
    }
    var registered = (await _worktreePaths()).containsKey(key);
    String? reason;
    if (registered) {
      if (!checked) await _checkRemovable(normalized);
      for (var attempt = 0; attempt <= _removeWaits.length; attempt++) {
        final r = await _git.run(['worktree', 'remove', '--force', normalized], cwd: root);
        if (r.exitCode == 0) {
          reason = null;
          break;
        }
        reason = r.stderr.trim().isNotEmpty ? r.stderr.trim() : r.stdout.trim();
        registered = (await _worktreePaths()).containsKey(key);
        if (!registered || !dir.existsSync()) break;
        if (attempt < _removeWaits.length) await Future<void>.delayed(_removeWaits[attempt]);
      }
      registered = (await _worktreePaths()).containsKey(key);
    }
    if (registered && dir.existsSync()) {
      final why = _briefReason(reason);
      throw GitException(
        'nvimos: cannot remove merge worktree $normalized: ${why.isEmpty ? 'the folder is still in use' : why}; '
        'close any program using it and retry',
        detail: reason,
      );
    }
    await _git.run(['worktree', 'prune'], cwd: root);
    for (var attempt = 0; attempt <= _removeWaits.length; attempt++) {
      if (!dir.existsSync()) return;
      try {
        dir.deleteSync(recursive: true);
        return;
      } on FileSystemException catch (e) {
        reason = e.message;
        if (attempt >= _removeWaits.length) {
          throw GitException(
            'nvimos: cannot remove merge worktree $normalized: ${_briefReason(reason)}; '
            'close any program using it and retry',
            detail: '$e',
          );
        }
        await Future<void>.delayed(_removeWaits[attempt]);
      }
    }
  }

  // Move base from [old] to [commit], guarded by [old]. The text is what Ops looks for to offer a rebase.
  Future<void> _moveBase(String base, String commit, String old, String head) async {
    final r = await _git.run(['update-ref', '-m', 'nvimos: merge $head into $base', 'refs/heads/$base', commit, old], cwd: root);
    if (r.exitCode != 0) {
      throw GitException('nvimos: base moved during the merge: $base is at a new commit; nothing was saved');
    }
  }

  /// Base's commit now and what it would move to, merged without a work tree; a fast-forward when
  /// head already has all of base. [commit] false gives just the merged tree. A conflict throws.
  Future<(String, String)> treeMerge(String base, String head, {bool commit = true}) async {
    final old = await _out(['rev-parse', '--verify', 'refs/heads/$base']);
    final headSha = await _out(['rev-parse', '--verify', head]);
    if (await _out(['merge-base', old, headSha]) == old) return (old, headSha);
    final r = await _run(['merge-tree', '--write-tree', '--name-only', base, head], ok: {0, 1});
    final out = _conflictLines(r.stdout);
    if (r.exitCode == 1) {
      throw GitException('nvimos: merge conflict in ${out.skip(1).join(', ')} (nothing changed)');
    }
    if (!commit) return (old, out.first);
    final c = await _out(['commit-tree', out.first, '-p', old, '-p', headSha, '-m', "Merge branch '$head' into $base"]);
    return (old, c);
  }

  // merge-tree's output: the tree, then the conflicted files up to the first empty line.
  static List<String> _conflictLines(String stdout) {
    final all = const LineSplitter().convert(stdout);
    final end = all.indexOf('', 1);
    return all.sublist(0, end < 0 ? all.length : end);
  }

  /// The files a merge of [head] into [base] would conflict on; nothing changes.
  Future<List<String>> preflight(String base, String head) async {
    final r = await _run(['merge-tree', '--write-tree', '--name-only', base, head], ok: {0, 1});
    if (r.exitCode == 0) return const [];
    final out = _conflictLines(r.stdout);
    if (out.isEmpty || !RegExp(r'^[0-9a-f]{40,64}$').hasMatch(out.first)) {
      final text = r.stderr.trim().isNotEmpty ? r.stderr.trim() : r.stdout.trim();
      throw GitException('nvimos: git merge-tree: $text');
    }
    return out.skip(1).toList();
  }

  // Both names of a rename: the old one is a file of mine the merge takes away.
  Future<List<String>> _changed(String old, String commit) async =>
      _lines(await _out(['diff', '--name-only', '--no-renames', old, commit]));

  // Untracked files, ignored ones too, where the merge writes or removes [changed], or a folder of
  // them: git refuses to bring the folder forward over these.
  Future<List<String>> _inTheWay(List<String> changed) async {
    final specs = <String>{};
    for (final f in changed) {
      specs.add(f);
      for (var at = f.indexOf('/'); at > 0; at = f.indexOf('/', at + 1)) {
        if (File('$root/${f.substring(0, at)}').existsSync()) specs.add(f.substring(0, at));
      }
    }
    if (specs.isEmpty) return const [];
    // Where the file system ignores case, my Notes.txt is the merge's notes.txt.
    final ignorecase = await _git.run(['config', '--type=bool', '--get', 'core.ignorecase'], cwd: root);
    final magic = ignorecase.stdout.trim() == 'true' ? ':(icase,literal)' : ':(literal)';
    final out = <String>[];
    for (final batch in Repo.argumentBatches([for (final s in specs) '$magic$s'])) {
      out.addAll(_names((await _run(['ls-files', '--others', '-z', '--', ...batch])).stdout));
    }
    return out;
  }

  static Iterable<String> _names(String z) => z.split('\u0000').where((e) => e.isNotEmpty);

  /// The untracked files, ignored ones too, that a forced checkout of [ref] writes over or removes:
  /// where [ref] has a path that the index lacks.
  Future<List<String>> checkoutOverwrites(String ref) async => _inTheWay(await _lacking(ref));

  Future<List<String>> _lacking(String ref) async =>
      _names((await _run(['diff', '--cached', '--name-only', '--no-renames', '--diff-filter=D', '-z', ref, '--'])).stdout).toList();

  /// The untracked files, ignored ones too, where the in-place rebase of [head] onto [base] writes
  /// or removes a file: [base]'s, and those of every commit it replays (one added and removed again
  /// in between too). A head that is not checked out is refused, so nothing is in its way.
  Future<List<String>> rebaseOverwrites(String base, String head) async {
    if (await _current() != head || await _out(['rev-list', '--count', '$head..$base']) == '0') return const [];
    final replayed = await _run([
      'log', '--no-merges', '--right-only', '--cherry-pick', '--no-renames', '--no-show-signature', //
      '--diff-filter=d', '--name-only', '--format=', '-z', '$base...$head', '--',
    ]);
    return _inTheWay([...await _lacking(base), ..._names(replayed.stdout)]);
  }

  /// The merge that waits in [head]'s folder, which [start] would delete; null when there is none.
  /// A folder git cannot read throws: nothing is deleted then.
  Future<MergeWaiting?> waiting(String base, String head) async {
    for (final path in _places(head)) {
      if (FileSystemEntity.typeSync('$path/.git') != FileSystemEntityType.notFound) return _waitingAt(base, head, path);
    }
    return null;
  }

  Future<MergeWaiting?> _waitingAt(String base, String head, String path) async {
    var sides = ['HEAD', 'MERGE_HEAD'];
    var branch = '';
    var onTop = 0;
    final committed = !await _ok(['rev-parse', '-q', '--verify', 'MERGE_HEAD'], cwd: path);
    if (committed) {
      // committed already (Commit, or a refused finish): it waits while base lacks it
      final merge = await mergeCommit(base, path);
      if (merge == null) return null;
      sides = ['$merge^1', '$merge^2'];
      branch = await _out(['branch', '--show-current'], cwd: path);
      onTop = int.parse(await _out(['rev-list', '--count', '$merge..HEAD'], cwd: path));
    }
    final [ours, theirs] = _lines(await _out(['rev-parse', ...sides], cwd: path));
    final unresolved = await unmerged(path);
    final files = {...await preflight(ours, theirs), ...unresolved}.toList();
    final [baseNow, headNow] = _lines(await _out(['rev-parse', 'refs/heads/$base', head]));
    // a committed merge goes on after base moved too: Merge into base offers its rebase then
    final same = headNow == theirs && (committed || baseNow == ours);
    return MergeWaiting(
      path: path,
      files: files,
      unresolved: unresolved,
      canGoOn: files.isNotEmpty && same,
      committed: committed,
      branch: branch,
      onTop: onTop,
    );
  }

  /// The merge commit of the committed merge at [path]: the oldest merge on HEAD's first-parent line
  /// that [base] lacks; null when there is none (base has it all).
  Future<String?> mergeCommit(String base, String path) async =>
      _lines(await _out(['rev-list', '--first-parent', '--merges', '--reverse', 'refs/heads/$base..HEAD'], cwd: path)).firstOrNull;

  // Of [paths]: the ones with uncommitted changes to tracked files.
  Future<List<String>> _dirty(List<String> paths) async {
    if (paths.isEmpty) return const [];
    final out = (await _run(['status', '--porcelain=v1', '-z', '--untracked-files=no', '--', ...paths])).stdout;
    final entries = out.split('\u0000').where((e) => e.isNotEmpty).toList();
    final files = <String>[];
    for (var i = 0; i < entries.length; i++) {
      files.add(entries[i].substring(3));
      if (entries[i].startsWith('R') || entries[i].startsWith('C')) i++;
    }
    return files;
  }

  /// What the merge would run into in the main checkout (no buffers here: `unsaved` is empty).
  Future<MergeCheck> check(String base, String head, [String? path]) async {
    if (await _current() != base) return const MergeCheck();
    if (!await _ok(['show-ref', '--verify', '-q', 'refs/heads/$base'])) {
      throw GitException('nvimos: the base must be a local branch: $base');
    }
    final List<String> paths;
    if (path != null) {
      final inProgress = await _ok(['rev-parse', '-q', '--verify', 'MERGE_HEAD'], cwd: path);
      final from = inProgress ? null : await mergeCommit(base, path);
      paths = _lines(await _out(['diff', '--name-only', '--no-renames', if (inProgress) ...['--cached', 'HEAD'] else ...['${from ?? 'HEAD'}^1', 'HEAD']], cwd: path));
    } else {
      final (old, next) = await treeMerge(base, head, commit: false);
      paths = await _changed(old, next);
    }
    return MergeCheck(here: true, files: await _dirty(paths));
  }

  /// Move base (checked out here) and bring the folder forward; see [MergeHow]. What would stop the
  /// folder from following is refused before anything is moved or discarded.
  Future<MergeOutcome> forward(String base, String head, String old, String commit, MergeHow how, {String? kept}) async {
    final where = kept == null ? '' : ' (the merge commit is kept in $kept)';
    final changed = await _changed(old, commit);
    final dirty = await _dirty(changed);
    if (dirty.isNotEmpty && how == MergeHow.behind) {
      await _moveBase(base, commit, old, head);
      return MergeOutcome(commit, behind: true);
    }
    final untracked = await _inTheWay(changed);
    if (untracked.isNotEmpty) {
      throw GitException('nvimos: untracked files in the way of the merge: ${untracked.join(', ')}$where');
    }
    if (dirty.isNotEmpty && how == MergeHow.refuse) {
      throw GitException('nvimos: uncommitted changes in ${dirty.join(', ')}$where');
    }
    final discard = how == MergeHow.discard ? dirty : const <String>[];
    // What I discard is kept in the stash too, until the folder has followed.
    final saved = dirty.isEmpty
        ? null
        : how == MergeHow.stash
        ? await _stash(head, dirty)
        : await _snapshot(head);
    await _follow(base, head, old, commit, discard: discard, saved: saved);
    String? stash;
    if (saved != null && discard.isNotEmpty) await _drop(saved);
    if (saved != null && discard.isEmpty) {
      if (await _ok(['stash', 'apply', '-q', '--index'])) {
        await _run(['stash', 'drop', '-q']);
        stash = 'dropped';
      } else {
        // A clash in the staged part touches nothing: apply again without --index. A clash in the
        // files has left the markers already, and git refuses to apply onto an unmerged index
        // ("could not write index", exit 128 since git 2.5x, 1 before).
        if ((await unmerged(root)).isEmpty) await _run(['stash', 'apply', '-q'], ok: {0, 1});
        stash = 'kept';
      }
    }
    return MergeOutcome(commit, stash: stash);
  }

  Future<String> _stashTop() async =>
      (await _git.run(['rev-parse', '-q', '--verify', 'refs/stash'], cwd: root)).stdout.trim();

  // Stash [files]; null when there was nothing git could save (the top is then not ours).
  Future<String?> _stash(String head, List<String> files) async {
    final before = await _stashTop();
    await _run(['stash', 'push', '-q', '-m', 'ops: merge $head', '--', ...files]);
    final after = await _stashTop();
    return after == before ? null : after;
  }

  // A stash entry of everything uncommitted, with the folder left as it is.
  Future<String?> _snapshot(String head) async {
    final sha = await _out(['stash', 'create', 'ops: merge $head']);
    if (sha.isEmpty) return null;
    await _run(['stash', 'store', '-q', '-m', 'ops: merge $head', sha]);
    return sha;
  }

  Future<void> _drop(String sha) async {
    if (await _stashTop() == sha) await _run(['stash', 'drop', '-q']);
  }

  // Move base, then the folder. A folder that cannot follow puts base back (left moved, the old
  // index would show as staged changes that undo the merge) and gives my edits back, or says where
  // they are.
  Future<void> _follow(String base, String head, String old, String commit, {required List<String> discard, String? saved}) async {
    var moved = false;
    try {
      await _moveBase(base, commit, old, head);
      moved = true;
      if (discard.isNotEmpty) await _discard(discard, old);
      await _run(['read-tree', '-m', '-u', old, commit]);
    } on GitException catch (e) {
      final notes = <String>[];
      if (moved) {
        final back = await _git.run(['update-ref', '-m', 'nvimos: merge $head undone', 'refs/heads/$base', old, commit], cwd: root);
        notes.add(back.exitCode == 0 ? '$base was put back' : '$base could not be put back: it moved again');
      }
      if (saved != null && !await _giveBack(saved, discard)) {
        final short = saved.substring(0, 9);
        notes.add("your edits are in git stash ('ops: merge $head', $short); merged files may remain in the folder: "
            "once it is clean, run 'git stash apply $short' to bring the edits back");
      }
      if (notes.isEmpty) rethrow;
      throw GitException([e.message, ...notes].join('\n'), detail: e.detail);
    }
  }

  // My edits back from the stash entry [sha]: popped, or, after a discard, the discarded files only.
  // False leaves the entry; a pop never writes over what is in the folder.
  Future<bool> _giveBack(String sha, List<String> discarded) async {
    try {
      if (discarded.isEmpty) {
        return await _stashTop() == sha && await _ok(['stash', 'pop', '-q', '--index']);
      }
      for (final f in discarded) {
        final staged = await _out(['ls-tree', '$sha^2', '--', f]);
        if (staged.isEmpty) {
          await _run(['update-index', '--force-remove', '--', f]);
        } else {
          final [mode, _, blob] = staged.split('\t').first.split(' ');
          await _run(['update-index', '--add', '--cacheinfo', '$mode,$blob,$f']);
        }
        if (await _ok(['cat-file', '-e', '$sha:$f'])) {
          await _run(['restore', '--source=$sha', '--worktree', '--', f]);
        } else if (File('$root/$f').existsSync()) {
          File('$root/$f').deleteSync();
        }
      }
      await _drop(sha);
      return true;
    } on Exception {
      return false;
    }
  }

  Future<void> _discard(List<String> files, String old) async {
    for (final f in files) {
      if (await _ok(['cat-file', '-e', '$old:$f'])) {
        await _run(['restore', '--source=$old', '--staged', '--worktree', '--', f]);
      } else {
        await _run(['rm', '-q', '-f', '--', f]);
      }
    }
  }

  /// Merge [head] into the local branch [base]; see the class.
  Future<MergeOutcome> merge(String base, String head, MergeHow how) async {
    if (base == head) throw GitException('nvimos: base and head are the same');
    await _git.preflight('merge', root);
    if (!await _ok(['show-ref', '--verify', '-q', 'refs/heads/$base'])) {
      throw GitException('nvimos: the base must be a local branch: $base');
    }
    if (await _out(['rev-list', '--count', '$base..$head']) == '0') {
      throw GitException('nvimos: $head has nothing that $base lacks');
    }
    if (await _current() != base) {
      final where = await _checkedOutElsewhere(base);
      if (where != null) throw GitException('nvimos: $base is checked out in $where; merge it there or detach that worktree');
      final (old, commit) = await treeMerge(base, head);
      await _moveBase(base, commit, old, head);
      return MergeOutcome(commit);
    }
    if ((await _out(['status', '--porcelain', '--untracked-files=no'])).isNotEmpty) {
      final (old, commit) = await treeMerge(base, head);
      return forward(base, head, old, commit, how);
    }
    // git merge writes over ignored files without a word: look first, as for a dirty folder.
    final merged = await _run(['merge-tree', '--write-tree', '--name-only', base, head], ok: {0, 1});
    final untracked = await _inTheWay(await _changed('refs/heads/$base', _conflictLines(merged.stdout).first));
    if (untracked.isNotEmpty) {
      throw GitException('nvimos: untracked files in the way of the merge: ${untracked.join(', ')}');
    }
    final r = await _run([...await _ownRerere(root), 'merge', '--no-ff', '-m', "Merge branch '$head' into $base", head],
        ok: {0, 1, 128});
    if (r.exitCode != 0) {
      final files = _lines(await _out(['diff', '--name-only', '--diff-filter=U']));
      final replayed = await _replayed(root);
      await _run(['merge', '--abort'], ok: {0, 128});
      if (files.isNotEmpty) throw GitException('nvimos: merge conflict in ${files.join(', ')} (merge undone)${_replayNote(replayed)}');
      throw GitException('nvimos: git merge: ${r.stderr.trim()}');
    }
    return MergeOutcome(await _out(['rev-parse', 'HEAD']));
  }

  // The worktree other than the main checkout that has [branch] checked out, or null.
  Future<String?> _checkedOutElsewhere(String branch) async {
    String? path;
    for (final line in _lines(await _out(['worktree', 'list', '--porcelain']))) {
      if (line.startsWith('worktree ')) path = line.substring(9);
      if (line == 'branch refs/heads/$branch' && path != null && path.replaceAll('\\', '/').toLowerCase() != root.toLowerCase()) {
        return path;
      }
    }
    return null;
  }

  /// Start the merge of [head] into [base] in its worktree and leave it in progress.
  Future<MergeStart> start(String base, String head) async {
    await _git.preflight('merge', root);
    if (!await _ok(['show-ref', '--verify', '-q', 'refs/heads/$base'])) {
      throw GitException('nvimos: the base must be a local branch: $base');
    }
    final path = pathFor(head);
    await _clearPlaces(head);
    Directory(path).parent.createSync(recursive: true);
    await _run(['worktree', 'add', '--detach', path, base]);
    // rerere records the resolution, so Rebase can make the merge again on a base that moved
    // zdiff3: the conflict shows the base and trims what both sides share
    // autoUpdate off, set here so a user's own config cannot turn it on: a resolution rerere replays
    // stays unmerged in the index, so it can be undone
    final r = await _run([..._rerereRecord, '-c', 'merge.conflictStyle=zdiff3', 'merge', '--no-commit', '--no-ff', head],
        cwd: path, ok: {0, 1, 128});
    // a start shows the conflicts fresh: rerere replayed what an earlier, thrown-away merge resolved
    // (the user said start over), and with every file replayed git exited 1 with nothing unmerged,
    // which read as a failed merge. Forget those (or a later Rebase replays the thrown-away fix) and
    // put git's markers back.
    for (final f in await _replayed(path)) {
      await _run(['rerere', 'forget', '--', f], cwd: path, ok: {0, 1});
      await _run(['checkout', '-m', '--conflict=zdiff3', '--', f], cwd: path, ok: {0, 1});
    }
    final files = await unmerged(path);
    if (r.exitCode != 0 && files.isEmpty) {
      await _removeWorktree(path);
      throw GitException('nvimos: git merge: ${r.stderr.trim().isEmpty ? r.stdout.trim() : r.stderr.trim()}');
    }
    await _record(path, files);
    return MergeStart({'path': path, 'files': files});
  }

  static const _rerere = ['-c', 'rerere.enabled=true', '-c', 'rerere.autoUpdate=true'];

  /// For a merge or rebase that stops at the first conflict and undoes itself (Merge, Rebase), read
  /// the user's own rerere config: on (`rerere.enabled`, or unset with an `rr-cache` folder, as git
  /// decides), rerere fills in fixes it recorded before, and with `rerere.autoUpdate` it also
  /// stages them, so git stops with nothing unmerged and the stop read as an unknown failure (a
  /// review, 2026-12-11). Autoupdate off keeps such files unmerged, so they count as the conflicts
  /// they are, and the message names the ones rerere had a fix for.
  Future<List<String>> _ownRerere(String cwd) async {
    final on = (await _run(['config', '--type=bool', '--get', 'rerere.enabled'], cwd: cwd, ok: {0, 1})).stdout.trim();
    if (on == 'false') return const [];
    if (on != 'true') {
      final cache = await _out(['rev-parse', '--git-common-dir'], cwd: cwd);
      final dir = cache.contains(':') || cache.startsWith('/') ? cache : '$cwd/$cache';
      if (!Directory('$dir/rr-cache').existsSync()) return const [];
    }
    return const ['-c', 'rerere.autoUpdate=false'];
  }

  static String _replayNote(List<String> replayed) => replayed.isEmpty
      ? ''
      : '; your git (rerere) had earlier fixes for ${replayed.join(', ')}: Merge beside shows them to check';
  static const _rerereRecord = ['-c', 'rerere.enabled=true', '-c', 'rerere.autoUpdate=false'];

  /// The files rerere resolved by itself in the merge at [path]: unmerged with both sides in the
  /// index, but no conflict marker in the file. Read from the index and the files, not from git's
  /// message, which is translated and quotes odd paths (Vibe's review, 2026-12-10). A binary file
  /// has no markers either and rerere never resolves one: skipped.
  Future<List<String>> _replayed(String path) async {
    final sides = <String, Set<String>>{};
    for (final line in _lines(await _out(['ls-files', '-u'], cwd: path))) {
      final tab = line.indexOf('\t');
      if (tab < 0) continue;
      sides.putIfAbsent(line.substring(tab + 1), () => {}).add(line.substring(0, tab).split(' ').last);
    }
    return [
      for (final e in sides.entries)
        if (e.value.containsAll(['2', '3']) && !_hasMarkers(File('$path/${e.key}'))) e.key,
    ];
  }

  static bool _hasMarkers(File f) {
    if (!f.existsSync()) return true; // nothing to put markers back into
    final bytes = f.readAsBytesSync();
    if (bytes.contains(0)) return true; // binary
    return const LineSplitter().convert(String.fromCharCodes(bytes)).any(_marker.hasMatch);
  }

  // Throw away what waits for [head] in any of its places, and the branch of a committed one. A
  // folder beside the checkout that is no worktree of this repository is not ours: it stays, and
  // a merge that would go there is refused.
  Future<void> _clearPlaces(String head) async {
    final listed = {
      for (final l in _lines(await _out(['worktree', 'list', '--porcelain'])))
        if (l.startsWith('worktree ')) l.substring(9).replaceAll('\\', '/').toLowerCase(),
    };
    final besidePath = _places(head)[1];
    for (final p in _places(head)) {
      if (p == besidePath && Directory(p).existsSync() && !listed.contains(p.toLowerCase())) {
        if (p == pathFor(head)) throw GitException('nvimos: $p exists and is not a merge worktree; move it away first');
        continue;
      }
      await _removeWorktree(p);
    }
    await _run(['branch', '-D', branchFor(head)], ok: {0, 1});
  }

  Future<List<String>> unmerged(String path) async {
    if (!Directory(path).existsSync()) throw GitException('nvimos: the merge worktree is gone: $path');
    if (!_isLiveWorktree(path)) throw GitException('nvimos: the merge worktree is not readable: $path');
    return _lines(await _out(['diff', '--name-only', '--diff-filter=U'], cwd: path));
  }

  // What [start] left in the merge worktree, one line per path: `C` for a conflicted one (`-` else),
  // the hash of its bytes (`-`: no file) and the path. In the worktree's git dir, so it goes with it.
  Future<File> _recordFile(String path) async => File('${await _out(['rev-parse', '--absolute-git-dir'], cwd: path)}/ops-start');

  Future<Map<String, String>> _hashes(String path, Iterable<String> files) async {
    final there = [for (final f in files) if (FileSystemEntity.isFileSync('$path/$f')) f];
    final sums = there.isEmpty
        ? const <String>[]
        : _lines((await _run(['hash-object', '--no-filters', '--stdin-paths'], cwd: path, stdin: '${there.join('\n')}\n')).stdout);
    return {for (final f in files) f: '-', for (final (i, f) in there.indexed) f: sums[i].trim()};
  }

  Future<void> _record(String path, List<String> conflicted) async {
    final changed = (await _run(['diff', '--name-only', '--no-renames', '-z', 'HEAD'], cwd: path)).stdout;
    final sums = await _hashes(path, {..._names(changed), ...conflicted});
    final text = [for (final e in sums.entries) '${conflicted.contains(e.key) ? 'C' : '-'} ${e.value} ${e.key}\n'];
    (await _recordFile(path)).writeAsStringSync(text.join());
  }

  /// See [RepoBackend.mergeWork].
  Future<List<String>?> work(String path) async {
    final record = await _recordFile(path);
    if (!record.existsSync()) return null;
    final was = <String, (bool, String)>{};
    for (final line in _lines(record.readAsStringSync())) {
      final [mark, sum, ...name] = line.split(' ');
      was[name.join(' ')] = (mark == 'C', sum);
    }
    final status = (await _run(['status', '--porcelain=v1', '-z', '--no-renames', '--untracked-files=all'], cwd: path)).stdout;
    final sums = await _hashes(path, {...was.keys, for (final e in _names(status)) e.substring(3)});
    final unresolved = await unmerged(path);
    bool holds(String f) {
      final w = was[f];
      return w == null || sums[f] != w.$2 || (w.$1 && !unresolved.contains(f));
    }

    return sums.keys.where(holds).toList()..sort();
  }

  List<String> _read(String path, String file) => File('$path/$file').readAsLinesSync();

  static String _bare(String line) => line.replaceFirst(RegExp(r'\r?\n?$'), '');

  /// The conflict hunks of [file] in the worktree at [path], in order.
  List<ConflictHunk> hunks(String path, String file) {
    final out = <ConflictHunk>[];
    List<String>? ours, theirs;
    var side = 0;
    for (final line in _read(path, file)) {
      final b = _bare(line);
      if (b.startsWith('<<<<<<<')) {
        (ours, theirs, side) = (<String>[], <String>[], 1);
      } else if (ours != null && _isBase(b)) {
        side = 0;
      } else if (ours != null && b == '=======') {
        side = 2;
      } else if (ours != null && b.startsWith('>>>>>>>')) {
        out.add(ConflictHunk({'ours': ours, 'theirs': theirs}));
        (ours, theirs, side) = (null, null, 0);
      } else if (ours != null && side != 0) {
        (side == 1 ? ours : theirs!).add(line);
      }
    }
    return out;
  }

  /// Replace conflict hunk [index] (0-based) of [file] with one side, 'ours' or 'theirs'.
  void pick(String path, String file, int index, String side) {
    if (side != 'ours' && side != 'theirs') throw GitException('nvimos: side must be ours or theirs');
    // each line keeps its own ending, and the file its byte order mark
    final bytes = File('$path/$file').readAsBytesSync();
    final bom = bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF;
    final text = utf8.decode(bom ? bytes.sublist(3) : bytes);
    final out = <String>[];
    var n = -1;
    List<String>? raw, ours, theirs;
    var mode = 0;
    for (final line in RegExp(r'[^\n]*\n|[^\n]+$').allMatches(text).map((m) => m[0]!)) {
      final b = _bare(line);
      if (b.startsWith('<<<<<<<')) {
        n++;
        (raw, ours, theirs, mode) = ([line], <String>[], <String>[], 1);
      } else if (raw != null && _isBase(b)) {
        raw.add(line);
        mode = 0;
      } else if (raw != null && b == '=======') {
        raw.add(line);
        mode = 2;
      } else if (raw != null && b.startsWith('>>>>>>>')) {
        raw.add(line);
        out.addAll(n == index ? (side == 'ours' ? ours! : theirs!) : raw);
        (raw, ours, theirs, mode) = (null, null, null, 0);
      } else if (raw != null) {
        raw.add(line);
        if (mode != 0) (mode == 1 ? ours! : theirs!).add(line);
      } else {
        out.add(line);
      }
    }
    if (n < index) throw GitException('nvimos: $file has no conflict hunk ${index + 1}');
    // a hunk whose end marker is missing stays as it was
    out.addAll(raw ?? const []);
    File('$path/$file').writeAsBytesSync([if (bom) ...const [0xEF, 0xBB, 0xBF], ...utf8.encode(out.join())]);
  }

  /// The merge view's texts of [file]: the index stages 1 (base), 2 (ours) and 3 (theirs), empty
  /// where a stage is missing, and the file in the worktree.
  Future<MergeSides> sides(String path, String file) async {
    Future<String> stage(int n) async {
      final r = await _git.run(['show', ':$n:$file'], cwd: path);
      return r.exitCode == 0 ? r.stdout : '';
    }

    final f = File('$path/$file');
    return MergeSides(
      base: await stage(1),
      ours: await stage(2),
      theirs: await stage(3),
      result: f.existsSync() ? f.readAsStringSync() : '',
    );
  }

  /// Write the merge view's result to [file] in the worktree, as it is: the view picks the line
  /// ending from the three sides (`lineEnding`). Converting here too doubled the CR of a CRLF file
  /// (DeepSeek's grade of the merge view trials, 2026-12-10).
  void write(String path, String file, String text) => File('$path/$file').writeAsStringSync(text);

  /// Mark [file] resolved, refused while it has a conflict marker at the start of a line.
  Future<void> add(String path, String file) async {
    final text = _read(path, file);
    for (var i = 0; i < text.length; i++) {
      if (_marker.hasMatch(text[i])) {
        throw GitException('nvimos: $file still has a conflict marker at line ${i + 1} (${text[i].trim()})');
      }
    }
    await _run(['add', '--', file], cwd: path);
  }

  /// Complete the merge in its worktree, then move base (and bring the folder forward when base is
  /// checked out here): [commit] and [into] in one go. A refusal keeps the worktree.
  Future<MergeOutcome> finish(String base, String head, String path, MergeHow how) async {
    await _git.preflight('merge', root);
    await _commit(base, head, path);
    return into(base, head, path, how);
  }

  // Commit the merge in progress at [path] (nothing when it is committed already), after checking
  // that no file is left unresolved or with a conflict marker.
  Future<void> _commit(String base, String head, String path) async {
    if (!await _ok(['rev-parse', '-q', '--verify', 'MERGE_HEAD'], cwd: path)) return;
    final left = await unmerged(path);
    if (left.isNotEmpty) throw GitException('nvimos: still unresolved: ${left.join(', ')}');
    _noMarkers(path, _lines(await _out(['diff', '--cached', '--name-only'], cwd: path)));
    await _run([..._rerere, 'commit', '-q', '-m', "Merge branch '$head' into $base"], cwd: path);
  }

  void _noMarkers(String path, List<String> files) {
    for (final file in files) {
      if (!File('$path/$file').existsSync()) continue;
      final text = _read(path, file);
      for (var i = 0; i < text.length; i++) {
        if (_marker.hasMatch(text[i])) {
          throw GitException('nvimos: $file has a conflict marker at line ${i + 1}; nothing was committed');
        }
      }
    }
  }

  /// Commit the merge in its worktree and put it on the branch [branchFor] head; base does not move,
  /// the worktree stays for testing. A committed merge only gets its branch. Returns the branch.
  Future<String> commit(String base, String head, String path) async {
    await _git.preflight('merge', root);
    await _commit(base, head, path);
    final branch = branchFor(head);
    if (await _out(['branch', '--show-current'], cwd: path) == branch) return branch;
    if (await _ok(['show-ref', '--verify', '-q', 'refs/heads/$branch'])) {
      throw GitException('nvimos: the branch $branch exists already; the merge is committed, on no branch');
    }
    final r = await _git.run(['switch', '-q', '-c', branch], cwd: path);
    if (r.exitCode != 0) {
      final blocked = await _ok(['show-ref', '--verify', '-q', 'refs/heads/merge']);
      throw GitException(
        blocked
            ? 'nvimos: a branch named merge blocks every merge/<branch>; the merge is committed, on no branch'
            : 'nvimos: cannot make the branch $branch: ${r.stderr.trim()}',
      );
    }
    return branch;
  }

  /// Move base to the committed merge at [path] and every commit on top of it, then remove the
  /// worktree and its branch. Only a fast-forward of what was tested: refused when base moved since
  /// the merge started (the error says "base moved during the merge"; [rebaseMerge] helps), and while the
  /// folder has uncommitted changes.
  Future<MergeOutcome> into(String base, String head, String path, MergeHow how) async {
    await _git.preflight('merge', root);
    if (await _ok(['rev-parse', '-q', '--verify', 'MERGE_HEAD'], cwd: path)) {
      throw GitException('nvimos: the merge is not committed yet');
    }
    final dirty = _lines(await _out(['status', '--porcelain', '--untracked-files=no'], cwd: path));
    if (dirty.isNotEmpty) {
      throw GitException('nvimos: uncommitted changes in the merge folder $path: commit them there or undo them');
    }
    final merge = await mergeCommit(base, path);
    if (merge == null) throw GitException('nvimos: $path holds nothing that $base lacks');
    final old = await _out(['rev-parse', '$merge^1'], cwd: path);
    final tip = await _out(['rev-parse', 'HEAD'], cwd: path);
    final now = await _out(['rev-parse', 'refs/heads/$base']);
    if (now != old) throw GitException(await _movedText(base, old, now));
    var result = MergeOutcome(tip);
    if (await _current() == base) {
      result = await forward(base, head, old, tip, how, kept: path);
    } else {
      if (await _checkedOutElsewhere(base) case final where?) {
        throw GitException('nvimos: $base is checked out in $where; merge it there or detach that worktree');
      }
      await _moveBase(base, tip, old, head);
    }
    await _dropMerge(path);
    return result;
  }

  // Why [into] refused: base's new commits, newest first, at most five named.
  Future<String> _movedText(String base, String old, String now) async {
    final news = _lines(await _out(['log', '--format=%h %s', '$old..$now']));
    final named = [...news.take(5), if (news.length > 5) '... ${news.length - 5} more'];
    return 'nvimos: base moved during the merge: $base has ${news.length} new '
        'commit${news.length == 1 ? '' : 's'} since it started, so merging now would not be what '
        'you tested; nothing was saved\n${named.join('\n')}';
  }

  // Remove the merge worktree at [path], and its branch.
  Future<void> _dropMerge(String path, {bool checked = false}) async {
    final branch = (await _worktreePaths())[_worktreeKey(path)] ?? '';
    try {
      await _removeWorktree(path, checked: checked);
    } finally {
      if (branch.isNotEmpty) await _git.run(['branch', '-D', branch], cwd: root);
    }
  }

  /// Make the committed merge at [path] again on base as it is now, then pick the commits that were
  /// on top of it: the resolution comes from what git recorded at the commit (rerere). A conflict
  /// it cannot resolve undoes it all and names the files. Never merges base into the branch.
  /// Returns the new tip, or [RepoBackend.upToDate].
  Future<String> rebaseMerge(String base, String head, String path) async {
    await _git.preflight('rebase', root);
    if (_lines(await _out(['status', '--porcelain', '--untracked-files=no'], cwd: path)).isNotEmpty) {
      throw GitException('nvimos: uncommitted changes in the merge folder $path: commit them there or undo them');
    }
    final merge = await mergeCommit(base, path);
    if (merge == null) throw GitException('nvimos: $path holds nothing that $base lacks');
    final [old, theirs, tip] = _lines(await _out(['rev-parse', '$merge^1', '$merge^2', 'HEAD'], cwd: path));
    final now = await _out(['rev-parse', 'refs/heads/$base']);
    if (now == old) return RepoBackend.upToDate;
    final branch = await _out(['branch', '--show-current'], cwd: path);
    final onTop = _lines(await _out(['rev-list', '--reverse', '--first-parent', '$merge..HEAD'], cwd: path));
    await _run(['checkout', '-q', '--detach', now], cwd: path);
    try {
      await _run([..._rerere, 'merge', '--no-ff', '--no-commit', theirs], cwd: path, ok: {0, 1});
      final left = await unmerged(path);
      if (left.isNotEmpty) {
        throw GitException('nvimos: rebase conflict in ${left.join(', ')}: the new $base conflicts where no '
            'resolution was recorded (rebase undone)');
      }
      _noMarkers(path, _lines(await _out(['diff', '--cached', '--name-only'], cwd: path)));
      if (await _ok(['rev-parse', '-q', '--verify', 'MERGE_HEAD'], cwd: path)) {
        await _run([..._rerere, 'commit', '-q', '-C', merge], cwd: path);
      }
      for (final c in onTop) {
        final r = await _run(['cherry-pick', '--allow-empty', c], cwd: path, ok: {0, 1});
        if (r.exitCode != 0) {
          final files = await unmerged(path);
          throw GitException('nvimos: rebase conflict in ${files.join(', ')}: commit ${c.substring(0, 9)} does not '
              'apply on the new $base (rebase undone)');
        }
      }
    } on GitException {
      await _run(['merge', '--abort'], cwd: path, ok: {0, 128});
      await _run(['cherry-pick', '--abort'], cwd: path, ok: {0, 128});
      await _run(['checkout', '-q', '-f', branch.isEmpty ? tip : branch], cwd: path);
      rethrow;
    }
    if (branch.isNotEmpty) await _run(['checkout', '-q', '-B', branch], cwd: path);
    return _out(['rev-parse', 'HEAD'], cwd: path);
  }

  /// Put the committed merge's work onto [head] (Back into head): fast-forward head to it, pick only
  /// the commits on top of the merge onto head, or replay head's own commits and those onto base.
  /// Head must be where the merge took it from and not checked out anywhere. The picks run as one
  /// `rebase -i` in the merge worktree; a conflict stops there for the conflict view.
  Future<BackStep> back(String base, String head, String path, BackWay way) async {
    await _git.preflight('rebase', root);
    if (await _ok(['rev-parse', '-q', '--verify', 'MERGE_HEAD'], cwd: path)) {
      throw GitException('nvimos: the merge is not committed yet');
    }
    if (_lines(await _out(['status', '--porcelain', '--untracked-files=no'], cwd: path)).isNotEmpty) {
      throw GitException('nvimos: uncommitted changes in the merge folder $path: commit them there or undo them');
    }
    final merge = await mergeCommit(base, path);
    if (merge == null) throw GitException('nvimos: $path holds nothing that $base lacks');
    final [theirs, tip] = _lines(await _out(['rev-parse', '$merge^2', 'HEAD'], cwd: path));
    if (await _out(['rev-parse', '--verify', 'refs/heads/$head']) != theirs) {
      throw GitException('nvimos: $head moved since the merge started; nothing was changed');
    }
    if (await _current() == head) {
      throw GitException('nvimos: $head is checked out here; switch to another branch first');
    }
    if (await _checkedOutElsewhere(head) case final where?) {
      throw GitException('nvimos: $head is checked out in $where; detach that worktree first');
    }
    await (await _gitFile(path, 'ops-back')).writeAsString(theirs);
    if (way == BackWay.fastForward) return _backDone(head, path, tip);
    final fixes = _lines(await _out(['rev-list', '--reverse', '--first-parent', '$merge..HEAD'], cwd: path));
    final own = way == BackWay.fixes
        ? const <String>[]
        : _lines(await _out(['rev-list', '--reverse', '--no-merges', 'refs/heads/$base..$theirs']));
    final start = way == BackWay.fixes ? theirs : await _out(['rev-parse', 'refs/heads/$base']);
    final picks = [...own, ...fixes];
    await _run(['checkout', '-q', '--detach', start], cwd: path);
    if (picks.isEmpty) return _backDone(head, path, start);
    final todo = await _gitFile(path, 'ops-back-todo');
    await todo.writeAsString(picks.map((c) => 'pick $c\n').join());
    final editor = "cp '${todo.path.replaceAll('\\', '/')}'";
    await _run(['-c', 'sequence.editor=$editor', ..._rerere, 'rebase', '-i', start], cwd: path, ok: {0, 1});
    return _backState(head, path);
  }

  /// Go on after the conflicts of the stopped commit are resolved and added.
  Future<BackStep> backContinue(String base, String head, String path) async {
    final left = await unmerged(path);
    if (left.isNotEmpty) throw GitException('nvimos: still unresolved: ${left.join(', ')}');
    _noMarkers(path, _lines(await _out(['diff', '--cached', '--name-only'], cwd: path)));
    await _run(['-c', 'core.editor=true', ..._rerere, 'rebase', '--continue'], cwd: path, ok: {0, 1});
    return _backState(head, path);
  }

  /// Stop Back into head: the worktree goes back to the committed merge on its branch.
  Future<void> backAbort(String head, String path) async {
    await _run(['rebase', '--abort'], cwd: path, ok: {0, 128});
    final branch = branchFor(head);
    if (await _ok(['show-ref', '--verify', '-q', 'refs/heads/$branch'])) {
      await _run(['checkout', '-q', '-f', branch], cwd: path);
    }
  }

  Future<File> _gitFile(String path, String name) async =>
      File('${await _out(['rev-parse', '--absolute-git-dir'], cwd: path)}/$name');

  Future<BackStep> _backState(String head, String path) async {
    final dir = await _out(['rev-parse', '--git-path', 'rebase-merge'], cwd: path);
    final inRebase = Directory(dir.contains(':') || dir.startsWith('/') ? dir : '$path/$dir').existsSync();
    if (inRebase) {
      final files = await unmerged(path);
      if (files.isEmpty) throw GitException('nvimos: the rebase stopped without a conflict; see $path');
      return BackStep.stopped(files);
    }
    return _backDone(head, path, await _out(['rev-parse', 'HEAD'], cwd: path));
  }

  // Move head to [tip], guarded by where it was when Back into head started; then the merge
  // worktree and its branch go.
  Future<BackStep> _backDone(String head, String path, String tip) async {
    final was = (await (await _gitFile(path, 'ops-back')).readAsString()).trim();
    final r = await _git.run(['update-ref', '-m', 'nvimos: back into $head', 'refs/heads/$head', tip, was], cwd: root);
    if (r.exitCode != 0) throw GitException('nvimos: $head moved meanwhile; nothing was saved, the work is in $path');
    await _removeWorktree(path);
    await _run(['branch', '-D', branchFor(head)], ok: {0, 1});
    return BackStep.done(tip);
  }

  /// Throw the merge away: `merge --abort`, remove the worktree and the branch of a committed one.
  Future<void> abort(String path) async {
    final live = _isLiveWorktree(path);
    if (live) {
      await _checkRemovable(canonicalPath(path));
      await _run(['merge', '--abort'], cwd: path, ok: {0, 128});
    }
    await _dropMerge(path, checked: live);
  }

  /// Rebase [head] onto [base] beside the checkout (a worktree of its own); see RepoBackend.
  Future<String> rebase(String base, String head) async {
    await _git.preflight('rebase', root);
    if (await _current() == head) throw GitException('nvimos: $head is checked out here; rebase it with Rebase');
    if (await _checkedOutElsewhere(head) case final where?) {
      throw GitException('nvimos: $head is checked out in $where; rebase it there');
    }
    final old = await _out(['rev-parse', '--verify', 'refs/heads/$head']);
    if (await _out(['rev-list', '--count', '$old..$base']) == '0') return RepoBackend.upToDate;
    final path = '${pathFor(head)}.rebase';
    Directory(path).parent.createSync(recursive: true);
    await _removeWorktree(path);
    await _run(['worktree', 'add', '--detach', path, old]);
    final r = await _run([...await _ownRerere(path), 'rebase', base], cwd: path, ok: {0, 1, 128});
    if (r.exitCode != 0) {
      final files = await unmerged(path);
      final replayed = await _replayed(path);
      await _run(['rebase', '--abort'], cwd: path, ok: {0, 128});
      await _removeWorktree(path);
      if (files.isNotEmpty) throw GitException('nvimos: rebase conflict in ${files.join(', ')} (rebase undone)${_replayNote(replayed)}');
      throw GitException('nvimos: git rebase: ${r.stderr.trim()}');
    }
    final next = await _out(['rev-parse', 'HEAD'], cwd: path);
    await _removeWorktree(path);
    final moved = await _git.run(['update-ref', '-m', 'nvimos: rebase $head onto $base', 'refs/heads/$head', next, old], cwd: root);
    if (moved.exitCode != 0) throw GitException('nvimos: $head moved during the rebase; nothing was saved');
    return next;
  }
}
