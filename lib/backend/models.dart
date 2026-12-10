// Typed views of what the backend plugin returns. Constructors take the decoded msgpack maps.

Map<String, Object?> asMap(Object? v) => v is Map ? v.cast<String, Object?>() : const {};
List<Object?> asList(Object? v) => v is List ? v.cast<Object?>() : const [];
String str(Object? v) => v is String ? v : (v == null ? '' : '$v');
int intOr(Object? v, [int d = 0]) => v is int ? v : (v is double ? v.toInt() : d);

class Branch {
  Branch(Map<String, Object?> m)
    : name = str(m['name']),
      sha = str(m['sha']),
      upstream = str(m['upstream']),
      current = m['current'] == true,
      date = DateTime.fromMillisecondsSinceEpoch(intOr(m['date']) * 1000),
      subject = str(m['subject']);
  final String name, sha, upstream, subject;
  final bool current;
  final DateTime date;
}

class Branches {
  Branches(Map<String, Object?> m)
    : current = m['current'] is String ? m['current'] as String : null,
      list = asList(m['branches']).map((e) => Branch(asMap(e))).toList();
  final String? current;
  final List<Branch> list;
}

/// A worktree of the repository: its folder, the branch it has checked out (null when HEAD is
/// detached or the worktree is bare), HEAD's short hash, and whether it is the main checkout.
class Worktree {
  const Worktree({required this.path, this.branch, this.head = '', this.isMain = false});
  Worktree.from(Map<String, Object?> m)
    : path = str(m['path']),
      branch = m['branch'] is String && (m['branch'] as String).isNotEmpty ? m['branch'] as String : null,
      head = str(m['head']),
      isMain = m['main'] == true;

  final String path, head;
  final String? branch;
  final bool isMain;
}

/// A remote of the repository (ops-remote-branches).
class Remote {
  Remote(Map<String, Object?> m) : name = str(m['name']), url = str(m['url']);
  final String name, url;
}

/// A branch under `refs/remotes/<remote>/` (ops-remote-branches). [name] is the whole path under
/// that prefix (`mac-run/main` stays nested); [full] is how lists show it (`m1/mac-run/main`).
class RemoteBranch {
  RemoteBranch(Map<String, Object?> m)
    : remote = str(m['remote']),
      name = str(m['name']),
      sha = str(m['sha']),
      date = DateTime.fromMillisecondsSinceEpoch(intOr(m['date']) * 1000),
      subject = str(m['subject']);
  final String remote, name, sha, subject;
  final DateTime date;

  String get full => '$remote/$name';

  /// The ref git gets, so a local branch named like a remote one stays apart.
  String get ref => 'refs/remotes/$remote/$name';
}

/// How far a local branch is from its upstream, from `%(upstream:track)`: `""`, `[ahead 2]`,
/// `[behind 1]`, `[ahead 2, behind 1]` or `[gone]`. Not the Tasks "ahead of the default branch".
class Track {
  const Track({this.ahead = 0, this.behind = 0, this.gone = false});

  factory Track.parse(String text) {
    final t = text.trim();
    if (t == '[gone]') return const Track(gone: true);
    int count(String word) => int.tryParse(RegExp('$word (\\d+)').firstMatch(t)?.group(1) ?? '') ?? 0;
    return Track(ahead: count('ahead'), behind: count('behind'));
  }

  final int ahead, behind;

  /// The upstream was pruned.
  final bool gone;

  /// Behind its upstream with nothing of its own: a fast-forward brings it up to date.
  bool get canFastForward => !gone && behind > 0 && ahead == 0;
}

/// The remotes, their branches, and each local branch's upstream with its [Track]
/// (`RepoBackend.remoteBranches`, ops-remote-branches). Local branches stay in [Branches].
class RemoteBranches {
  RemoteBranches(Map<String, Object?> m)
    : remotes = asList(m['remotes']).map((e) => Remote(asMap(e))).toList(),
      branches = asList(m['branches']).map((e) => RemoteBranch(asMap(e))).toList(),
      upstream = asMap(m['upstream']).map((k, v) => MapEntry(k, str(v))),
      track = asMap(m['track']).map((k, v) => MapEntry(k, Track.parse(str(v))));

