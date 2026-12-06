import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../local/browser.dart';
import '../local/editors.dart';
import '../local/terminals.dart';
import '../state/prefs.dart' show RemotePick, Settings;
import '../state/settings.dart';
import 'error_view.dart';
import 'mode_rail.dart' show Mode, ModeText, RailState;
import 'nav_keys.dart';
import 'page_step.dart';
import 'theme.dart';
import 'widgets.dart';
import 'pointer_tooltip.dart';

/// The Settings mode, in three tabs ([SettingsTab]): how a project and its files open, what happens
/// to a file, and the window. Page: owns the keys and the fields' text; [SettingsState] does the work.
class SettingsView extends StatefulWidget {
  const SettingsView({super.key, required this.state, this.layout, this.onRail});

  final SettingsState state;

  /// The rail's order and hidden modes; the shell's instance, so a show updates the rail at once.
  final RailState? layout;

  /// Gives the keyboard to the mode rail (Left, Tab round the cycle).
  final VoidCallback? onRail;

  @override
  State<SettingsView> createState() => SettingsViewState();
}

class SettingsViewState extends State<SettingsView> {
  final focus = FocusNode(debugLabel: 'settings');
  final tabsFocus = FocusNode(debugLabel: 'settings tabs');
  final searchFocus = FocusNode(debugLabel: 'settings search');
  final _search = TextEditingController();

  // The fields' text belongs to the page, not to a tab: it survives a tab switch, unsaved.
  final _command = TextEditingController();
  late final _wheel = TextEditingController(text: '${st.wheelStep}');
  late final _folderLimit = TextEditingController(text: '${st.scanFolderLimit}');
  late final _tooltipDistance = TextEditingController(
    text: st.tooltipDistanceOverride?.toString() ?? '',
  );

  SettingsState get st => widget.state;

  /// On its own (tests) the view makes a state from the same prefs; the shell passes its own.
  late final RailState _layout = widget.layout ?? RailState(st.session.prefs);

  @override
  void initState() {
    super.initState();
    _command.text = st.savedEditor ?? '';
  }

  @override
  void dispose() {
    _pageScroll.dispose();
    focus.dispose();
    tabsFocus.dispose();
    searchFocus.dispose();
    _search.dispose();
    _command.dispose();
    _wheel.dispose();
    _folderLimit.dispose();
    _tooltipDistance.dispose();
    // Only the state the view made itself; the shell's belongs to the shell.
    if (widget.layout == null) _layout.dispose();
    super.dispose();
  }

  /// Tab from the rail: the tab row, the first stop; Shift+Tab: the page under it, the last one.
  void enterFromRail({required bool forward}) => (forward ? (st.searching ? searchFocus : tabsFocus) : focus).requestFocus();

  static bool _plainKeyDown(KeyEvent e) {
    final hw = HardwareKeyboard.instance;
    return e is! KeyUpEvent && !hw.isControlPressed && !hw.isAltPressed && !hw.isMetaPressed;
  }

  /// A text field of the page has the keyboard: Left and the letters are its own.
  static bool _typing() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    return ctx != null && (ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  /// The page as it scrolls: the open tab or the search results (one shows at a time).
  final _pageScroll = ScrollController();

  /// Up / Down (j / k) scroll the page by three lines, Shift ten, as a diff does; Page Up / Down a
  /// view less one line. The page has no cursor of its own: its fields and buttons are Tab stops.
  bool _scrollPage(KeyEvent e) {
    final line = T.body.fontSize! * (T.body.height ?? 1.3);
    final page = pageKey(e);
    if (page != null) {
      pagePane(_pageScroll, page, line);
      return true;
    }
    final nav = navKey(e);
    if (nav == null || !nav.vertical || !_pageScroll.hasClients) return false;
    final p = _pageScroll.position;
    _pageScroll.jumpTo((p.pixels + nav.delta * (nav.big ? 10 : 3) * line).clamp(p.minScrollExtent, p.maxScrollExtent));
    return true;
  }

  /// The page: Tab and Left go to the rail, Shift+Tab back to the tab row. `/` is the character, so
  /// `?` (the same key with Shift) goes on to the shell and opens Help.
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (!_plainKeyDown(e)) return KeyEventResult.ignored;
    if (!_typing() && _scrollPage(e)) return KeyEventResult.handled;
    if (!_typing() && e.character == '/') {
      searchFocus.requestFocus();
      return KeyEventResult.handled;
    }
    if (!_typing() && e.logicalKey == LogicalKeyboardKey.escape && st.searching) {
      clearSearch();
      return KeyEventResult.handled;
    }
    final tab = e.logicalKey == LogicalKeyboardKey.tab;
    if (tab && HardwareKeyboard.instance.isShiftPressed) {
      (st.searching ? searchFocus : tabsFocus).requestFocus();
      return KeyEventResult.handled;
    }
    if (!tab && (_typing() || navKey(e)?.dir != NavDir.left)) return KeyEventResult.ignored;
    widget.onRail?.call();
    return KeyEventResult.handled;
  }

