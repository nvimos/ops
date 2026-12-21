import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../backend/backend.dart';
import '../backend/models.dart';
import '../backend/repo_backend.dart';
import '../local/editors.dart';
import '../local/external_editor.dart';
import '../local/local_backend.dart';
import '../local/repo_watcher.dart' show RepoWatcher;
import '../local/terminals.dart';
import '../rpc/client.dart';
import 'action_queue.dart';
import 'commit_draft.dart';
import 'diff_prefs.dart';
import 'merge_conflict.dart';
import 'notices.dart';
import 'loopback.dart';
import 'nvim_launcher.dart';
import 'prefs.dart';
import 'status_store.dart';
import 'pointer_size.dart';

export 'diff_prefs.dart';
export 'loopback.dart';

enum Conn { disconnected, connecting, connected }

/// The connection to Neovim and the live editor state every view shares.
class Session extends ChangeNotifier {
  // ignore: prefer_initializing_formals
  /// [prefs]: where view choices are kept; the app passes the state file's (`Prefs.load()`), tests
  /// keep them in memory.
  Session({this._port = 6666, Prefs? prefs, PointerSize? pointerSize})
      : _prefs = prefs ?? Prefs.memory(),
        pointerSize = pointerSize ?? PointerSize() {
    this.pointerSize.overrideLogicalPx = _prefs.number(Settings.tooltipDistanceKey);
  }

  final Prefs _prefs;

  /// The user's small settings (recent folders, view choices).
  Prefs get prefs => _prefs;

  /// The commit message draft, shared by the Changes field and the commit dialog.
  late final commitDraft = CommitDraft(_prefs);

  /// System pointer size for tooltip placement; started by the app on Windows.
  final PointerSize pointerSize;

  String _host = '127.0.0.1';
  int _port;
  Conn conn = Conn.disconnected;
  String? error;

  /// What [startNeovim] is launching while it waits for Neovim to listen.
  NvimKind? starting;

  /// A short outcome that is not an error (e.g. how many headless Neovims were stopped).
  String? notice;

  /// A directory was named on the command line: once connected, show its opening mode
  /// (the same choice the Directories mode makes, see `openTarget`).
  bool openProjectOnConnect = false;
  RepoBackend? backend;

  /// The editor behind the backend; null when there is none (modes hide `open` / `show` then).
  EditorSession? editor;

  /// There is an editor to open files in; the controls that need one are not drawn without it.
  bool get hasEditor => editor != null;

  /// What the open buttons call the editor: Neovim over the relay; in a local folder the program
  /// Settings names (nvim-qt, VS Code, …), which the labels call "editor".
  String get editorWord => editor == null || editor is! ExternalEditor ? 'Neovim' : 'editor';
  Cursor? cursor;
  RepoInfo? repo;

  /// The branch a checkout started in the app is going to, from the click until the repository
  /// reports it as the head (or the checkout failed): the header shows it at once, with "…".
  final switchingTo = ValueNotifier<String?>(null);

  /// The remote branch a detached checkout started in the app is at (`origin/fix-login`): the
  /// header says `detached at <it>`. Set at the click, cleared when a branch is the head again or
  /// HEAD is at another commit than [detachedSha]. Not a switch in flight, so it never waits on
  /// [switchDone].
  final detachedAt = ValueNotifier<String?>(null);

  /// The full sha the detach of [detachedAt] checked out; set at the click, with [detachedAt].
  String? get detachedSha => _detachedSha;
  set detachedSha(String? sha) {
    _detachedSha = sha;
    _detachSeen = false;
  }

  String? _detachedSha;

  /// A git event has shown HEAD at [detachedSha]: from then on, a branch or another commit ends
  /// the detach. Before it, an event is the checkout's own index write (HEAD not moved yet).
  bool _detachSeen = false;

  /// What picking a remote branch does here: the repository's own choice, else the global one,
  /// else Detach (Settings: Picking a remote branch).
  RemotePick get remotePick => RemotePick.parse(_prefs.scopedText(Settings.remotePickKey, repo: repo?.root));

  /// Fetch the remotes by itself while History is shown (Settings; on until turned off).
  bool get fetchRemotes => _prefs.scopedFlag(Settings.fetchRemotesKey, repo: repo?.root, fallback: true);

