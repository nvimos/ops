import 'dart:async';

import 'models.dart';

/// What to do with uncommitted changes to tracked files when switching branches.
enum CheckoutHow {
  /// Stash them first.
  stash,

  /// Throw them away.
  force,
}

/// What a merge does with my uncommitted changes in the files it changes, when base is checked out
/// in the main checkout and the folder is brought forward with it. The names go over the wire.
enum MergeHow {
  /// Nothing happens; the merge is not saved.
  refuse,

  /// Stash them, bring the folder forward, apply the stash on top (kept when it clashes).
  stash,

  /// Throw them away, then bring the folder forward.
  discard,

  /// Move base only; the folder stays where it was.
  behind,
}

/// An event from a backend, in seq order per domain. A resync shows up as reason 'snapshot' with
/// the domain's full snapshot in [data].
class NvimEvent {
  NvimEvent(this.domain, this.reason, this.seq, this.data);
  final String domain, reason;
  final int seq;
  final Map<String, Object?> data;

  @override
  String toString() => 'NvimEvent($domain#$seq $reason)';
}

/// Planning files that changed (a save, a write by another program, a pull), from the backend's
/// file watcher. Paths are relative to the planning folder or absolute, forward slashes; a path may
/// name a folder (moved or deleted as a whole). [all]: the watcher can't say what changed (it failed
/// or restarted, the tracking folder moved), so everything is read again.
class PlanningChange {
  const PlanningChange(this.paths) : all = false;
  const PlanningChange.all() : paths = const {}, all = true;
  final Set<String> paths;
  final bool all;

  @override
  String toString() => all ? 'PlanningChange(all)' : 'PlanningChange($paths)';
}

class StartDirs {
  StartDirs(Map<String, Object?> m) : source = str(m['source']), dirs = asList(m['dirs']).map(str).toList();

  /// 'startdirs' (genja-startdirs) or 'oldfiles' (dirs of recent files).
  final String source;
  final List<String> dirs;
}

/// The repository operations the modes use: git, merges with conflicts, files, jobs, start
/// directories and tracking. Implemented by `NvimBackend` (the relay plugin); a local
/// implementation follows. No editor in here: see [EditorSession].
abstract interface class RepoBackend {
  /// What [rebase] returns when there was nothing to do.
  static const upToDate = 'up-to-date';

  /// Repository hints (`git` domain) and job events (`jobs` domain), in seq order per domain; the
  /// local backend also says what it leaves alone (`notice` domain: `message`, `detail`).
  Stream<NvimEvent> get events;

  /// Completes when the backend is gone (connection closed).
  Future<void> get done;
  Future<void> close();

  // Git ---------------------------------------------------------------------------------------

  /// The local branches only; called on every git change (`StatusStore`), so it stays cheap.
  Future<Branches> branches();

  /// The remotes, their branches and the local branches' upstream tracks (ops-remote-branches).
  /// Read when a picker or History needs it, never on status. Throws on a relay without it; the
  /// caller shows no remote sections ([RemoteBranches.none]).
  Future<RemoteBranches> remoteBranches();

  /// `git fetch --prune` of [remote], or of every remote in parallel; non-interactive, each remote
  /// bounded (30 s), refused per remote by the security preflight. Throws only when every remote
  /// failed, or on a relay without it.
  Future<FetchResult> fetch({String? remote});

  /// Bring the local [branch] up to its upstream when that is a fast-forward (git refuses
  /// otherwise). The checked-out branch updates the folder, guarded by [how] like [checkout].
  /// Returns a note for the user, or null: with [CheckoutHow.stash], edits that clash with what the
  /// fast-forward brought stay in the stash, and the note says so (the fast-forward itself worked).
  Future<String?> fastForward(String branch, {CheckoutHow? how});

  /// The tag names, newest first (a tag named like a branch comes as `tags/<name>`). Throws on a
  /// relay without it; the caller does without.
  Future<List<String>> tags();

