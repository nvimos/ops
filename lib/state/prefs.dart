import 'dart:convert';
import 'dart:io';

import '../local/paths.dart';
import '../local/safe_write.dart';

/// Small per-user settings in %APPDATA%/nvimos/state.json (last seen times per repo, branch links,
/// view choices such as line wrapping).
class Prefs {
  Prefs._(this._file, this._data, {this.recoveryNotice});

  final File? _file;
  final Map<String, Object?> _data;

  /// Why a broken state file was kept aside, or left in place. Null when the file was missing or
  /// valid; the app shows this once in the notice bar.
  final String? recoveryNotice;

  /// Where [load] reads and writes instead of %APPDATA% (tests: a temp folder, so a test never
  /// touches the user's state.json).
  static String? baseOverride;

  /// Read the state file. A missing file is a fresh start. A file that cannot be read, or is not a
  /// JSON object, is renamed to `state.json.bad-<yyyy-mm-dd-HHmmss>` first; [recoveryNotice] names it.
  static Prefs load() {
    final base = baseOverride ?? appDataBase();
    if (base == null) return Prefs._(null, {});
    final f = File('$base/nvimos/state.json');
    if (!f.existsSync()) return Prefs._(f, {});
    try {
      final decoded = jsonDecode(f.readAsStringSync());
      if (decoded is Map) return Prefs._(f, decoded.cast<String, Object?>());
    } catch (_) {
      if (!f.existsSync()) return Prefs._(f, {});
    }
    return _keepBroken(f);
  }

  /// The file is there but not settings. Move it aside before a save can replace it. If the move
  /// fails, drop the path so a later save cannot write `{}` over the original bytes.
  static Prefs _keepBroken(File f) {
    final aside = _asideFile(f);
    if (aside != null) {
      try {
        f.renameSync(aside.path);
        return Prefs._(f, {}, recoveryNotice: 'Settings file could not be read. The old file was kept at ${aside.path}');
      } catch (_) {}
    }
    return Prefs._(null, {}, recoveryNotice: 'Settings file could not be read and was left in place: ${f.path}');
  }

  /// A free `state.json.bad-<yyyy-mm-dd-HHmmss>` beside [f]. A taken name gets a numeric suffix.
  static File? _asideFile(File f) {
    final stamp = _badStamp(DateTime.now());
    final dir = f.parent.path;
    final sep = Platform.pathSeparator;
    for (var n = 0; n < 1000; n++) {
      final suffix = n == 0 ? '' : '-${n + 1}';
      final candidate = File('$dir${sep}state.json.bad-$stamp$suffix');
      if (!candidate.existsSync()) return candidate;
    }
    return null;
  }

  static String _badStamp(DateTime t) {
    String p(int n, int w) => n.toString().padLeft(w, '0');
    return '${p(t.year, 4)}-${p(t.month, 2)}-${p(t.day, 2)}-${p(t.hour, 2)}${p(t.minute, 2)}${p(t.second, 2)}';
  }

  /// In memory only (tests).
  static Prefs memory() => Prefs._(null, {});

  /// A true / false setting, [fallback] until it was set.
  bool flag(String key, {required bool fallback}) {
    final v = (_data['flags'] as Map?)?[key];
    return v is bool ? v : fallback;
  }

  void setFlag(String key, bool value) {
    _reread();
    final m = ((_data['flags'] as Map?) ?? {}).cast<String, Object?>();
    m[key] = value;
    _data['flags'] = m;
    _save();
  }

  DateTime? lastSeen(String repo) {
    final v = (_data['lastSeen'] as Map?)?[repo];
    return v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;
  }

  void setLastSeen(String repo, DateTime t) {
    _reread();
    final m = ((_data['lastSeen'] as Map?) ?? {}).cast<String, Object?>();
    m[repo] = t.millisecondsSinceEpoch;
    _data['lastSeen'] = m;
    _save();
  }

  /// Branches linked to tasks by hand: task id -> branch.
  Map<String, String> branchLinks(String repo) =>
      (((_data['branchLinks'] as Map?)?[repo] as Map?) ?? {}).map((k, v) => MapEntry('$k', '$v'));