  /// The checkout to [branch] is done: [switchingTo] clears once [repo] says [branch] is the head,
  /// which comes with the next repository refresh, or after 15 s at the latest.
  void switchDone(String branch) {
    if (switchingTo.value != branch) return;
    if (repo?.head == branch) {
      switchingTo.value = null;
      return;
    }
    late final void Function() check;
    final timer = Timer(const Duration(seconds: 15), () {
      if (_disposed) return;
      removeListener(check);
      if (switchingTo.value == branch) switchingTo.value = null;
    });
    check = () {
      if (switchingTo.value != branch) {
        removeListener(check);
        timer.cancel();
      } else if (repo?.head == branch) {
        removeListener(check);
        timer.cancel();
        switchingTo.value = null;
      }
    };
    addListener(check);
  }

  /// Rows one Shift + wheel notch (or one step of a list's wheel mode) moves a list.
  int get wheelStep =>
      (_prefs.number(Settings.wheelStepKey) ?? Settings.wheelStepDefault)
          .clamp(Settings.wheelStepMin, Settings.wheelStepMax);

  /// Delete into the trash rather than removing for good.
  bool get deleteToTrash => _prefs.flag(Settings.deleteToTrashFlag, fallback: true);

  /// Ask before deleting.
  bool get confirmDelete => _prefs.flag(Settings.confirmDeleteFlag, fallback: false);

  /// A new merge worktree goes beside the main checkout, not into the temp folder (Settings).
  bool get mergeBeside => _prefs.text(Settings.mergeWorktreesKey) == 'beside';

  /// Unified / side-by-side, wrapping and hunk headers, shared by the diff modes.
  late final diffPrefs = DiffPrefs(_prefs);

  /// The merges with conflicts: the open one is shown in Changes and Pull request alike.
  late final conflicts = ConflictController(run, diffPrefs);

  /// The repository's status, shared by the modes that list files; made when first used.
  StatusStore get store => _store ??= StatusStore(this);
  StatusStore? _store;

  /// The actions on that status, one at a time.
  ActionQueue get actions => _actions ??= ActionQueue(this, store);
  ActionQueue? _actions;

  /// Bumps when git state may have changed (hint from the backend); views re-query.
  final gitChanged = ValueNotifier<int>(0);

  /// Bumps when the history may have moved: a ref or HEAD changed, a new repository, or a hint
  /// that can't tell ([movesHistory]). A working-tree write doesn't bump it, so the log views
  /// (History, Pull request) don't reload for every file an editor or app writes (TASK-250).
  final historyChanged = ValueNotifier<int>(0);

  /// The name of the mode on screen (`Mode.name`), set by the shell; null with no shell. A state
  /// that re-queries on git hints skips them while hidden (`ShownGate`).
  final shownMode = ValueNotifier<String?>(null);

  /// Bumps when the "fetch remotes automatically" setting changes (the settings state tells), so
  /// History starts or stops its timer.
  final fetchSettingChanged = ValueNotifier<int>(0);

  /// The relay's hint reasons that only mean "a working-tree file was written".
  static const _treeOnly = {'write', 'gitsigns', 'files'};

  /// Whether a `git` event may have moved the history. The local watcher says so (`refs`); the
  /// relay gives reasons, and only a hint made of working-tree reasons is left out.
  static bool movesHistory(String reason, Map<String, Object?> data) {
    if (reason != 'changed') return true;
    if (data.containsKey('refs')) return data['refs'] == true;
    final why = asList(data['why']).map(str).toSet();
    return why.isEmpty || !why.every(_treeOnly.contains);
  }

  void _bumpGit() {
    gitChanged.value++;
    historyChanged.value++;
  }

  /// What the notice bar shows: the last failure of an action, in any mode.
  final notices = Notices();

  /// Jobs started through the backend (agents), by id; updated from `jobs` events.
  final jobs = ValueNotifier<Map<int, Job>>({});

  /// Paths named by the last git hints (planning files for the Tasks mode).
  final changedPaths = ValueNotifier<Set<String>>({});

  /// The last git hint as the backend sent it: `refs` / `index` (local), `why` (the relay).
  Map<String, Object?> gitHint = const {};

  StreamSubscription<NvimEvent>? _sub;
  StreamSubscription<Cursor>? _cursorSub;
  bool _disposed = false;

  String get address => '$_host:$_port';

  /// True while connected to a Neovim that is not on loopback: the wire is unencrypted.
  bool get remoteUnencrypted => kind == BackendKind.nvim && conn == Conn.connected && !isLoopbackHost(_host);