  /// The tab row: Left and Right step the tabs, Tab goes on to the page, Shift+Tab to the rail.
  KeyEventResult _onTabsKey(FocusNode node, KeyEvent e) {
    if (!_plainKeyDown(e)) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.tab) {
      HardwareKeyboard.instance.isShiftPressed ? widget.onRail?.call() : focus.requestFocus();
      return KeyEventResult.handled;
    }
    final nav = navKey(e);
    if (nav == null || nav.vertical) return KeyEventResult.ignored;
    st.stepTab(nav.delta);
    return KeyEventResult.handled;
  }

  /// The search field: Down goes into the results, Escape clears the search (the open tab comes back).
  KeyEventResult _onSearchKey(FocusNode node, KeyEvent e) {
    if (!_plainKeyDown(e)) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      clearSearch();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowDown && st.searching) {
      focus.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Empty the field; the tabs come back on the tab that was open, and the keyboard goes to the page.
  void clearSearch() {
    _search.clear();
    st.setQuery('');
    focus.requestFocus();
  }

  void _pickTab(SettingsTab tab) {
    st.setTab(tab);
    tabsFocus.requestFocus();
  }

  void _saveCommand() => st.chooseEditor(_command.text);

  void _useDetected() {
    _command.clear();
    st.chooseEditor(null);
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focus,
    onKeyEvent: _onKey,
    child: ListenableBuilder(
      listenable: Listenable.merge([st, _layout, st.session.pointerSize]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PaneHeader(
            title: const Text('Settings'),
            trailing: [
              if (st.detecting) const Spinner(),
              IconAction(icon: Icons.refresh, tooltip: 'Look for editors and terminals again', onPressed: st.detect),
            ],
          ),
          _SearchField(
            controller: _search,
            focusNode: searchFocus,
            onKeyEvent: _onSearchKey,
            onChanged: st.setQuery,
          ),
          if (!st.searching)
            _SettingsTabBar(focusNode: tabsFocus, selected: st.tab, onKeyEvent: _onTabsKey, onPick: _pickTab),
          Expanded(child: _page()),
        ],
      ),
    ),
  );

  Widget _page() => st.searching ? _results() : _tabPage();

  Widget _tabPage() => ListView(
    key: ValueKey(st.tab), // each tab starts at its top
    controller: _pageScroll,
    padding: const EdgeInsets.symmetric(vertical: 8),
    children: [for (final e in SettingsState.entriesOf(st.tab)) ..._entry(e)],
  );

  /// The settings that match, from every tab, under the name of their tab.
  Widget _results() {
    final items = <Object>[];
    SettingsTab? last;
    for (final e in st.matches) {
      if (e.tab != last) items.add(e.tab);
      last = e.tab;
      items.add(e);
    }
    if (items.isEmpty) return _Note('No setting matches ${st.query.trim()}');
    return ListView.builder(
      key: const ValueKey('search results'),
      controller: _pageScroll,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: items.length,
      itemBuilder: (context, i) => switch (items[i]) {
        final SettingsTab t => _TabHeading(t.label.toUpperCase()),
        final SettingEntry e => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _entry(e)),
        _ => const SizedBox.shrink(),
      },
    );
  }

  List<Widget> _entry(SettingEntry e) {
    final q = st.queryWords;
    final head = _Section(e.title.toUpperCase(), e.description, query: q);
    return [head, ...switch (e.id) {
      SettingId.editor => _editor(),
      SettingId.terminal => _terminal(),
      SettingId.folders => [
        _Choice(label: 'File manager', query: q, on: !st.folderInEditor, onTap: () => st.setFolderInEditor(false)),
        _Choice(label: 'The editor', query: q, on: st.folderInEditor, onTap: () => st.setFolderInEditor(true)),
      ],
      SettingId.crawl => [_Depth(depth: st.scanDepth, onChange: st.setScanDepth)],
      SettingId.delete => [
        _Choice(label: 'To the trash', query: q, hint: 'the Recycle Bin, the Trash', on: st.deleteToTrash, onTap: () => st.setDeleteToTrash(true)),
        _Choice(label: 'For good', query: q, hint: 'no way back', on: !st.deleteToTrash, onTap: () => st.setDeleteToTrash(false)),
      ],
      SettingId.confirm => [
        _Choice(label: 'Ask first', query: q, hint: 'a dialog names what goes', on: st.confirmDelete, onTap: () => st.setConfirmDelete(true)),
        _Choice(label: 'At once', query: q, hint: 'no question', on: !st.confirmDelete, onTap: () => st.setConfirmDelete(false)),
      ],
      SettingId.preview => [
        _Choice(
          label: 'Draw the first pages of a PDF',
          query: q,
          hint: st.renderPdf ? 'on' : 'off: a sentence and an Open button',
          on: st.renderPdf,
          onTap: () => st.setRenderPdf(!st.renderPdf),
        ),
      ],
      SettingId.remotePick => [
        for (final p in RemotePick.values)
          _Choice(label: p.label, query: q, hint: p.hint, on: st.remotePick == p, onTap: () => st.setRemotePick(p)),
        _RepoOnly(value: st.remotePickOwn, onChanged: st.hasRepo ? st.setRemotePickOwn : null),
      ],
      SettingId.fetchRemotes => [
        _Choice(label: 'On', query: q, hint: 'remotes are fetched in the background', on: st.fetchRemotes, onTap: () => st.setFetchRemotes(true)),
        _Choice(label: 'Off', query: q, hint: 'only the fetch button fetches', on: !st.fetchRemotes, onTap: () => st.setFetchRemotes(false)),
        _RepoOnly(value: st.fetchRemotesOwn, onChanged: st.hasRepo ? st.setFetchRemotesOwn : null),
      ],
      SettingId.crawlLimit => [
        _NumberField(
          controller: _folderLimit,
          onChanged: st.typeScanFolderLimit,
          valid: (text) => SettingsState.parseScanFolderLimit(text) != null,
          range: '${RepoBrowser.folderLimitMin} to ${RepoBrowser.folderLimitMax}',
          suffix: 'folders',
          note: 'applies to the next crawl',
          width: 130,
        ),
      ],
      SettingId.wheel => [
        _NumberField(
          controller: _wheel,
          onChanged: st.typeWheelStep,
          valid: (text) => SettingsState.parseWheelStep(text) != null,
          range: '${Settings.wheelStepMin} to ${Settings.wheelStepMax}',
          suffix: 'rows',
        ),
      ],
      SettingId.tooltips => [_tooltips()],
      SettingId.modes => _modes(),
    }];
  }

  List<Widget> _editor() => [
    for (final o in st.editors)
      _EditorRow(
        option: o,
        inUse: o == st.editorInUse,
        // Clicking the one detection already picked is no change; any other row becomes the choice.
        onPick: o == st.editorInUse && st.savedEditor == null ? null : () => st.chooseEditor(o.command),
      ),
    _CommandField(controller: _command, onSave: _saveCommand, onDetected: _useDetected, custom: st.savedEditor != null, onTest: _test),
  ];

  List<Widget> _terminal() => [
    for (final t in st.terminals) _TerminalRow(option: t, inUse: t.id == st.terminalInUse?.id, onPick: () => st.chooseTerminal(t.id)),
    if (st.terminals.isEmpty) const _Note('No terminal found on PATH.'),
  ];

  Widget _tooltips() => _TooltipDistance(
    automatic: st.tooltipDistanceAutomatic,
    automaticHint: st.tooltipAutomaticHint,
    controller: _tooltipDistance,
    onAutomatic: () {
      _tooltipDistance.clear();
      st.setTooltipDistanceAutomatic();
    },
    onChanged: st.typeTooltipDistance,
  );

  List<Widget> _modes() => [
    if (_layout.hidden.isEmpty)
      const _Note('No mode is hidden.')
    else
      for (final m in _layout.order.where(_layout.hidden.contains)) _HiddenMode(mode: m, onShow: () => _layout.show(m)),
    _TrackRail(value: _layout.tracked, onChanged: _layout.project == null ? null : _layout.setTracked),
    _ResetRail(onPressed: _layout.reset),
  ];

  /// Test: open the repository's `PLAN.md` (or the app's) in the editor in use.
  Future<void> _test() async {
    final err = await st.testEditor();
    if (mounted) showActionError(context, err);
  }
}