  /// Recent project folders, newest first: the local hint source when no Neovim is connected.
  List<String> recentProjects() =>
      ((_data['recentProjects'] as List?) ?? const []).map((v) => '$v').toList();

  /// A list of strings under [key] (the rail's mode order and hidden modes). A missing key, or one
  /// that holds something else after a hand edit or an older format, reads as empty.
  List<String> strings(String key) {
    final value = _data[key];
    return value is List ? [for (final e in value) '$e'] : const [];
  }

  void setStrings(String key, List<String> value) {
    _reread();
    _data[key] = value;
    _save();
  }

  /// A project's own rail arrangement (Settings: "Track the rail arrangement for this project
  /// separately"), by repository root: `{repo: {modeOrder: [...], hiddenModes: [...]}}`. A project
  /// without an entry follows the app-wide arrangement.
  bool hasProjectRail(String repo) => (_data['projectRails'] as Map?)?[repo] is Map;

  /// The list under [key] of [repo]'s own arrangement; empty when it has none or not that key.
  List<String> projectStrings(String repo, String key) {
    final value = ((_data['projectRails'] as Map?)?[repo] as Map?)?[key];
    return value is List ? [for (final e in value) '$e'] : const [];
  }

  void setProjectStrings(String repo, String key, List<String> value) {
    _reread();
    final all = ((_data['projectRails'] as Map?) ?? {}).cast<String, Object?>();
    final rail = ((all[repo] as Map?) ?? {}).cast<String, Object?>();
    rail[key] = value;
    all[repo] = rail;
    _data['projectRails'] = all;
    _save();
  }

  /// Forget [repo]'s own arrangement: it follows the app-wide one again.
  void dropProjectRail(String repo) {
    _reread();
    final all = ((_data['projectRails'] as Map?) ?? {}).cast<String, Object?>();
    if (all.remove(repo) == null) return;
    _data['projectRails'] = all;
    _save();
  }

  // Scoped values: one global value of a setting and, for a repository, an own value over it
  // (Settings: "for this repository only"). Stored as `{key: {global: v, repos: {repo: v}}}`; [repo]
  // is the repository root, as the rail's per-project arrangement keys it. Values are what JSON
  // holds: bool, String (an enum's name), List<String>.

  Map<String, Object?>? _scoped(String key) => ((_data['scoped'] as Map?)?[key] as Map?)?.cast<String, Object?>();

  /// The value that applies to [repo]: its own when it has one, else the global one, else null.
  /// A null [repo] reads the global value.
  Object? scopedValue(String key, {String? repo}) {
    final entry = _scoped(key);
    if (entry == null) return null;
    final own = repo == null ? null : (entry['repos'] as Map?)?[repo];
    return own ?? entry['global'];
  }

  bool scopedFlag(String key, {String? repo, required bool fallback}) {
    final v = scopedValue(key, repo: repo);
    return v is bool ? v : fallback;
  }

  String? scopedText(String key, {String? repo}) {
    final v = scopedValue(key, repo: repo);
    return v is String ? v : null;
  }

  List<String>? scopedStrings(String key, {String? repo}) {
    final v = scopedValue(key, repo: repo);
    return v is List ? [for (final e in v) '$e'] : null;
  }

  /// Whether [repo] has a value of its own for [key] (the "for this repository only" box is ticked).
  bool hasRepoValue(String key, String repo) => (_scoped(key)?['repos'] as Map?)?.containsKey(repo) ?? false;

  /// Set the value every repository without its own follows.
  void setGlobalValue(String key, Object value) => _putScoped(key, (entry) => entry['global'] = value);

  /// Set [repo]'s own value.
  void setRepoValue(String key, String repo, Object value) => _putScoped(key, (entry) {
    final repos = ((entry['repos'] as Map?) ?? {}).cast<String, Object?>();
    repos[repo] = value;
    entry['repos'] = repos;
  });