  /// Try to connect once; on failure [error] says why and the user retries.
  Future<void> connect({String? address, Duration? timeout}) async {
    final limit = timeout ?? connectTimeout;
    if (address != null) {
      final i = address.lastIndexOf(':');
      if (i > 0) {
        _host = address.substring(0, i);
        _port = int.tryParse(address.substring(i + 1)) ?? _port;
      }
      await _drop();
    }
    if (conn != Conn.disconnected) return;
    conn = Conn.connecting;
    final mine = ++_attempt;
    final abort = _abort = Completer<void>();
    _notify();
    NvimBackend? b;
    try {
      b = await NvimBackend.connect(_host, _port, timeout: limit, cancelled: abort.future);
      final snaps = await b.attach(['buffers', 'windows', 'git', 'jobs']).timeout(limit);
      if (mine != _attempt) {
        await b.close(); // cancelled meanwhile; the state is already reset
        return;
      }
      _abort = null; // a connection that stands is not an attempt a cancel may close
      backend = b;
      editor = b;
      conn = Conn.connected;
      error = null;
      cursor = Cursor(asMap(snaps['windows']?['current']));
      repo = RepoInfo(snaps['git'] ?? const {});
      _sub = b.events.listen(_onEvent);
      _cursorSub = b.cursors.listen(_onCursor);
      b.done.then((_) => _lost());
      kind = BackendKind.nvim;
      epoch++;
      // A remote address is not remembered: anyone on the path can read and change the session.
      if (shouldRememberNvimAddress(this.address)) {
        _prefs.addRecent(Recent(BackendKind.nvim, this.address));
      } else {
        notice = 'remote, unencrypted: anyone on the path can read and change this session; not saved in Recent';
      }
      _bumpGit();
    } catch (e) {
      await b?.close();
      if (mine != _attempt) return; // cancelled meanwhile; cancelConnect has already reset the state
      _abort = null; // this attempt is over, so a later connect makes its own cancel completer
      conn = Conn.disconnected;
      error = e is TimeoutException ? 'no answer from $_host:$_port within ${limit.inSeconds} s' : (e is NvimError ? e.short : _shortError(e));
    }
    _notify();
  }

  /// Finds the editor and the terminal of this machine; the choice saved in Settings leads.
  late final Editors editors = Editors(savedCommand: () => _prefs.text(Settings.editorKey));
  late final TerminalLauncher terminals = TerminalLauncher();

  /// Open the repository in [dir] with the local backend: no Neovim; files open in the editor
  /// Settings names. The repository
  /// watcher raises the git hints. On failure [error] says why. [openProject]: show the opening
  /// mode once connected (a folder named on the command line).
  Future<void> openFolder(String dir, {bool openProject = false}) async {
    await _drop();
    conn = Conn.connecting;
    error = notice = null;
    final mine = ++_attempt;
    _notify();
    LocalBackend? b;
    try {
      b = await LocalBackend.open(dir);
      b.mergeBeside = () => mergeBeside;
      final branches = await b.branches();
      if (mine != _attempt) return await b.close();
      backend = b;
      editor = ExternalEditor(editors, root: b.root, revisionText: b.fileAt);
      conn = Conn.connected;
      cursor = null;
      repo = RepoInfo({'cwd': b.root, 'root': b.root, 'head': branches.current, 'detached': RepoWatcher.detachedAt(b.root)});
      _sub = b.events.listen(_onEvent);
      b.done.then((_) => _lost());
      b.watch();
      kind = BackendKind.local;
      epoch++;
      openProjectOnConnect = openProject;
      _prefs.addRecent(Recent(BackendKind.local, b.root));
      _bumpGit();
    } catch (e) {
      b?.close();
      if (mine != _attempt) return;
      conn = Conn.disconnected;
      error = 'cannot open $dir: ${e is NvimError ? e.short : _shortError(e)}';
    }
    _notify();
  }

  /// Open a remembered entry with the backend it remembers.
  Future<void> openRecent(Recent r) => switch (r.kind) {
    BackendKind.local => openFolder(r.target),
    BackendKind.nvim => connect(address: r.target),
  };

  /// The folders and addresses opened before, newest first.
  List<Recent> get recents => _prefs.recents();

  /// Drop [r] from the recent list.
  void forget(Recent r) {
    _prefs.removeRecent(r);
    _notify();
  }

  /// Which backend the open connection uses.
  BackendKind kind = BackendKind.nvim;

  /// Bumps whenever the backend changes or goes away: what a mode built for the old one is stale.
  int epoch = 0;