  /// No remotes (also what an older relay without the call amounts to).
  RemoteBranches.none() : remotes = const [], branches = const [], upstream = const {}, track = const {};

  final List<Remote> remotes;
  final List<RemoteBranch> branches;

  /// Local branch name → its upstream as shown (`origin/main`); only branches that have one.
  final Map<String, String> upstream;

  /// Local branch name → how far it is from its upstream; only branches that have one.
  final Map<String, Track> track;

  /// The fast-forward [branch] can take: behind its upstream with nothing of its own; else null.
  FastForwardOffer? offerFor(String branch) {
    final t = track[branch], up = upstream[branch];
    if (t == null || up == null || !t.canFastForward) return null;
    final sha = branches.where((r) => r.full == up).firstOrNull?.sha ?? '';
    return FastForwardOffer(branch: branch, upstream: up, behind: t.behind, sha: sha);
  }
}

/// A fast-forward bar's content (Changes and Pull request): [branch] is [behind] commits behind
/// [upstream], whose tip is [sha] (what a closed bar remembers: it returns when the tip moves).
class FastForwardOffer {
  const FastForwardOffer({required this.branch, required this.upstream, required this.behind, required this.sha});

  final String branch, upstream, sha;
  final int behind;

  @override
  bool operator ==(Object other) =>
      other is FastForwardOffer &&
      other.branch == branch &&
      other.upstream == upstream &&
      other.behind == behind &&
      other.sha == sha;

  @override
  int get hashCode => Object.hash(branch, upstream, behind, sha);
}

/// What a fetch did (`RepoBackend.fetch`, ops-remote-branches): the remotes that failed, with why
/// (unreachable, timed out, refused by the preflight naming the key), and whether any ref moved.
class FetchResult {
  FetchResult(Map<String, Object?> m)
    : failed = asMap(m['failed']).map((k, v) => MapEntry(k, str(v))),
      moved = m['moved'] == true;
  final Map<String, String> failed;
  final bool moved;
}

/// A merge started in its worktree: where it is, and the files it conflicts on (empty: clean).
class MergeStart {
  MergeStart(Map<String, Object?> m)
    : path = str(m['path']),
      files = asList(m['files']).map(str).toList();

  final String path;
  final List<String> files;
}

/// A buffer with unsaved changes on a file a merge changes: the merge refuses while it is there.
class UnsavedBuffer {
  const UnsavedBuffer(this.path, this.buf);
  UnsavedBuffer.from(Map<String, Object?> m) : path = str(m['path']), buf = intOr(m['buf']);

  final String path;
  final int buf;
}

/// What a merge would run into in the main checkout (`nvimos.merge.check`), read before it runs:
/// whether base is checked out here (only then does the folder move), the merged files with
/// uncommitted changes, and the unsaved buffers on them.
class MergeCheck {
  const MergeCheck({this.here = false, this.files = const [], this.unsaved = const []});
  MergeCheck.from(Map<String, Object?> m)
    : here = m['here'] == true,
      files = asList(m['files']).map(str).toList(),
      unsaved = asList(m['unsaved']).map((e) => UnsavedBuffer.from(asMap(e))).toList();

  final bool here;
  final List<String> files;
  final List<UnsavedBuffer> unsaved;
}

/// What a merge did in the main checkout: the merge commit, what happened to a stash of my edits
/// ('dropped', 'kept' when they clashed and the files got markers, null when none was made), and
/// whether only base moved and the folder stayed behind.
class MergeOutcome {
  const MergeOutcome(this.commit, {this.stash, this.behind = false});

  /// A relay result: a map, or a bare sha from a relay without the choices.
  factory MergeOutcome.from(Object? v) {
    if (v is! Map) return MergeOutcome(str(v));
    final m = asMap(v);
    return MergeOutcome(str(m['commit']), stash: m['stash'] is String ? m['stash'] as String : null, behind: m['behind'] == true);
  }

  final String commit;
  final String? stash;
  final bool behind;
}