  /// Drop [repo]'s own value: it follows the global one again.
  void clearRepoValue(String key, String repo) {
    _reread();
    if (!hasRepoValue(key, repo)) return;
    _putScoped(key, (entry) {
      final repos = (entry['repos'] as Map).cast<String, Object?>()..remove(repo);
      repos.isEmpty ? entry.remove('repos') : entry['repos'] = repos;
    });
  }

  void _putScoped(String key, void Function(Map<String, Object?> entry) change) {
    _reread();
    final all = ((_data['scoped'] as Map?) ?? {}).cast<String, Object?>();
    final entry = ((all[key] as Map?) ?? {}).cast<String, Object?>();
    change(entry);
    entry.isEmpty ? all.remove(key) : all[key] = entry;
    _data['scoped'] = all;
    _save();
  }

  /// Put [path] at the front of the recent projects, once.
  void rememberProject(String path) {
    _reread();
    final list = recentProjects()..removeWhere((p) => p.toLowerCase() == path.toLowerCase());
    list.insert(0, path);
    _data['recentProjects'] = list.take(30).toList();
    _save();
  }

  /// Drop [path] from the recent projects (a stale hint the user removed).
  void forgetProject(String path) {
    _reread();
    _data['recentProjects'] = (recentProjects()..removeWhere((p) => p.toLowerCase() == path.toLowerCase()));
    _save();
  }

  /// The folder the project browser starts in.
  String? lastProjectFolder() {
    final v = _data['lastProjectFolder'];
    return v is String ? v : null;
  }

  void setLastProjectFolder(String path) {
    _reread();
    _data['lastProjectFolder'] = path;
    _save();
  }

  void setBranchLinks(String repo, Map<String, String> links) {
    _reread();
    final m = ((_data['branchLinks'] as Map?) ?? {}).cast<String, Object?>();
    m[repo] = links;
    _data['branchLinks'] = m;
    _save();
  }

  /// The folders and addresses opened before, newest first.
  List<Recent> recents() => [
    for (final e in (_data['recent'] as List?) ?? const [])
      if (e is Map && e['target'] is String)
        Recent(e['kind'] == 'nvim' ? BackendKind.nvim : BackendKind.local, e['target'] as String),
  ];

  /// A text setting from Settings (the editor command, the terminal id), null until chosen.
  String? text(String key) {
    final v = (_data['settings'] as Map?)?[key];
    return v is String && v.trim().isNotEmpty ? v : null;
  }

  /// Save a text setting; null (or blank) clears it, so detection decides again.
  void setText(String key, String? value) => _setting(key, value == null || value.trim().isEmpty ? null : value.trim());

  /// A number setting from Settings (the crawl depth), null until chosen.
  int? number(String key) {
    final v = (_data['settings'] as Map?)?[key];
    return v is int ? v : null;
  }

  void setNumber(String key, int value) => _setting(key, value);

  /// Drop a settings entry (e.g. tooltip distance back to Automatic).
  void clearSetting(String key) => _setting(key, null);

  void _setting(String key, Object? value) {
    _reread();
    final m = ((_data['settings'] as Map?) ?? {}).cast<String, Object?>();
    value == null ? m.remove(key) : m[key] = value;
    _data['settings'] = m;
    _save();
  }

  /// Remember [r] as the newest entry (an older copy of it goes); at most [maxRecents] are kept.
  void addRecent(Recent r) {
    _reread();
    final all = [r, ...recents().where((x) => x != r)].take(maxRecents);
    _setRecents(all);
  }

  void removeRecent(Recent r) {
    _reread();
    _setRecents(recents().where((x) => x != r).toList());
  }

  static const maxRecents = 12;

  void _setRecents(Iterable<Recent> all) {
    _data['recent'] = [
      for (final r in all) {'kind': r.kind.name, 'target': r.target},
    ];
    _save();
  }

  /// A save writes the whole map, and the app holds more than one instance (the shell's, the Tasks
  /// mode's): take what is on disk first, or one would undo what the other saved. A file that cannot
  /// be read keeps what is in memory, and so does an earlier save that failed.
  void _reread() {
    final f = _file;
    if (f == null || _unsaved) return;
    try {
      final decoded = jsonDecode(f.readAsStringSync());
      if (decoded is! Map) return;
      _data
        ..clear()
        ..addAll(decoded.cast<String, Object?>());
    } catch (_) {}
  }