/// The search field above the tabs: typing swaps the tabs for the matching settings.
class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.focusNode, required this.onKeyEvent, required this.onChanged});

  final TextEditingController controller;
  final FocusNode focusNode;
  final FocusOnKeyEventCallback onKeyEvent;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
    child: Tooltip(positionDelegate: pointerTooltipPosition, 
      message: 'Search every setting (/); Escape clears',
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: onKeyEvent,
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          style: T.body,
          mouseCursor: SystemMouseCursors.text,
          decoration: InputDecoration(
            hintText: 'Search settings',
            isDense: true,
            prefixIcon: const Icon(Icons.search, size: 16, color: C.muted),
            prefixIconConstraints: const BoxConstraints(minWidth: 30, minHeight: 20),
            suffixIcon: ClearButton(controller: controller, onCleared: onChanged),
            suffixIconConstraints: ClearButton.constraints,
          ),
        ),
      ),
    ),
  );
}

/// The row of tabs under the header: one focus stop for the whole row, a button per tab.
class _SettingsTabBar extends StatelessWidget {
  const _SettingsTabBar({required this.focusNode, required this.selected, required this.onKeyEvent, required this.onPick});

  final FocusNode focusNode;
  final SettingsTab selected;
  final FocusOnKeyEventCallback onKeyEvent;
  final ValueChanged<SettingsTab> onPick;

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focusNode,
    onKeyEvent: onKeyEvent,
    child: Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        color: C.surface,
        border: Border(bottom: BorderSide(color: C.border)),
      ),
      child: ListenableBuilder(listenable: focusNode, builder: (context, _) => _tabs()),
    ),
  );

  Widget _tabs() => Row(
    spacing: 4,
    children: [
      for (final t in SettingsTab.values)
        _TabButton(tab: t, selected: t == selected, focused: focusNode.hasFocus, onTap: () => onPick(t)),
    ],
  );
}