/// A merge that waits in a head's folder, which starting the merge again would delete: the folder,
/// its conflicted files, those still unresolved, and whether it is of the commits base and head have
/// now. [unknown]: a relay too old to say whether there is one. A [committed] merge is on [branch]
/// (`merge/<head>`; empty: on no branch) with [onTop] commits after the merge commit.
class MergeWaiting {
  const MergeWaiting({
    this.path = '',
    this.files = const [],
    this.unresolved = const [],
    this.canGoOn = false,
    this.committed = false,
    this.branch = '',
    this.onTop = 0,
  });
  const MergeWaiting.unknown() : this();
  MergeWaiting.from(Map<String, Object?> m)
    : path = str(m['path']),
      files = asList(m['files']).map(str).toList(),
      unresolved = asList(m['unresolved']).map(str).toList(),
      canGoOn = m['can_go_on'] == true,
      committed = m['committed'] == true,
      branch = m['branch'] is String ? m['branch'] as String : '',
      onTop = intOr(m['on_top']);

  final String path;
  final List<String> files, unresolved;
  final bool canGoOn, committed;
  final String branch;
  final int onTop;

  bool get unknown => path.isEmpty;
  List<String> get resolved => [for (final f in files) if (!unresolved.contains(f)) f];

  /// Whether [asked] describes what is here now: then it may be thrown away.
  bool isStill(MergeWaiting? asked) =>
      asked != null && asked.path == path && '${asked.files} ${asked.unresolved}' == '$files $unresolved';
}

/// How Back into head puts a committed merge's work onto head (OpenSpec `ops-merge-finish-split`).
enum BackWay {
  /// Head's own commits and the fixes replayed onto base; conflicts per commit. The default.
  rebase,

  /// Head moves to the merge branch: its history then has base's work in it.
  fastForward,

  /// Only the commits on top of the merge are picked onto head; the resolution stays behind.
  fixes,
}

/// Where Back into head is: [done] with head at [tip], or stopped on a commit whose [files] conflict.
class BackStep {
  const BackStep.done(this.tip) : files = const [];
  const BackStep.stopped(this.files) : tip = '';

  final String tip;
  final List<String> files;
  bool get done => files.isEmpty;
}

/// One conflict hunk of a file: the lines of each side, between the markers.
class ConflictHunk {
  ConflictHunk(Map<String, Object?> m)
    : ours = asList(m['ours']).map(str).toList(),
      theirs = asList(m['theirs']).map(str).toList();

  final List<String> ours, theirs;
}

/// The texts of one conflicted file: the common ancestor (index stage 1), ours (stage 2, the base
/// branch), theirs (stage 3, head) and the result in the merge worktree. A missing stage is empty
/// (a file one side added).
class MergeSides {
  const MergeSides({this.base = '', this.ours = '', this.theirs = '', this.result = ''});

  final String base, ours, theirs, result;
}

class Commit {
  Commit(Map<String, Object?> m)
    : sha = str(m['sha']),
      short = str(m['short']),
      author = str(m['author']),
      date = DateTime.fromMillisecondsSinceEpoch(intOr(m['date']) * 1000),
      subject = str(m['subject']),
      message = str(m['message']);
  final String sha, short, author, subject;
  final DateTime date;

  /// The full message, subject included; empty from a relay that sends only the subject.
  final String message;
}

/// A commit some local branch has and the default branch has not, with its full message: what
/// the branches' commit marks are read from. [branches]: the local branches whose tip it is.
class BranchCommit {
  BranchCommit(Map<String, Object?> m)
    : sha = str(m['sha']),
      parents = asList(m['parents']).map(str).where((p) => p.isNotEmpty).toList(),
      branches = asList(m['branches']).map(str).where((b) => b.isNotEmpty).toList(),
      message = str(m['message']);
  final String sha, message;
  final List<String> parents, branches;
}

enum LineKind { context, add, del }

