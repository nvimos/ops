import 'package:flutter/foundation.dart';

import '../query_filter.dart';

import '../local/browser.dart';
import '../local/editors.dart';
import '../local/terminals.dart';
import 'prefs.dart';
import 'session.dart';

/// The tabs of the Settings mode, in order. The names are the ids saved in `state.json`.
enum SettingsTab {
  opening('Opening', 'Editor, terminal, what a folder opens in, and how far the crawl looks.'),
  files('Files', 'Delete, confirm, and the PDF preview.'),
  git('Git', 'What picking a remote branch does, and fetching remotes in History.'),
  window('Window', 'The wheel step, tooltip distance, and which modes are on the rail.');

  const SettingsTab(this.label, this.holds);

  final String label;

  /// What the tab holds, for its tooltip.
  final String holds;
}

/// Every setting of the Settings mode; the view has one builder per id (a `switch` with no default, so a
/// new id cannot be forgotten there).
enum SettingId {
  editor, terminal, folders, crawl, crawlLimit, delete, confirm, preview, remotePick, fetchRemotes, mergeWorktrees, mergeTools, wheel,
  tooltips, modes,
}

/// One setting as data: the tabs and the search results are both built from [settingEntries].
class SettingEntry {
  SettingEntry(this.id, this.tab, this.title, this.description, {this.choices = const [], this.words = const []});

  final SettingId id;
  final SettingsTab tab;

  /// The heading of the setting (shown in capitals).
  final String title;
  final String description;

  /// The labels of its choices (Detach, Track it, Ask).
  final List<String> choices;

  /// What people call it, searched but not shown ("scroll" for the wheel step).
  final List<String> words;

  /// The words the search looks in, lowercase: title, description, choices, extra words, tab name.
  late final List<String> tokens = SettingsState.tokenize(
    [title, description, ...choices, ...words, tab.label].join(' '),
  );

  /// Whether every word of [queryWords] starts some word of this setting. An empty list matches
  /// nothing, so a punctuation-only query (which tokenizes to no words) does not return everything.
  bool matches(List<String> queryWords) =>
      queryWords.isNotEmpty && queryWords.every((q) => tokens.any((t) => t.startsWith(q)));
}

/// The settings, in the order the tabs show them.
final List<SettingEntry> settingEntries = [
  SettingEntry(
    SettingId.editor, SettingsTab.opening, 'Editor',
    'In a local folder, files open here at their line: Open in editor, a diff line, a task file.',
    choices: ['Your own command', 'Save', 'Test', 'Use the detected one'],
    words: ['neovim', 'nvim', 'vscode', 'code', 'program'],
  ),
  SettingEntry(
    SettingId.terminal, SettingsTab.opening, 'Terminal', 'Started in a repository by its row in Repos.',
    words: ['shell', 'console', 'windows terminal'],
  ),
  SettingEntry(
    SettingId.folders, SettingsTab.opening, 'Folders', 'What a repository folder opens in.',
    choices: ['File manager', 'The editor'],
    words: ['explorer', 'finder'],
  ),
  SettingEntry(
    SettingId.crawl, SettingsTab.opening, 'Crawl',
    'How many levels below its start folder the crawl looks for repositories.',
    words: ['depth', 'scan', 'search'],
  ),
  SettingEntry(
    SettingId.crawlLimit, SettingsTab.opening, 'Crawl limit',
    'How many folders one crawl opens before it stops.',
    words: ['folders', 'directories', 'cap', 'max', 'scan', 'stopped'],
  ),
  SettingEntry(
    SettingId.delete, SettingsTab.files, 'Delete', 'Where the Delete action of Add and Ignore puts a file.',
    choices: ['To the trash', 'For good'],
    words: ['recycle bin', 'remove'],
  ),
  SettingEntry(
    SettingId.confirm, SettingsTab.files, 'Confirm', 'Whether Delete asks before it acts.',
    choices: ['Ask first', 'At once'],
    words: ['question', 'dialog'],
  ),
  SettingEntry(
    SettingId.preview, SettingsTab.files, 'Preview', 'The preview of the highlighted files in Add and Ignore (v).',
    choices: ['Draw the first pages of a PDF'],
    words: ['pdf', 'pages'],
  ),
  SettingEntry(
    SettingId.remotePick, SettingsTab.git, 'Picking a remote branch',
    'What picking a remote branch that no local branch tracks does (Changes).',
    choices: [for (final p in RemotePick.values) p.label],
    words: const ['checkout', 'origin', 'repository only'],
  ),
  SettingEntry(
    SettingId.fetchRemotes, SettingsTab.git, 'Fetch remotes automatically in History',
    'Fetch every remote by itself while History is shown.',
    choices: ['On', 'Off'],
    words: ['auto-fetch', 'background', 'repository only'],
  ),
  SettingEntry(
    SettingId.mergeTools, SettingsTab.git, 'Merge tools',
    'The programs the merge view can use, found on PATH or where they install.',
    choices: ['Meld', 'Mergiraf', 'Look again'],
    words: ['meld', 'mergiraf', 'structural', 'program', 'path'],
  ),
  SettingEntry(
    SettingId.mergeWorktrees, SettingsTab.git, 'Merge worktrees',
    'Where a merge with conflicts waits while you resolve and test it (local mode; the next merge).',
    choices: ['In the temp folder', 'Beside the checkout'],
    words: ['conflict', 'worktree', 'folder', 'temp'],
  ),
  SettingEntry(
    SettingId.wheel, SettingsTab.window, 'Wheel', 'Rows one Shift + wheel notch moves a list.',
    words: ['scroll', 'step', 'mouse', 'rows'],
  ),
  SettingEntry(
    SettingId.tooltips, SettingsTab.window, 'Tooltips',
    'The mouse pointer\'s size: a tooltip sits just above the pointer, or below it at the top edge, '
        'so a large pointer does not cover it.',
    choices: ['Automatic'],
    words: ['hover', 'distance', 'cursor', 'pointer', 'size'],
  ),
  SettingEntry(
    SettingId.modes, SettingsTab.window, 'Modes', 'Drag the rail icons to reorder them; right-click one to hide it.',
    choices: ['Show', 'Track the rail arrangement for this project separately', 'Reset the rail'],
    words: ['rail', 'hidden', 'order'],
  ),
];