/// One tab: lit when it is open, with an accent border while the tab row has the keyboard.
class _TabButton extends StatelessWidget {
  const _TabButton({required this.tab, required this.selected, required this.focused, required this.onTap});

  final SettingsTab tab;
  final bool selected, focused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    selected: selected,
    child: Tooltip(positionDelegate: pointerTooltipPosition, 
      message: tab.holds,
      child: InkWell(
        canRequestFocus: false, // the row is the stop, not each tab
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(4),
        onTap: onTap,
        child: _label(),
      ),
    ),
  );

  Widget _label() => Container(
    height: 26,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: selected ? C.surface2 : null,
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: selected && focused ? C.accent : (selected ? C.border : Colors.transparent)),
    ),
    child: Text(tab.label, style: T.small.copyWith(color: selected ? C.text : C.muted)),
  );
}

/// "Track the rail arrangement for this project separately": the box and its text are one tap
/// target. Disabled ([onChanged] null) without a project.
class _TrackRail extends StatelessWidget {
  const _TrackRail({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  static const label = 'Track the rail arrangement for this project separately';

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 14, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          container: true, // its own node, so the tooltip's bubble keeps its parent
          child: Tooltip(positionDelegate: pointerTooltipPosition, 
            message: enabled
                ? 'This project keeps its own order and hidden modes; off: the one arrangement of every project'
                : 'Open a project to give it its own rail',
            child: InkWell(
              mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
              borderRadius: BorderRadius.circular(4),
              onTap: enabled ? () => onChanged!(!value) : null,
              child: _box(enabled),
            ),
          ),
        ),
      ),
    );
  }

  Widget _box(bool enabled) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Checkbox(
        value: value,
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onChanged: enabled ? (v) => onChanged!(v ?? false) : null,
      ),
      Text(label, style: T.small.copyWith(color: enabled ? C.text : C.faint)),
      const SizedBox(width: 6),
    ],
  );
}

/// "for this repository only" under a setting: ticked, the open repository keeps its own value;
/// unticked, it follows the global one. The box and its text are one tap target. Disabled
/// ([onChanged] null) without a repository.
class _RepoOnly extends StatelessWidget {
  const _RepoOnly({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  static const label = 'for this repository only';

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 14, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          container: true, // its own node, so the tooltip's bubble keeps its parent
          child: Tooltip(positionDelegate: pointerTooltipPosition, 
            message: enabled
                ? 'Ticked: this repository keeps its own choice; unticked: it follows the one for every repository'
                : 'Open a repository to give it its own choice',
            child: InkWell(
              mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
              borderRadius: BorderRadius.circular(4),
              onTap: enabled ? () => onChanged!(!value) : null,
              child: _box(enabled),
            ),
          ),
        ),
      ),
    );
  }

  Widget _box(bool enabled) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Checkbox(
        value: value,
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onChanged: enabled ? (v) => onChanged!(v ?? false) : null,
      ),
      Text(label, style: T.small.copyWith(color: enabled ? C.text : C.faint)),
      const SizedBox(width: 6),
    ],
  );
}