class DiffLine {
  DiffLine(Map<String, Object?> m)
    : kind = switch (m['kind']) {
        'add' => LineKind.add,
        'del' => LineKind.del,
        _ => LineKind.context,
      },
      text = str(m['text']),
      oldLine = m['old'] is int ? m['old'] as int : null,
      newLine = m['new'] is int ? m['new'] as int : null,
      noEol = m['no_eol'] == true;
  final LineKind kind;
  final String text;
  final int? oldLine, newLine;
  final bool noEol;
}

class Hunk {
  Hunk(Map<String, Object?> m)
    : header = str(m['header']),
      oldStart = intOr(m['old_start']),
      oldCount = intOr(m['old_count']),
      newStart = intOr(m['new_start']),
      newCount = intOr(m['new_count']),
      section = str(m['section']),
      lines = asList(m['lines']).map((e) => DiffLine(asMap(e))).toList();
  final String header, section;
  final int oldStart, oldCount, newStart, newCount;
  final List<DiffLine> lines;

  Map<String, Object?> get ref => {'old_start': oldStart, 'new_start': newStart};

  /// [ref] with the lines as they were shown, for an action that must take those and no others.
  Map<String, Object?> get shownRef => {
    ...ref,
    'lines': [for (final l in lines) {'kind': l.kind.name, 'text': l.text, if (l.noEol) 'no_eol': true}],
  };

  /// The first changed line's number in the new file (or the old one for pure deletions).
  int get firstChangedLine {
    for (final l in lines) {
      if (l.kind == LineKind.add) return l.newLine ?? newStart;
      if (l.kind == LineKind.del) return l.oldLine ?? oldStart;
    }
    return newStart;
  }
}

class DiffFile {
  DiffFile(Map<String, Object?> m)
    : path = str(m['path']),
      oldPath = str(m['old_path']),
      status = str(m['status']),
      binary = m['binary'] == true,
      additions = intOr(m['additions']),
      deletions = intOr(m['deletions']),
      hunks = asList(m['hunks']).map((e) => Hunk(asMap(e))).toList();
  final String path, oldPath, status;
  final bool binary;
  final int additions, deletions;
  final List<Hunk> hunks;
}

class PrDiff {
  PrDiff(Map<String, Object?> m)
    : base = str(m['base']),
      head = str(m['head']),
      mergeBase = str(m['merge_base']),
      files = asList(m['files']).map((e) => DiffFile(asMap(e))).toList();
  final String base, head, mergeBase;
  final List<DiffFile> files;
}

/// A commit of the History graph: its parents (first parent first) and git's decorations at it
/// (`main`, `origin/main`, `tag: v1`).
class GraphCommit {
  GraphCommit(Map<String, Object?> m)
    : sha = str(m['sha']),
      parents = asList(m['parents']).map(str).where((p) => p.isNotEmpty).toList(),
      author = str(m['author']),
      date = DateTime.fromMillisecondsSinceEpoch(intOr(m['date']) * 1000),
      subject = str(m['subject']),
      refs = asList(m['refs']).map(str).where((r) => r.isNotEmpty).toList(),
      committed = intOr(m['cdate'], intOr(m['date'])),
      isMerge = m['merge'] is bool
          ? m['merge'] as bool
          : asList(m['parents']).map(str).where((p) => p.isNotEmpty).length > 1;
  final String sha, author, subject;
  final List<String> parents, refs;
  final DateTime date;

  /// Whether git has more than one parent for it. Not the same as [parents], which a path-limited
  /// log rewrites; a backend that doesn't say (an older relay, a log without a path) is counted.
  final bool isMerge;

  /// The committer date (unix seconds): the order of commits merged from two loads.
  final int committed;

  String get short => shortSha(sha);
}

/// The first 7 characters of a hash, as git abbreviates it.
String shortSha(String sha) => sha.length > 7 ? sha.substring(0, 7) : sha;

/// One commit in full, for the History detail: [files] against the first parent (what a merge
/// brought in), or the empty tree for a root commit.
class CommitInfo {
  CommitInfo(Map<String, Object?> m)
    : sha = str(m['sha']),
      parents = asList(m['parents']).map(str).where((p) => p.isNotEmpty).toList(),
      author = str(m['author']),
      email = str(m['email']),
      date = DateTime.fromMillisecondsSinceEpoch(intOr(m['date']) * 1000),
      committer = str(m['committer']),
      committerDate = DateTime.fromMillisecondsSinceEpoch(intOr(m['committer_date']) * 1000),
      message = str(m['message']),
      combined = m['combined'] == true,
      files = asList(m['files']).map((e) => DiffFile(asMap(e))).toList();