  Future<List<Commit>> log(String base, String head);

  /// The local branches already merged into [base]: not [base] itself, nor a branch at its tip.
  Future<Set<String>> merged(String base);

  /// Every worktree of the repository, the main checkout first. An older relay lacks it: the caller
  /// catches and shows none.
  Future<List<Worktree>> worktrees();

  /// The uncommitted changes of the linked worktree at [path] as `git status --porcelain` lines
  /// (staged, unstaged, untracked): work that is on no branch.
  Future<List<String>> worktreeChanges(String path);

  /// Detach HEAD in the linked worktree at [path] (`git checkout --detach` there): its branch is free
  /// to be merged into or checked out elsewhere; the files and uncommitted changes stay. Only a
  /// worktree of this repository.
  Future<void> detachWorktree(String path);

  /// The commits of every local branch that [base] has not, newest first, at most [limit], with
  /// their full messages: one call for all branches (see [BranchCommit]). Throws on a relay
  /// without it; the caller does without.
  Future<List<BranchCommit>> branchMessages(String base, {int limit = 5000});

  /// The History graph: the commits of the local branches and of `origin/main` / `origin/master`
  /// (when there), newest first in topological order, at most [limit] after [skip] (pages).
  /// [since]: git's `--since` (`30.days.ago`; empty: all); [path]: only the commits that touched
  /// it, with their parents rewritten to the nearest such commit; [revs]: these revisions instead
  /// of the branches (`^main`, `PR-a`: what PR-a has that main has not).
  Future<List<GraphCommit>> graph({
    int limit = 500,
    int skip = 0,
    String since = '',
    String path = '',
    List<String> revs = const [],
  });

  /// One commit in full: message, author, committer, parents and its files against the first
  /// parent; [combined] on a merge: what the merge itself did (`git show --cc`). (Not [commit],
  /// which makes one.)
  Future<CommitInfo> commitInfo(String sha, {bool combined = false});
  Future<PrDiff> diff(String base, String head);
  Future<Status> status();
  /// One file's diff: [staged] index vs HEAD, else work tree vs index (an untracked file as all
  /// added). [untracked] is what the caller's status says about the file, so the backend need not
  /// ask git again; null: the backend finds out.
  Future<DiffFile?> diffFile(String path, {required bool staged, bool? untracked});

  /// Every changed tracked file's diff on one side in one go, as [diffFile] would give each
  /// (untracked and unmerged files are not in it); null when the backend cannot (an older relay).
  Future<List<DiffFile>?> diffAll({required bool staged});
  Future<void> stage(String path);
  Future<void> unstage(String path);
  Future<void> discard(String path);
  Future<void> stageHunk(String path, Hunk h);
  Future<void> unstageHunk(String path, Hunk h);
  Future<void> discardHunk(String path, Hunk h);

  /// Switch branches. With changes in the way, [how] says what to do with them (see [CheckoutHow]).
  Future<void> checkout(String branch, {CheckoutHow? how});

  /// The untracked files, ignored ones too, that a forced checkout of [ref] would write over or
  /// remove; null when the backend cannot tell (an older relay).
  Future<List<String>?> checkoutOverwrites(String ref);

  /// Make the local branch [name] at [remoteRef] (`origin/fix-login`), tracking it, and switch to
  /// it (`git switch --track`); [how] as in [checkout]. Throws on a relay without it
  /// ([RelayLacks]); the caller says so.
  Future<void> checkoutTracking(String remoteRef, String name, {CheckoutHow? how});

  /// Merge [head] into the local branch [base] with a merge commit. With base checked out here and
  /// changes in the folder, it is merged beside them and the folder brought forward; [how] says
  /// what happens to my changes in the files the merge changes (see [MergeHow]).
  Future<MergeOutcome> merge(String base, String head, {MergeHow how = MergeHow.refuse});

  /// Rebase the local branch [head] onto [base]; returns the new HEAD's sha, or [upToDate] when
  /// there was nothing to do.
  Future<String> rebase(String base, String head);