/// State of the Settings mode: the editors and terminals found on this machine, the choices saved in
/// `state.json`, the folder opener and the crawl depth. Detection runs when the mode opens and after
/// a choice; nothing here throws for a missing program.
class SettingsState extends ChangeNotifier {
  SettingsState(this.session, {this.onDepth, this.onFolderLimit, Editors? editors, TerminalLauncher? terminals})
    : _editors = editors ?? session.editors,
      _terminals = terminals ?? session.terminals;

  bool _detected = false;

  /// The first time the mode opens: look for the editors and terminals (it starts processes, so not
  /// before anyone looks at Settings).
  Future<void> ensureDetected() async {
    if (_detected) return;
    _detected = true;
    await detect();
  }

  final Session session;
  final Editors _editors;
  final TerminalLauncher _terminals;

  /// Told when the crawl depth changes, so the next crawl uses it.
  final void Function(int depth)? onDepth;

  /// Told when the crawl's folder limit changes, so the next crawl uses it.
  final void Function(int folders)? onFolderLimit;

  Prefs get _prefs => session.prefs;

  List<EditorOption> editors = const [];
  List<TerminalOption> terminals = const [];
  bool detecting = false;
  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  /// Look for the editors and terminals again.
  Future<void> detect() async {
    detecting = true;
    notifyListeners();
    try {
      editors = await _editors.detect();
      terminals = await _terminals.detect();
    } finally {
      detecting = false;
      notifyListeners();
    }
  }

  // Tabs -----------------------------------------------------------------------------------------

  /// The open tab; the first one until another is picked, or when the saved id is unknown.
  SettingsTab get tab => SettingsTab.values.asNameMap()[_prefs.text(Settings.tabKey)] ?? SettingsTab.opening;

  void setTab(SettingsTab value) {
    if (value == tab) return;
    _prefs.setText(Settings.tabKey, value.name);
    notifyListeners();
  }

  /// The tab [delta] places on; stops at the first and the last.
  void stepTab(int delta) =>
      setTab(SettingsTab.values[(tab.index + delta).clamp(0, SettingsTab.values.length - 1)]);

  // Search ---------------------------------------------------------------------------------------

  /// Lowercase words of [text]: runs of letters and digits.
  static List<String> tokenize(String text) => [
    for (final m in RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(text.toLowerCase())) m[0]!,
  ];

  String _query = '';
  bool Function(String) _queryMatcher = (_) => true;
  List<SettingEntry>? _matches;

  /// What is typed in the search field.
  String get query => _query;

  /// Settings from every tab show instead of the open tab while there is a query.
  bool get searching => _query.trim().isNotEmpty;

  List<String> _queryWords = const [];

  /// The words of the query, lowercase (what the view highlights).
  List<String> get queryWords => _queryWords;

  void setQuery(String value) {
    if (value == _query) return;
    _query = value;
    _queryWords = tokenize(value);
    _queryMatcher = compileQueryMatcher(value);
    _matches = null;
    notifyListeners();
  }