  /// The last save did not reach the file.
  bool _unsaved = false;

  void _save() {
    final f = _file;
    if (f == null) return;
    try {
      f.parent.createSync(recursive: true);
      replaceFileSync(f, const JsonEncoder.withIndent('  ').convert(_data));
      _unsaved = false;
    } catch (_) {
      _unsaved = true;
    }
  }
}

/// Which backend a recent entry opens with.
enum BackendKind { local, nvim }

/// A folder or a Neovim address the Connect screen remembers, with the backend it opens with.
class Recent {
  const Recent(this.kind, this.target);

  /// A folder is opened locally; an address is a Neovim with the nvimos plugin.
  final BackendKind kind;
  final String target;

  @override
  bool operator ==(Object other) => other is Recent && other.kind == kind && other.target == target;

  @override
  int get hashCode => Object.hash(kind, target);
}

/// The keys of the settings the Settings mode edits (see [Prefs.text] and [Prefs.number]), the flags
/// behind its on / off choices (see [Prefs.flag]), and the two the Add and Ignore pane keeps.
abstract final class Settings {
  /// The editor command with `{file}` and `{line}`; unset: the first detected editor.
  static const editorKey = 'editorCommand';

  /// The terminal's id from the known list; unset: the first detected one.
  static const terminalKey = 'terminalId';

  /// Who opens a folder: `editor`, else the system's file manager.
  static const folderOpenerKey = 'folderOpener';

  /// The open tab of the Settings mode: `opening`, `files` or `window`; anything else: `opening`.
  static const tabKey = 'settingsTab';

  /// How many levels below its start folder the crawl goes.
  static const scanDepthKey = 'scanDepth';

  /// How many folders one crawl opens before it stops.
  static const scanFolderLimitKey = 'scanFolderLimit';

  /// Rows one Shift + wheel notch (or one step of the wheel mode) moves a list; 2 to 1000, 5.
  static const wheelStepKey = 'wheelStep';
  static const wheelStepMin = 2;
  static const wheelStepMax = 1000;
  static const wheelStepDefault = 5;

  /// Tooltip distance in logical px; unset = Automatic from the pointer size.
  static const tooltipDistanceKey = 'tooltipDistance';
  static const tooltipDistanceMin = 0;
  static const tooltipDistanceMax = 500;

  /// Delete into the trash (the flag unset: on) instead of removing for good.
  static const deleteToTrashFlag = 'deleteToTrash';

  /// Ask before deleting (the flag unset: no question, as in Purrage).
  static const confirmDeleteFlag = 'confirmDelete';

  /// What the Add and Ignore side pane shows: `preview`, else the ignore rules.
  static const sideViewKey = 'sideView';

  /// The Add and Ignore side pane's width in pixels, as it was last dragged; unset: 360.
  static const sidePaneWidthKey = 'sidePaneWidth';

  /// Picking a remote branch (a [RemotePick] name), a scoped value: global, or one repository's own.
  static const remotePickKey = 'remotePick';

  /// Fetch the remotes automatically in History (a scoped flag, on until turned off); the fetch
  /// itself comes with TASK-263.
  static const fetchRemotesKey = 'fetchRemotes';

  /// Where a merge with conflicts waits: 'beside' the main checkout; unset: the temp folder.
  static const mergeWorktreesKey = 'mergeWorktrees';
}

/// What picking a remote branch that no local branch tracks does (Settings: Picking a remote branch).
enum RemotePick {
  detach('Detach', 'Check out the commit, detached; nothing is created'),
  track('Track it', 'Make a local branch of the same name that tracks it'),
  ask('Ask', 'A question each time: a name for the new branch, or detach');

  const RemotePick(this.label, this.hint);

  final String label, hint;

  /// The pick saved as [name]; Detach for nothing or an unknown name.
  static RemotePick parse(String? name) => values.asNameMap()[name] ?? RemotePick.detach;
}