/// Puts the rail back as it was at first (the project's own arrangement while it is tracked).
class _ResetRail extends StatelessWidget {
  const _ResetRail({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Tooltip(positionDelegate: pointerTooltipPosition, 
        message: 'The default order, with every mode shown (this project\'s own rail while it is tracked)',
        child: SmallButton('Reset the rail', onPressed: onPressed),
      ),
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.hint, {this.query = const []});

  final String title, hint;

  /// Words of the settings search to mark in the title and the hint.
  final List<String> query;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [_marked(title, T.section, query), _marked(hint, T.tiny, query)],
    ),
  );
}

/// The name of a tab over its settings in the search results.
class _TabHeading extends StatelessWidget {
  const _TabHeading(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
    child: Text(name, style: T.small.copyWith(color: C.accent, fontWeight: FontWeight.bold)),
  );
}

/// [text] as a plain `Text`, or with the words of the search marked as in Help (a word of the query that
/// starts a word of the text marks that start).
Widget _marked(String text, TextStyle style, List<String> query, {TextOverflow? overflow}) {
  if (query.isEmpty) return Text(text, style: style, overflow: overflow);
  return Text.rich(TextSpan(children: markedSpans(text, query)), style: style, overflow: overflow);
}

/// The spans of [text] with the start of every word that starts with a word of [query] marked.
List<InlineSpan> markedSpans(String text, List<String> query) {
  final out = <InlineSpan>[];
  var from = 0;
  for (final m in RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(text)) {
    final word = m[0]!.toLowerCase();
    var len = 0;
    for (final q in query) {
      if (word.startsWith(q) && q.length > len) len = q.length;
    }
    if (len == 0) continue;
    if (m.start > from) out.add(TextSpan(text: text.substring(from, m.start)));
    out.add(TextSpan(text: text.substring(m.start, m.start + len), style: const TextStyle(backgroundColor: C.found)));
    from = m.start + len;
  }
  if (from < text.length) out.add(TextSpan(text: text.substring(from)));
  return out;
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4), child: Text(text, style: T.small));
}

/// A hidden mode in Settings: the icon and the name, and a click anywhere shows it again on the rail.
class _HiddenMode extends StatelessWidget {
  const _HiddenMode({required this.mode, required this.onShow});

  final Mode mode;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) => Tooltip(positionDelegate: pointerTooltipPosition, 
    message: 'Put ${mode.label} back on the rail',
    child: HoverRow(
      onTap: onShow,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      child: Row(
        children: [
          Icon(mode.icon, size: 15, color: C.muted),
          const SizedBox(width: 8),
          Text(mode.label, style: T.body),
          const Spacer(),
          Text('Show', style: T.small.copyWith(color: C.accent)),
        ],
      ),
    ),
  );
}

/// A radio row: a mark, a label and a hint line.
class _Choice extends StatelessWidget {
  const _Choice({required this.label, required this.on, required this.onTap, this.hint = '', this.query = const []});

  final String label, hint;

  /// Words of the settings search to mark in the label.
  final List<String> query;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => HoverRow(
    onTap: onTap,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
    child: Row(
      children: [
        Icon(on ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 15, color: on ? C.accent : C.muted),
        const SizedBox(width: 8),
        _marked(label, T.body, query),
        const SizedBox(width: 10),
        Expanded(child: Text(hint, style: T.tiny, overflow: TextOverflow.ellipsis)),
      ],
    ),
  );
}

/// A detected editor; the one in use is marked, and a click on another row makes it the choice.
class _EditorRow extends StatelessWidget {
  const _EditorRow({required this.option, required this.inUse, this.onPick});

  final EditorOption option;
  final bool inUse;

  /// Use this editor; null for the one already in use.
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) => Tooltip(positionDelegate: pointerTooltipPosition, 
    message: inUse ? 'The editor in use' : 'Use ${option.label}',
    child: _Choice(label: option.label, on: inUse, hint: option.command, onTap: onPick),
  );
}

class _TerminalRow extends StatelessWidget {
  const _TerminalRow({required this.option, required this.inUse, required this.onPick});