  /// The settings that match the query, in the order the tabs show them; every word of the query must
  /// start some word of a setting. Cached on the query.
  List<SettingEntry> get matches => _matches ??= [
        for (final e in settingEntries)
          if (_queryMatcher([e.title, e.description, ...e.choices, ...e.words, e.tab.label].join(' ').toLowerCase()) ||
              e.matches(_queryWords))
            e,
      ];

  /// The settings of [tab], in order.
  static List<SettingEntry> entriesOf(SettingsTab tab) => [for (final e in settingEntries) if (e.tab == tab) e];

  // Editor ---------------------------------------------------------------------------------------

  /// The command saved in Settings, or null: the first detected editor is used.
  String? get savedEditor => _prefs.text(Settings.editorKey);

  /// The editor a file opens in now.
  EditorOption? get editorInUse => editors.isEmpty ? null : editors.first;

  /// Save [command] as the editor (null: back to detection) and look again.
  Future<void> chooseEditor(String? command) async {
    _prefs.setText(Settings.editorKey, command);
    await detect();
  }

  // Terminal and folders -------------------------------------------------------------------------

  String? get savedTerminal => _prefs.text(Settings.terminalKey);

  TerminalOption? get terminalInUse => TerminalLauncher.pick(terminals, savedTerminal);

  void chooseTerminal(String? id) {
    _prefs.setText(Settings.terminalKey, id);
    notifyListeners();
  }

  /// Folders open in the editor (when it can) instead of the file manager.
  bool get folderInEditor => _prefs.text(Settings.folderOpenerKey) == 'editor';

  void setFolderInEditor(bool value) {
    _prefs.setText(Settings.folderOpenerKey, value ? 'editor' : null);
    notifyListeners();
  }

  // Delete ---------------------------------------------------------------------------------------

  /// Delete into the trash (the default) rather than removing for good.
  bool get deleteToTrash => session.deleteToTrash;

  void setDeleteToTrash(bool value) {
    _prefs.setFlag(Settings.deleteToTrashFlag, value);
    notifyListeners();
  }

  /// Ask before deleting; off until chosen.
  bool get confirmDelete => session.confirmDelete;

  void setConfirmDelete(bool value) {
    _prefs.setFlag(Settings.confirmDeleteFlag, value);
    notifyListeners();
  }

  // Remotes --------------------------------------------------------------------------------------

  /// The open repository's root, the key of "for this repository only"; null without one.
  String? get _repo => session.repo?.root;

  /// Picking a remote branch, as it applies to the open repository.
  RemotePick get remotePick => session.remotePick;

  /// Whether the open repository has its own pick.
  bool get remotePickOwn => _hasOwn(Settings.remotePickKey);

  void setRemotePick(RemotePick value) => _setScoped(Settings.remotePickKey, value.name);

  void setRemotePickOwn(bool own) => _setOwn(Settings.remotePickKey, own, remotePick.name);

  /// Fetch the remotes automatically in History, as it applies to the open repository.
  bool get fetchRemotes => session.fetchRemotes;

  bool get fetchRemotesOwn => _hasOwn(Settings.fetchRemotesKey);

  void setFetchRemotes(bool value) => _setScoped(Settings.fetchRemotesKey, value);

  void setFetchRemotesOwn(bool own) => _setOwn(Settings.fetchRemotesKey, own, fetchRemotes);

  // Merge worktrees ------------------------------------------------------------------------------

  /// A new merge worktree goes beside the main checkout; the temp folder until chosen.
  bool get mergeBeside => session.mergeBeside;

  void setMergeBeside(bool value) {
    _prefs.setText(Settings.mergeWorktreesKey, value ? 'beside' : null);
    notifyListeners();
  }

  /// Without a repository there is no "this repository only".
  bool get hasRepo => _repo != null;

  bool _hasOwn(String key) => _repo != null && _prefs.hasRepoValue(key, _repo!);

  /// A change goes to the repository's own value while it has one, else to the global value.
  void _setScoped(String key, Object value) {
    _hasOwn(key) ? _prefs.setRepoValue(key, _repo!, value) : _prefs.setGlobalValue(key, value);
    _told(key);
    notifyListeners();
  }

  /// Ticking the box gives the repository its own value (what applies now); unticking drops it.
  void _setOwn(String key, bool own, Object current) {
    final repo = _repo;
    if (repo == null || own == _hasOwn(key)) return;
    own ? _prefs.setRepoValue(key, repo, current) : _prefs.clearRepoValue(key, repo);
    _told(key);
    notifyListeners();
  }

  /// History's timer follows the fetch setting.
  void _told(String key) {
    if (key == Settings.fetchRemotesKey) session.fetchSettingChanged.value++;
  }

  // Wheel ----------------------------------------------------------------------------------------

  /// Rows one Shift + wheel notch moves a list (2 to 1000, 5 until chosen).
  int get wheelStep => session.wheelStep;