  /// The same commit with other [files] (a combined diff parsed on this side).
  CommitInfo.withFiles(CommitInfo o, this.files, {required this.combined})
    : sha = o.sha,
      parents = o.parents,
      author = o.author,
      email = o.email,
      date = o.date,
      committer = o.committer,
      committerDate = o.committerDate,
      message = o.message;

  final String sha, author, email, committer, message;
  final List<String> parents;
  final DateTime date, committerDate;
  final List<DiffFile> files;

  /// [files] are the combined diff of a merge (what it did), not everything against the first parent.
  final bool combined;

  bool get isMerge => parents.length > 1;
}

class StatusFile {
  StatusFile(Map<String, Object?> m)
    : path = str(m['path']),
      orig = m['orig'] is String ? m['orig'] as String : null,
      index = str(m['index']),
      worktree = str(m['worktree']),
      staged = m['staged'] == true,
      unstaged = m['unstaged'] == true,
      untracked = m['untracked'] == true,
      conflicted = m['conflicted'] == true;

  StatusFile._(this.path, this.orig, this.index, this.worktree, this.staged, this.unstaged, this.untracked, this.conflicted);

  final String path, index, worktree;
  final String? orig;
  final bool staged, unstaged, untracked, conflicted;

  /// The same file staged or unstaged as a whole, as git status would show it (a guess the next
  /// status replaces).
  StatusFile moved({required bool toStaged}) {
    if (toStaged) {
      final kind = untracked ? 'A' : (worktree.trim().isEmpty ? index : worktree);
      return StatusFile._(path, orig, kind, ' ', true, false, false, false);
    }
    final added = index == 'A';
    final kind = unstaged ? worktree : (added ? '?' : index);
    return StatusFile._(path, orig, ' ', kind, false, !added, added, false);
  }
}

class Status {
  Status(Map<String, Object?> m)
    : branch = m['branch'] is String ? m['branch'] as String : null,
      files = asList(m['files']).map((e) => StatusFile(asMap(e))).toList();

  Status._(this.branch, this.files);

  Status withFiles(List<StatusFile> files) => Status._(branch, files);

  final String? branch;
  final List<StatusFile> files;
}

/// Neovim's current window, from the windows domain.
class Cursor {
  Cursor(Map<String, Object?> m)
    : win = intOr(m['win']),
      buf = intOr(m['buf']),
      name = str(m['name']),
      row = intOr(asList(m['cursor']).elementAtOrNull(0), 1),
      col = intOr(asList(m['cursor']).elementAtOrNull(1));
  final int win, buf, row, col;
  final String name;
}

class RepoInfo {
  RepoInfo(Map<String, Object?> m)
    : cwd = str(m['cwd']),
      root = m['root'] is String ? m['root'] as String : null,
      head = m['head'] is String && m['detached'] is! String ? m['head'] as String : null,
      detached = m['detached'] is String ? m['detached'] as String : null;
  final String cwd;

  /// [head]: the checked-out branch, null on a detached HEAD; [detached]: then the short sha
  /// HEAD is at (null when the backend doesn't say: an older relay sends that sha as [head]).
  final String? root, head, detached;
}

class FileText {
  FileText(Map<String, Object?> m)
    : path = str(m['path']),
      exists = m['exists'] == true,
      buffer = m['buffer'] == true,
      lines = asList(m['lines']).map(str).toList(),
      mtime = m['mtime'] is int ? DateTime.fromMillisecondsSinceEpoch((m['mtime'] as int) * 1000) : null;
  final String path;
  final bool exists, buffer;
  final List<String> lines;

  /// When the file was last written, in whole seconds as [FileEntry.mtime]; null when the backend
  /// doesn't say (the relay).
  final DateTime? mtime;
}