  final TerminalOption option;
  final bool inUse;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) => Tooltip(positionDelegate: pointerTooltipPosition, 
    message: 'Use ${option.label} for the terminal button',
    child: _Choice(label: option.label, on: inUse, hint: option.exe, onTap: onPick),
  );
}

/// The user's own editor command, with `{file}` and `{line}`, and a Test button that opens PLAN.md.
class _CommandField extends StatelessWidget {
  const _CommandField({
    required this.controller,
    required this.onSave,
    required this.onDetected,
    required this.custom,
    required this.onTest,
  });

  final TextEditingController controller;
  final VoidCallback onSave, onDetected, onTest;
  final bool custom;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            style: T.body,
            decoration: const InputDecoration(hintText: 'Your own command, e.g.  code --goto {file}:{line}'),
            onSubmitted: (_) => onSave(),
          ),
        ),
        const SizedBox(width: 8),
        SmallButton('Save', primary: true, onPressed: onSave),
        const SizedBox(width: 6),
        Tooltip(positionDelegate: pointerTooltipPosition, message: 'Open PLAN.md in this editor', child: SmallButton('Test', onPressed: onTest)),
        const SizedBox(width: 6),
        if (custom) SmallButton('Use the detected one', onPressed: onDetected),
      ],
    ),
  );
}

/// The wheel step, saved as it is typed; a value out of range says so and is not saved (as in
/// Purrage's Settings). The text is the page's, and the error follows from it, so both are still
/// there when the tab is opened again.
class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.controller,
    required this.onChanged,
    required this.valid,
    required this.range,
    required this.suffix,
    this.note,
    this.width = 90,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool Function(String text) valid;

  /// The allowed range, as shown beside the field and in its error.
  final String range;
  final String suffix;
  final String? note;
  final double width;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: width,
          child: ValueListenableBuilder(valueListenable: controller, builder: (context, value, _) => _field(value.text)),
        ),
        const SizedBox(width: 10),
        Text(note == null ? 'range $range' : 'range $range; $note', style: T.tiny),
      ],
    ),
  );

  Widget _field(String text) => TextField(
    controller: controller,
    onChanged: onChanged,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    style: T.body,
    decoration: InputDecoration(
      suffixText: suffix,
      errorText: valid(text) ? null : range,
    ),
  );
}

/// The pointer size tooltips go by: Automatic (from Windows) or a fixed logical px.
class _TooltipDistance extends StatelessWidget {
  const _TooltipDistance({
    required this.automatic,
    required this.automaticHint,
    required this.controller,
    required this.onAutomatic,
    required this.onChanged,
  });

  final bool automatic;
  final String automaticHint;
  final TextEditingController controller;
  final VoidCallback onAutomatic;
  final ValueChanged<String> onChanged;

  static const _range = '${Settings.tooltipDistanceMin} to ${Settings.tooltipDistanceMax}';

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Choice(label: 'Automatic', hint: automaticHint, on: automatic, onTap: onAutomatic),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 90,
              child: ValueListenableBuilder(
                valueListenable: controller,
                builder: (context, value, _) => _field(value.text),
              ),
            ),
            const SizedBox(width: 10),
            Text(automatic ? 'type a number for a fixed pointer size' : 'range $_range px', style: T.tiny),
          ],
        ),
      ),
    ],
  );

  Widget _field(String text) {
    final empty = text.trim().isEmpty;
    final err = !automatic && !empty && SettingsState.parseTooltipDistance(text) == null;
    return TextField(
      controller: controller,
      onChanged: onChanged,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      style: T.body,
      decoration: InputDecoration(
        suffixText: 'px',
        hintText: 'fixed',
        errorText: err ? _range : null,
      ),
    );
  }
}

/// The crawl depth as a small stepper.
class _Depth extends StatelessWidget {
  const _Depth({required this.depth, required this.onChange});

  final int depth;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
    child: Row(
      children: [
        IconAction(icon: Icons.remove, tooltip: 'One level less', onPressed: depth > RepoBrowser.depthMin ? () => onChange(depth - 1) : null),
        SizedBox(width: 36, child: Center(child: Text('$depth', style: T.body))),
        IconAction(icon: Icons.add, tooltip: 'One level more', onPressed: depth < RepoBrowser.depthMax ? () => onChange(depth + 1) : null),
        const SizedBox(width: 8),
        Text('levels (${RepoBrowser.depthMin}–${RepoBrowser.depthMax}); applies to the next crawl', style: T.tiny),
      ],
    ),
  );
}