  /// The untracked files, ignored ones too, where [rebase] writes or removes a file: [base]'s,
  /// those of every commit it replays, and [head]'s where it is checked out first. Empty when
  /// there is nothing to rebase; null when the backend cannot tell (an older relay).
  Future<List<String>?> rebaseOverwrites(String base, String head);

  /// Rebase [head] onto [base] without checking it out (a worktree of its own), for a merge whose
  /// base moved meanwhile; returns the new head's sha, or [upToDate].
  Future<String> mergeRebase(String base, String head);
  Future<String> commit(String message);

  /// What merging [head] into [base] would run into in the main checkout; with [path], the merge
  /// waiting in that merge worktree.
  Future<MergeCheck> mergeCheck(String base, String head, [String? path]);

  /// Show an editor buffer in a new tab (the unsaved buffer a merge refused on).
  Future<void> openBufferInTab(int buf);

  /// Merges with conflicts, finished in a worktree of their own. Indexes are 0-based here.
  Future<List<String>> mergePreflight(String base, String head);
  Future<MergeStart> mergeStart(String base, String head);

  /// The merge waiting where [mergeStart] would start one, which it deletes; null when none does.
  Future<MergeWaiting?> mergeWaiting(String base, String head);

  /// The files of the merge at [path] that were resolved or changed since it was started: what
  /// throwing it away loses. Null when that cannot be told (an older relay, or a merge it started).
  Future<List<String>?> mergeWork(String path);
  Future<List<String>> mergeUnmerged(String path);
  Future<List<ConflictHunk>> mergeHunks(String path, String file);
  Future<void> mergePick(String path, String file, int index, String side);
  Future<void> mergeAdd(String path, String file);

  /// The base, ours, theirs and result texts of [file] in the merge worktree at [path] (the merge
  /// view's panes).
  Future<MergeSides> mergeSides(String path, String file);

  /// Write the merge view's result to [file] in the merge worktree at [path].
  Future<void> mergeWrite(String path, String file, String text);
  Future<MergeOutcome> mergeFinish(String base, String head, String path, {MergeHow how = MergeHow.refuse});

  /// Commit the merge at [path] on the branch `merge/<head>` and keep its worktree for testing; base
  /// does not move. Returns the branch.
  Future<String> mergeCommit(String base, String head, String path);

  /// Fast-forward base to the committed merge at [path] and the commits on top of it, then remove
  /// the worktree and its branch; refused when base moved since the merge started.
  Future<MergeOutcome> mergeInto(String base, String head, String path, {MergeHow how = MergeHow.refuse});

  /// Make the committed merge at [path] again on base as it is now, with its recorded resolution,
  /// and pick the commits on top; a conflict undoes it. Returns the new tip, or [upToDate].
  Future<String> mergeRebaseCommitted(String base, String head, String path);

  /// Put the committed merge's work onto head the [way] picked; head must not have moved or be
  /// checked out. Done: head moved, the worktree and its branch are gone. Stopped: a commit
  /// conflicts, resolve it in the worktree, then [mergeBackContinue].
  Future<BackStep> mergeBack(String base, String head, String path, BackWay way);
  Future<BackStep> mergeBackContinue(String base, String head, String path);

  /// Stop Back into head: the worktree goes back to the committed merge, head is untouched.
  Future<void> mergeBackAbort(String head, String path);
  Future<void> mergeAbort(String path);

  // Files (Tasks mode) ------------------------------------------------------------------------

  Future<List<FileEntry>> listFiles(List<String> dirs);
  Future<List<FileText>> readFiles(List<String> paths);

  /// The planning files that change, as the backend's watcher sees them (see [PlanningChange]):
  /// the Tasks mode reads only those again. Broadcast; the watch starts with the first listener.
  Stream<PlanningChange> get planningChanges;
  Future<void> setLines(String path, List<LineEdit> edits);
  Future<void> move(String from, String to);
  Future<void> create(String path, List<String> lines);