  /// How long a connection attempt may take before it counts as failed.
  Duration connectTimeout = const Duration(seconds: 8);

  /// Bumps per attempt and per cancel: an attempt that finds it changed was cancelled.
  int _attempt = 0;
  int _startToken = 0;

  /// Completing it closes the socket of the attempt still running.
  Completer<void>? _abort;

  /// Give up on the running connection attempt (and on a Neovim start waiting to connect).
  void cancelConnect() {
    if (conn != Conn.connecting && starting == null) return;
    _attempt++;
    _startToken++;
    // Take the attempt's completer away before completing it: the next connect makes a fresh one,
    // never inheriting a completed one from the attempt this cancel ends.
    final abort = _abort;
    _abort = null;
    if (abort != null && !abort.isCompleted) abort.complete();
    if (conn == Conn.connecting) conn = Conn.disconnected;
    starting = null;
    error = null;
    notice = 'connecting cancelled';
    _notify();
  }

  String _shortError(Object e) {
    final s = '$e';
    if (s.contains('refused') || s.contains('errno = 10061') || s.contains('SocketException')) {
      return 'no Neovim listening on $address';
    }
    return s;
  }

  /// Start Neovim on [address] with the backend plugin (in a console, nvim-qt or headless), then
  /// connect once it listens (up to about 12 s). Whatever goes wrong ends in [error], never in a
  /// button stuck on "Starting…".
  /// With [dir] the Neovim opens that directory, on a free loopback port instead of the current
  /// address (so it does not collide with a Neovim already running).
  Future<void> startNeovim({NvimKind kind = NvimKind.console, String? dir}) async {
    if (conn != Conn.disconnected || starting != null) return;
    starting = kind;
    final token = ++_startToken;
    error = notice = null;
    launchLog = '';
    if (dir != null) openProjectOnConnect = true;
    _notify();
    try {
      if (dir != null) {
        _host = '127.0.0.1';
        _port = await freeLoopbackPort();
        if (token != _startToken) return;
      }
      final failed = await _startAndConnect(kind, token, dir);
      if (token == _startToken && failed != null) error = failed;
    } catch (e) {
      if (token == _startToken) error = 'could not start ${kind.label}: $e';
    } finally {
      if (token == _startToken) {
        starting = null;
        _notify();
      }
    }
  }