class FileEntry {
  FileEntry(Map<String, Object?> m)
    : path = str(m['path']),
      size = intOr(m['size']),
      mtime = DateTime.fromMillisecondsSinceEpoch(intOr(m['mtime']) * 1000);
  final String path;
  final int size;
  final DateTime mtime;
}

class CliResult {
  CliResult(Map<String, Object?> m) : code = intOr(m['code'], -1), stdout = str(m['stdout']), stderr = str(m['stderr']);
  final int code;
  final String stdout, stderr;
}

/// One edit for files.set_lines: replace [first, last) (zero-based) with [lines].
class LineEdit {
  LineEdit(this.first, this.last, this.lines, {this.expect});
  final int first, last;
  final List<String> lines;
  final List<String>? expect;

  Map<String, Object?> toMap() => {'first': first, 'last': last, 'lines': lines, if (expect != null) 'expect': expect};
}

/// A command started with the backend's jobs.start.
class Job {
  Job(Map<String, Object?> m)
    : id = intOr(m['id']),
      label = str(m['label']),
      running = m['running'] == true,
      code = m['code'] is int ? m['code'] as int : null,
      stdout = str(m['stdout']),
      stderr = str(m['stderr']);
  final int id;
  final String label, stdout, stderr;
  final bool running;
  final int? code;
}

/// What appending a rule did.
enum IgnoreAppend { added, duplicate }

/// One ignore file the backend can read and write.
///
/// A [gitignore] is named by its repo-relative path with forward slashes; [exclude] is the
/// repository's own `.git/info/exclude`, which the backend resolves (it is not under the work
/// tree, and a worktree or submodule puts it elsewhere). Never a local absolute path: the backend
/// may be another machine's Neovim.
class IgnoreFileRef {
  const IgnoreFileRef.gitignore(this.path) : exclude = false;
  const IgnoreFileRef.exclude() : path = '', exclude = true;

  /// Repo-relative, forward slashes; empty for the exclude file.
  final String path;

  /// This is the `.git/info/exclude` target instead of a `.gitignore` file.
  final bool exclude;

  factory IgnoreFileRef.fromMap(Map<String, Object?> m) =>
      m['exclude'] == true ? const IgnoreFileRef.exclude() : IgnoreFileRef.gitignore(str(m['path']));

  Map<String, Object?> toMap() => exclude ? const {'exclude': true} : {'path': path, 'exclude': false};

  @override
  bool operator ==(Object other) =>
      other is IgnoreFileRef && other.exclude == exclude && (exclude || other.path == path);

  @override
  int get hashCode => exclude ? -1 : path.hashCode;

  @override
  String toString() => exclude ? 'IgnoreFileRef.exclude()' : 'IgnoreFileRef.gitignore($path)';
}

/// The ignore panes' first load: every `.gitignore` name, the selected file, and its text.
///
/// [files] is the tracked `.gitignore` files plus the project `.gitignore` when it exists, project
/// first then path order. [selected] is the file asked for, else the project file, else the first;
/// [text] is that file's content. Both are null when the project has no `.gitignore` at all.
class IgnoreSnapshot {
  const IgnoreSnapshot({required this.files, this.selected, this.text});

  final List<IgnoreFileRef> files;
  final IgnoreFileRef? selected;
  final String? text;
}

/// The planning folder of the repo (tracking.lua): the repo root, or the folder `.nvimos` names,
/// and this repo's project name there (for the project filter).
class Tracking {
  Tracking(Map<String, Object?> m)
    : root = str(m['root']),
      repoRoot = str(m['repo_root']),
      project = m['project'] is String ? m['project'] as String : null,
      file = m['file'] is String ? m['file'] as String : null,
      missing = m['missing'] is String ? m['missing'] as String : null;

  final String root, repoRoot;
  final String? project, file, missing;

  /// The planning folder is outside the repo (shared by several repos, maybe).
  bool get elsewhere => root.toLowerCase() != repoRoot.toLowerCase();

  /// The folder's last path part, for the header.
  String get name => root.split('/').where((p) => p.isNotEmpty).lastOrNull ?? root;
}