  /// The step typed as [text], or null when it is not a number in the range.
  static int? parseWheelStep(String text) {
    final n = int.tryParse(text.trim());
    return n != null && n >= Settings.wheelStepMin && n <= Settings.wheelStepMax ? n : null;
  }

  /// Save the step typed as [text]; one out of the range is not saved.
  void typeWheelStep(String text) {
    final n = parseWheelStep(text);
    if (n != null) setWheelStep(n);
  }

  void setWheelStep(int rows) {
    final next = rows.clamp(Settings.wheelStepMin, Settings.wheelStepMax);
    if (next == wheelStep) return;
    _prefs.setNumber(Settings.wheelStepKey, next);
    notifyListeners();
  }

  // Tooltips -------------------------------------------------------------------------------------

  /// The pointer size tooltips go by, fixed in logical px; null = Automatic, from Windows. (The
  /// key and names say "distance": until 2026-12-04 the number was how far below the control a
  /// tooltip sat; a saved number now reads as the pointer's size, which it was set to match.)
  int? get tooltipDistanceOverride => _prefs.number(Settings.tooltipDistanceKey);

  bool get tooltipDistanceAutomatic => tooltipDistanceOverride == null;

  /// The step typed as [text], or null when it is not a number in the range.
  static int? parseTooltipDistance(String text) {
    final n = int.tryParse(text.trim());
    return n != null && n >= Settings.tooltipDistanceMin && n <= Settings.tooltipDistanceMax ? n : null;
  }

  /// Automatic: clear the override and follow the pointer size.
  void setTooltipDistanceAutomatic() {
    if (tooltipDistanceAutomatic) return;
    _prefs.clearSetting(Settings.tooltipDistanceKey);
    session.pointerSize.setOverride(null);
    notifyListeners();
  }

  /// Save a fixed distance typed as [text]; one out of the range is not saved.
  void typeTooltipDistance(String text) {
    final n = parseTooltipDistance(text);
    if (n != null) setTooltipDistance(n);
  }

  void setTooltipDistance(int logicalPx) {
    final next = logicalPx.clamp(Settings.tooltipDistanceMin, Settings.tooltipDistanceMax);
    if (next == tooltipDistanceOverride) return;
    _prefs.setNumber(Settings.tooltipDistanceKey, next);
    session.pointerSize.setOverride(next);
    notifyListeners();
  }

  /// What Automatic found, for the Settings hint.
  String get tooltipAutomaticHint => session.pointerSize.automaticLabel;

  /// Open `PLAN.md` in the editor in use, from the open repository when there is one; the error text,
  /// or null.
  Future<String?> testEditor() async {
    final root = session.repo?.root;
    try {
      await _editors.open(file: root == null ? 'PLAN.md' : '$root/PLAN.md');
      return null;
    } on EditorException catch (e) {
      return '$e';
    }
  }

  // Preview --------------------------------------------------------------------------------------

  /// Draw the first pages of a PDF in the Add and Ignore preview (takes effect when it is next opened).
  bool get renderPdf => _prefs.flag('previewPdf', fallback: false);

  void setRenderPdf(bool value) {
    _prefs.setFlag('previewPdf', value);
    notifyListeners();
  }

  // Crawl ----------------------------------------------------------------------------------------

  /// Levels the crawl goes down; 0: no limit.
  int get scanDepth => (_prefs.number(Settings.scanDepthKey) ?? RepoBrowser.depthDefault).clamp(0, 1 << 30);

  void setScanDepth(int depth) {
    final next = depth < 0 ? 0 : depth;
    if (next == scanDepth) return;
    _prefs.setNumber(Settings.scanDepthKey, next);
    onDepth?.call(next);
    notifyListeners();
  }

  /// Folders one crawl opens; 0: no limit.
  int get scanFolderLimit =>
      (_prefs.number(Settings.scanFolderLimitKey) ?? RepoBrowser.folderLimitDefault).clamp(0, 1 << 40);

  /// The folder limit a field's [text] means, or null when it is not a number of 0 or more.
  static int? parseScanFolderLimit(String text) {
    final n = int.tryParse(text.trim());
    return n != null && n >= 0 ? n : null;
  }

  /// A keystroke in the field: a valid number is saved, anything else is left for the field to flag.
  void typeScanFolderLimit(String text) {
    final n = parseScanFolderLimit(text);
    if (n != null) setScanFolderLimit(n);
  }

  void setScanFolderLimit(int folders) {
    final next = folders < 0 ? 0 : folders;
    if (next == scanFolderLimit) return;
    _prefs.setNumber(Settings.scanFolderLimitKey, next);
    onFolderLimit?.call(next);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