  /// The failure text, or null when connected (or cancelled).
  Future<String?> _startAndConnect(NvimKind kind, int token, String? dir) async {
    _logLine('> ${kind.label} on $address');
    if (await _taken()) {
      final text = '$address is taken by a program that does not answer as Neovim with the nvimos plugin; '
          'close it or use another address';
      _logLine('! $text');
      return text;
    }
    final failed = await launchNeovim(address, kind: kind, dir: dir, log: _logLine, notice: notices.show);
    if (failed != null) {
      _logLine('! $failed');
      return failed;
    }
    _logLine('waiting for Neovim to listen on $address (up to 12 s)');
    final end = DateTime.now().add(const Duration(seconds: 12));
    while (token == _startToken && conn != Conn.connected && !_disposed) {
      if (DateTime.now().isAfter(end)) {
        final text = error ?? 'Neovim did not listen on $address within 12 s';
        _logLine('! $text');
        return text;
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (token == _startToken) await connect(timeout: const Duration(seconds: 3));
    }
    if (conn == Conn.connected) _logLine('connected to $address');
    return null;
  }

  /// What the last start did, as text (the commands, their output, why it failed): shown on the
  /// connect screen, selectable.
  String launchLog = '';

  void _logLine(String line) {
    launchLog = launchLog.isEmpty ? line : '$launchLog\n$line';
    _notify();
  }

  /// Something already accepts connections on [address] (and, as we are disconnected, did not
  /// work as a Neovim with the plugin): a second Neovim could not listen there.
  Future<bool> _taken() async {
    try {
      final s = await Socket.connect(_host, _port, timeout: const Duration(seconds: 1));
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Stop every headless Neovim of this user, connected or not.
  Future<void> stopHeadlessNeovims() async {
    error = notice = null;
    try {
      final (n, failed) = await stopHeadless();
      error = failed;
      notice = failed == null ? (n == 0 ? 'no headless Neovim running' : 'stopped $n headless Neovim') : null;
    } catch (e) {
      error = 'could not stop headless Neovim: $e';
    }
    _notify();
  }

  void _onEvent(NvimEvent ev) {
    switch (ev.domain) {
      case 'jobs':
        if (ev.reason != 'snapshot') {
          final j = Job(ev.data);
          jobs.value = {...jobs.value, j.id: j};
        }
      case 'notice':
        notices.show(str(ev.data['message']), detail: str(ev.data['detail']), failure: false);
      case 'git':
        repo = RepoInfo(ev.data);
        _endDetach();
        gitHint = ev.data;
        changedPaths.value = asList(ev.data['paths']).map(str).toSet();
        gitChanged.value++;
        if (movesHistory(ev.reason, ev.data)) historyChanged.value++;
        unawaited(conflicts.refreshExternal());
        _notify();
    }
  }

  void _onCursor(Cursor c) {
    cursor = c;
    _notify();
  }

  Future<void> _lost() async {
    if (backend == null) return;
    await _drop();
    error = kind == BackendKind.nvim ? 'Neovim went away' : 'the repository went away';
    _notify();
  }

  Future<void> _drop() async {
    await _sub?.cancel();
    _sub = null;
    await _cursorSub?.cancel();
    _cursorSub = null;
    final b = backend;
    backend = null;
    editor = null;
    conn = Conn.disconnected;
    cursor = null;
    conflicts.reset();
    if (b != null) {
      epoch++;
      if (!_disposed) {
        _store?.reset();
        jobs.value = {};
        changedPaths.value = {};
      }
    }
    if (b != null) await b.close();
  }

  /// Close the connection (and stop the repository watcher of a local one); resolves when the
  /// backend is closed, so a test can delete its folder after it.
  Future<void> disconnect() async {
    await _drop();
    _notify();
  }

  /// The cwd moved without a repo change (no git event for that): keep [repo] current.
  /// After a git event: a branch again, or HEAD at another commit (a checkout from a terminal),
  /// ends a detach made in the app ([detachedAt]), once an event has shown HEAD at its commit. A
  /// mark with no sha behind it goes with the first branch.
  void _endDetach() {
    if (detachedAt.value == null) return;
    final now = repo?.detached, sha = _detachedSha;
    if (sha == null) {
      if (repo?.head != null) detachedAt.value = null;
    } else if (now != null && sha.startsWith(now)) {
      _detachSeen = true;
    } else if (_detachSeen && (repo?.head != null || now != null)) {
      detachedAt.value = null;
    }
  }

  void movedTo(String cwd) {
    repo = RepoInfo({'cwd': cwd, 'root': repo?.root, 'head': repo?.head, 'detached': repo?.detached});
    _notify();
  }

  /// Run a backend action; returns the full error text (with Neovim's trace), or null.
  /// The UI shows `shortError` of it and the full text on demand.
  Future<String?> run(Future<void> Function(RepoBackend b) action) async {
    final b = backend;
    if (b == null) return 'not connected';
    return _guard(() => action(b));
  }

  /// Run an editor action (open, show); 'no editor' when this session has none.
  Future<String?> runEditor(Future<void> Function(EditorSession e) action) async {
    final e = editor;
    if (e == null) return backend == null ? 'not connected' : 'no editor';
    return _guard(() => action(e));
  }

  Future<String?> _guard(Future<void> Function() action) async {
    try {
      await action();
      return null;
    } catch (e) {
      return '$e';
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Show [text] as the connect screen's error (for failures the UI catches itself).
  void showError(String text) {
    error = text;
    notice = null;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _drop();
    _store?.dispose();
    commitDraft.dispose();
    gitChanged.dispose();
    historyChanged.dispose();
    fetchSettingChanged.dispose();
    notices.dispose();
    switchingTo.dispose();
    detachedAt.dispose();
    diffPrefs.dispose();
    changedPaths.dispose();
    jobs.dispose();
    pointerSize.dispose();
    super.dispose();
  }
}

/// Makes the Session available below it; widgets rebuild when it notifies.
class SessionScope extends InheritedNotifier<Session> {
  const SessionScope({super.key, required Session session, required super.child}) : super(notifier: session);

  static Session of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SessionScope>()!.notifier!;

  /// Without subscribing to rebuilds.
  static Session read(BuildContext context) => context.getInheritedWidgetOfExactType<SessionScope>()!.notifier!;

  /// The session, or null when there is none above this context (a widget test on its own).
  static Session? maybeRead(BuildContext context) => context.getInheritedWidgetOfExactType<SessionScope>()?.notifier;
}