  /// True when a file or a directory is at [path] (relative to the planning folder).
  Future<bool> pathExists(String path);

  /// The file's exact bytes, or null when it is missing. Not a re-serialized copy of its lines.
  Future<List<int>?> readBytes(String path);

  /// Write [bytes] as they are, creating parent directories. A loaded buffer with no unsaved
  /// changes is reloaded; one with unsaved changes is refused, and nothing is written.
  Future<void> writeBytes(String path, List<int> bytes);

  /// Remove the file. Missing is fine. A loaded unmodified buffer is wiped; unsaved changes are
  /// refused and the file stays.
  Future<void> deleteFile(String path);

  // Ignore files ------------------------------------------------------------------------------

  /// The first load of the Ignore panes: the tracked `.gitignore` files, plus the project
  /// `.gitignore` when it exists even untracked (project first, then path order), and the text of
  /// [selected] (else the project file, else the first). A [selected] file not in the list is
  /// added. Reads only that one file, and never asks git which rule ignores a path.
  Future<IgnoreSnapshot> loadIgnorePanes({IgnoreFileRef? selected});

  /// The nested `.gitignore` files that are not tracked yet, after the first load: the second,
  /// slower discovery step. The project file is not here (the first load already returned it).
  Future<List<IgnoreFileRef>> untrackedIgnoreFiles();

  /// A file's text, exactly as on disk; empty when it does not exist.
  Future<String> readIgnoreFile(IgnoreFileRef file);

  /// Append [patterns] to the file's `# Purrage` section with one read and one write. The answer
  /// is aligned with [patterns]: a rule already in the file, or earlier in the same list, is a
  /// [IgnoreAppend.duplicate].
  Future<List<IgnoreAppend>> appendIgnoreLines(IgnoreFileRef file, List<String> patterns);

  /// Replace line [number] (1-based) with [replacement], or remove it when that is null. False,
  /// and nothing written, when the line is no longer [expected].
  Future<bool> replaceIgnoreLine(IgnoreFileRef file, int number, String expected, String? replacement);

  /// Insert [text] as line [number] (1-based), keeping the file's line endings and its final
  /// newline. Refuses a number outside `1..lineCount+1`.
  Future<void> insertIgnoreLine(IgnoreFileRef file, int number, String text);

  /// Create the file with the `# Purrage` section when it is not there; nothing when it is.
  Future<void> createIgnoreFile(IgnoreFileRef file);

  // Jobs --------------------------------------------------------------------------------------

  /// Start claude / openspec / backlog without blocking; returns the job id. Its end comes as a
  /// `jobs` `finished` event.
  Future<int> startJob(String cmd, List<String> args, {String? stdin, String? label});
  Future<void> cancelJob(int id);
  Future<CliResult> cli(String cmd, List<String> args);

  // Directories and tracking -------------------------------------------------------------------

  /// The start dirs to pick from: genja-startdirs' frecency order, else the dirs of recent files.
  Future<StartDirs> dirs();

  /// Make [path] the working directory; returns the new one. The git domain follows with a new
  /// snapshot.
  Future<String> cd(String path);

  /// Where the repo's planning lives: the repo root, or the folder its `.nvimos` names.
  Future<Tracking> tracking();

  /// Where the backend plugin lives, to start another Neovim with it; null when there is none.
  Future<String?> pluginRoot();
}

/// The editor the repository belongs to, when there is one. A session without an editor holds
/// null, so a mode cannot call [open] or [show] without checking.
abstract interface class EditorSession {
  /// The live cursor (`windows` domain).
  Stream<Cursor> get cursors;

  /// Edit a working-tree file (relative to the repo root) at a 1-based line.
  Future<void> open(String path, int line);

  /// Show a file as it is on [rev] in a read-only buffer, at a 1-based line.
  Future<void> show(String rev, String path, int line);

  /// The lines of buffer [buf].
  Future<List<String>> getText(int buf);
}
