import 'dart:async';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../backend/models.dart';
import '../state/branch_picker.dart';
import '../state/picker_focus.dart';
import '../state/session.dart';
import 'error_view.dart' show logNote;
import 'focus_restore.dart';
import 'reveal.dart';
import 'theme.dart';
import 'widgets.dart';
import 'pointer_tooltip.dart';

/// Loads the remotes and their branches when the list opens (`RepoBackend.remoteBranches`).
typedef RemoteLoader = Future<RemoteBranches> Function();

/// Fetches one remote, or all of them (`RepoBackend.fetch`).
typedef RemoteFetcher = Future<FetchResult> Function({String? remote});

/// The session's backend as the picker's loader and fetcher; none (or a failing call) shows local
/// branches only.
RemoteLoader remoteLoaderOf(Session s) =>
    () => s.backend!.remoteBranches();

RemoteFetcher remoteFetcherOf(Session s) =>
    ({String? remote}) => s.backend!.fetch(remote: remote);

/// The branch picker (ops-remote-branches): a field over a list with the local branches, then a
/// section per remote, collapsed. It takes a revision git accepts, filters as you type, and when the
/// filter leaves one local branch, picks it and moves the focus to [next]. See [BranchPickerState]
/// for the rows.
///
/// The keyboard stays in the field, which is [BranchPicker.focus]; the list has a position of its own.
/// Down opens the list, and with it open Down moves into it, on the first row; Down and Up step
/// through the rows, showing each branch in the field, as an autocomplete drop-down does (the list
/// keeps filtering on what was typed). Up from the first returns to the field with its text back,
/// Enter or Space picks the row (on a remote's header: opens or closes it), Right and Left on a
/// header open and close it, F5 fetches the remote under the cursor (all of them elsewhere), Escape
/// closes the list and puts the text back, and typing edits the row the field shows.
class BranchPicker extends StatefulWidget {
  const BranchPicker({
    super.key,
    this.label,
    required this.value,
    required this.names,
    this.merged = const {},
    this.tags = const {},
    required this.focus,
    required this.onPick,
    this.next,
    this.leave,
    this.mode = PickMode.pick,
    this.fold = false,
    this.openList,
    this.loadRemotes,
    this.fetchRemotes,
    this.onPickRemote,
    this.onTicked,
    this.ticks = const {},
    this.valueRemote = false,
    this.onPickAt,
  });

  /// The width of the label column; the swap button and the merge actions line up with it.
  static const double labelWidth = 38;

  /// The label in front of the field; null: no label column (the branch switcher of Changes).
  final String? label;
  final String? value;
  final List<String> names;

  /// Names already merged into the other side: the list shows them struck through.
  final Set<String> merged;

  /// Which of [names] are tags: the list marks them with a tag's icon.
  final Set<String> tags;
  final PickerFocusNode focus;
  final FocusNode? next;

  /// Where Escape goes when the list is already closed (a labelled mode pane). Defaults to [next].
  /// Never bare-unfocus: that lands on the unlabeled modal scope (see [restoreModeFocus]).
  final FocusNode? leave;

  /// A revision was picked (a local branch, or a remote one by its full name in [PickMode.pick]).
  final ValueChanged<String> onPick;

  /// Instead of [onPick]: also says whether the pick was a remote branch, so a local branch named
  /// `origin/x` and the remote `origin/x` stay apart. [valueRemote]: [value] is a remote branch.
  final void Function(String rev, bool remote)? onPickAt;
  final bool valueRemote;

  /// [PickMode.act] only takes listed branches, and only by Enter or a click: any other revision is
  /// refused, and typing alone never picks (a pick there switches branches). [PickMode.tick] ticks.
  final PickMode mode;

  /// Whether a remote branch that is some local branch's upstream has no row of its own.
  final bool fold;

  /// Notifies when the list of branches should open with the keyboard in the field (a shortcut).
  final Listenable? openList;

  /// The remotes' branches, read each time the list opens; null: only local branches.
  final RemoteLoader? loadRemotes;

  /// F5 and the fetch button; null: neither.
  final RemoteFetcher? fetchRemotes;

  /// A remote branch was picked in [PickMode.act] (in [PickMode.pick] it goes to [onPick]).
  final ValueChanged<RemoteBranch>? onPickRemote;

  /// The ticked rows changed ([PickMode.tick]): their names, local ones and full remote ones.
  final ValueChanged<Set<String>>? onTicked;

  /// What is ticked when the picker opens ([PickMode.tick]); refs not in the list stay ticked.
  final Set<String> ticks;

  @override
  State<BranchPicker> createState() => _BranchPickerState();
}

class _BranchPickerState extends State<BranchPicker> {
  final _text = TextEditingController();
  late final BranchPickerState _s;
  Timer? _auto;

  /// Whether the list is open: typing opens it, Down or a click opens and closes it, Escape closes.
  bool _open = false;

  /// Whether the keyboard is in the list (the row at the state's cursor is the one the keys act on).
  bool _inList = false;

  bool _loading = false, _fetching = false;

  /// What the field held when the keyboard went into the list: the list keeps filtering on it while
  /// the field shows the row the keyboard is on, and Up past the first row or Escape puts it back.
  TextEditingValue _query = TextEditingValue.empty;

  /// The drop-down's scroll, and the key of its highlighted row, to keep that row in view.
  final _listScroll = ScrollController();
  final _hiKey = GlobalKey();

  bool get _strict => widget.mode == PickMode.act;

  @override
  void initState() {
    super.initState();
    _s = BranchPickerState(mode: widget.mode, fold: widget.fold, names: widget.names);
    _s.ticked.addAll(widget.ticks);
    _text.text = widget.value ?? '';
    _attach(widget.focus);
    widget.openList?.addListener(_onOpenList);
  }

  @override
  void didUpdateWidget(BranchPicker old) {
    super.didUpdateWidget(old);
    if (old.focus != widget.focus) {
      _detach(old.focus);
      _attach(widget.focus);
    }
    if (old.openList != widget.openList) {
      old.openList?.removeListener(_onOpenList);
      widget.openList?.addListener(_onOpenList);
    }
    if (!widget.focus.hasFocus && _text.text != (widget.value ?? '')) _text.text = widget.value ?? '';
    _s.names = widget.names;
    // Tags that arrive or leave while the keyboard is here: an open list reads its rows again
    // (after the frame: changing the text during a build is not allowed).
    if (!setEquals(old.tags, widget.tags)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _open) _repokeText();
      });
    }
  }

  @override
  void dispose() {
    _auto?.cancel();
    _detach(widget.focus);
    widget.openList?.removeListener(_onOpenList);
    _s.dispose();
    _text.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  void _attach(PickerFocusNode f) {
    f.listHasFocus = () => _inList;
    f.onKeyEvent = _onKey;
    f.addListener(_onFocus);
  }

  void _detach(PickerFocusNode f) {
    f.removeListener(_onFocus);
    if (f.onKeyEvent == _onKey) f.onKeyEvent = null;
    f.listHasFocus = null;
  }

  /// The field's focus changed. On the field it selects the text, as a text field does when it gets
  /// the keyboard. Out of the picker the list closes and the text goes back to the value.
  void _onFocus() {
    if (widget.focus.hasPrimaryFocus) {
      _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
      _repokeText(); // the list shows what _open says now, not what it showed before
      return;
    }
    if (widget.focus.hasFocus) return;
    _auto?.cancel();
    _open = false;
    _inList = false;
    _text.text = widget.value ?? '';
    _repokeText();
  }

  /// Whether the text is what the picker shows when it just got the keyboard (the current value).
  bool _untouched(String q) => q == (widget.value ?? '');

  /// The rows for [q]: the filter is off while the text is the current value.
  List<PickRow> _filter(String q) {
    _s.names = widget.names;
    _s.setQuery(_untouched(q) ? '' : q);
    return _s.rows;
  }

  /// The branches (not the headers) among [rows].
  Iterable<PickRow> _branches(List<PickRow> rows) => rows.where((r) => r is! HeaderRow);

  /// The rows the list shows for [text]: none while the list is closed. While the keyboard is in
  /// the list the field shows a row, and the list stays on what was typed.
  List<PickRow> _optionsFor(String text) => _open ? _filter(_inList ? _query.text : text) : const <PickRow>[];

  /// A revision typed or listed by name; a remote branch goes the way its row does.
  /// [remote]: the row picked is a remote branch's; null for typed text, where a listed local name wins.
  void _pickText(String v, {bool? remote}) {
    _auto?.cancel();
    final rev = v.trim();
    if (rev.isEmpty || (_strict && !_s.knows(rev))) return;
    final branch = widget.names.contains(rev) ? null : _s.remoteBranch(rev);
    if (branch != null && _strict) return _pickRemote(branch);
    _leave(rev);
    final isRemote = remote ?? branch != null;
    if (rev != widget.value || isRemote != widget.valueRemote) {
      widget.onPickAt != null ? widget.onPickAt!(rev, isRemote) : widget.onPick(rev);
    }
    _handOn();
  }

  void _pickRemote(RemoteBranch b) {
    _auto?.cancel();
    _leave(widget.value ?? '');
    widget.onPickRemote?.call(b);
    _handOn();
  }

  void _leave(String text) {
    _open = false;
    _inList = false;
    _text.text = text;
    // RawAutocomplete only rebuilds options when the text changes; a pick of the row already
    // shown in the field would leave the overlay up without a repoke (unfocus used to hide it).
    _repokeText();
  }

  /// The pick is done: the keyboard moves to [BranchPicker.next], else [BranchPicker.leave].
  void _handOn() => restoreModeFocus(widget.next ?? widget.leave);

  /// Escape with the list closed: a labelled mode node, never the unlabeled modal scope.
  void _leaveKeyboard() => restoreModeFocus(widget.leave ?? widget.next);

  /// What a click or Enter does with a row.
  void _pickRow(PickRow row) {
    switch (row) {
      case HeaderRow(:final remote):
        _s.toggle(remote);
        _refresh();
      case LocalRow(:final name):
        _tickOr(row, () => _pickText(name, remote: false));
      case RemoteRow(:final branch):
        _tickOr(row, () => widget.mode == PickMode.act ? _pickRemote(branch) : _pickText(branch.full, remote: true));
    }
  }

  void _tickOr(PickRow row, VoidCallback pick) {
    if (widget.mode != PickMode.tick) return pick();
    _s.toggleTick(row);
    widget.onTicked?.call({..._s.ticked});
    _refresh();
  }

  void _refresh() {
    _repokeText();
    setState(() {});
  }

  /// Typing: the list opens on the filter, and when the filter leaves one local branch, it is picked
  /// after a short pause, so a fast typist's next keys don't land in the next picker.
  void _changed(String q) {
    final wasOpen = _open;
    _open = true;
    _inList = false;
    _s.cursor = 0;
    // RawAutocomplete read the options before this callback opened the list: read them again.
    if (!wasOpen) {
      _repokeText();
      _loadRemotes();
    }
    _auto?.cancel();
    final hits = _branches(_filter(q)).toList();
    if (_strict || widget.mode == PickMode.tick || hits.length != 1 || hits.single is! LocalRow || q.trim().isEmpty) return;
    final name = hits.single.text!;
    _auto = Timer(const Duration(milliseconds: 150), () {
      if (mounted && widget.focus.hasPrimaryFocus && _branches(_filter(_text.text)).length == 1) _pickText(name);
    });
  }

  /// Enter: a revision that matches no branch (sha, tag, HEAD~3) is taken as typed; otherwise
  /// the row the list is on.
  void _submit(String v) {
    if (widget.mode == PickMode.tick) return;
    final known = _s.knows(v.trim());
    final asTyped = _strict ? known : _untouched(v) || _branches(_filter(v)).isEmpty || known;
    if (asTyped) {
      _pickText(v);
    } else if (!(_strict && _branches(_filter(v)).isEmpty)) {
      _pickHighlighted(v);
    }
  }

  /// Picks the row the list is on, if the list shows.
  void _pickHighlighted(String text) {
    final rows = _optionsFor(text);
    if (rows.isEmpty) return;
    _pickRow(rows[_s.cursor.clamp(0, rows.length - 1)]);
  }

  /// Escape: the list closes and the text stays. Typing or Down opens it again.
  void _close() {
    _inList = false;
    _open = false;
    _repokeText();
  }

  /// Escape in the field, when the list is not in the keys' way: closes an open list, else leaves
  /// the picker for a labelled mode node ([leave] / [next]).
  void _escape() {
    if (_open) {
      _close();
    } else {
      _leaveKeyboard();
    }
  }

  /// The keys of the field, which keeps the keyboard in both states (see the class comment).
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (!_noModifier()) return KeyEventResult.ignored;
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.f5 && widget.fetchRemotes != null) {
      if (e is KeyDownEvent) _fetch(_inList ? _s.remoteAtCursor : null);
      return KeyEventResult.handled;
    }
    final rows = _optionsFor(_text.text);
    if (!_inList) {
      if (key != LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
      if (!_open) {
        _open = true;
        _repokeText();
        _loadRemotes();
      }
      if (_optionsFor(_text.text).isNotEmpty) _enterList(); // the top row, opened or not
      return KeyEventResult.handled;
    }
    return _onListKey(e, key, rows);
  }

  /// The keys while the keyboard is in the list.
  KeyEventResult _onListKey(KeyEvent e, LogicalKeyboardKey key, List<PickRow> rows) {
    final row = rows.isEmpty ? null : rows[_s.cursor.clamp(0, rows.length - 1)];
    if (key == LogicalKeyboardKey.arrowDown) {
      _moveTo(_s.cursor + 1, rows);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      if (_s.cursor == 0) {
        _leaveList();
      } else {
        _moveTo(_s.cursor - 1, rows);
      }
    } else if (row is HeaderRow && (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.arrowLeft)) {
      _s.setOpen(row.remote, key == LogicalKeyboardKey.arrowRight);
      _refresh();
    } else if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter || key == LogicalKeyboardKey.space) {
      if (row == null) {
        _leaveList();
      } else {
        _pickRow(row);
      }
    } else if (key == LogicalKeyboardKey.escape) {
      _leaveList();
      _close();
    } else {
      final c = e.character;
      final edits = key == LogicalKeyboardKey.backspace || key == LogicalKeyboardKey.delete;
      if (!edits && (c == null || c.length != 1 || c.trim().isEmpty)) return KeyEventResult.ignored;
      // Typing goes on from the row the field shows, as in an autocomplete drop-down.
      _keepItem();
      return KeyEventResult.ignored; // the field takes the key
    }
    return KeyEventResult.handled;
  }

  /// Down from the field: the keyboard goes to the list's top row, and the field shows it.
  void _enterList() {
    _query = _text.value;
    _inList = true;
    _moveTo(0, _optionsFor(_query.text));
  }

  /// The keyboard goes to row [i]: it is highlighted, shown in the field and scrolled into view.
  /// A header has no name to show: the field keeps what was typed.
  void _moveTo(int i, List<PickRow> rows) {
    final at = i.clamp(0, rows.length - 1);
    _s.cursor = at;
    final name = rows[at].text;
    _text.value = name == null ? _query : TextEditingValue(text: name, selection: TextSelection.collapsed(offset: name.length));
    setState(() {});
    revealIndex(_listScroll, _hiKey, at);
  }

  /// Up past the first row: back in the field, with what it held before the list.
  void _leaveList() {
    if (_inList) _text.value = _query;
    _inList = false;
    setState(() {});
  }

  /// A key that edits while in the list: the field keeps the row it shows and the key edits that.
  void _keepItem() {
    _inList = false;
    setState(() {});
  }

  /// The remotes' branches, for the sections; a failure leaves the list without them.
  Future<void> _loadRemotes() async {
    final load = widget.loadRemotes;
    if (load == null || _loading) return;
    _loading = true;
    RemoteBranches r;
    try {
      r = await load();
    } catch (_) {
      r = RemoteBranches.none();
    }
    _loading = false;
    if (!mounted) return;
    _s.setRemotes(r);
    if (_open) _refresh();
  }

  /// F5 and the button: fetch [remote] (null: all), say quietly what failed, read the list again.
  Future<void> _fetch(String? remote) async {
    final fetch = widget.fetchRemotes;
    if (fetch == null || _fetching) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _fetching = true);
    String? problem;
    try {
      final r = await fetch(remote: remote);
      if (r.failed.isNotEmpty) problem = 'Fetch failed: ${r.failed.entries.map((e) => '${e.key} (${e.value})').join(', ')}';
    } catch (_) {
      problem = 'Fetch failed';
    }
    if (!mounted) return;
    setState(() => _fetching = false);
    if (problem != null) {
      logNote(context, problem, failure: true);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(problem), duration: const Duration(seconds: 3)));
    }
    await _loadRemotes();
  }

  Widget _itemFor(int i, List<PickRow> rows) {
    final on = _inList && i == _s.cursor;
    final key = on ? _hiKey : null;
    void tap() => _pickRow(rows[i]);
    return switch (rows[i]) {
      HeaderRow h => _SectionHeader(key: key, row: h, selected: on, onTap: tap),
      LocalRow l => _BranchOption(
        key: key,
        name: l.name,
        trailing: _trackText(l.track),
        merged: widget.merged.contains(l.name),
        tag: widget.tags.contains(l.name),
        ticked: widget.mode == PickMode.tick ? _s.ticked.contains(_s.tickKey(l)) : null,
        selected: on,
        onTap: tap,
        tip: _tipFor(l.name, merged: widget.merged.contains(l.name), tag: widget.tags.contains(l.name)),
      ),
      RemoteRow r => _BranchOption(
        key: key,
        name: r.branch.name,
        full: r.branch.full,
        trailing: r.upstreamOf == null ? null : 'upstream of ${r.upstreamOf}',
        remote: true,
        ticked: widget.mode == PickMode.tick ? _s.ticked.contains(r.branch.full) : null,
        selected: on,
        onTap: tap,
        tip: _tipFor(r.branch.full, remote: true),
      ),
    };
  }

  /// A row's tooltip: what a click on it does in this picker.
  String _tipFor(String name, {bool remote = false, bool merged = false, bool tag = false}) {
    final what = tag ? 'the tag $name' : name;
    return switch (widget.mode) {
      PickMode.tick => 'Tick or untick $what: the graph shows the ticked branches',
      PickMode.act => remote ? 'Check out $name' : 'Switch to $name',
      PickMode.pick when merged => '$name: already merged into base',
      PickMode.pick => widget.label == null ? 'Pick $what' : 'Pick $what as ${widget.label}',
    };
  }

  /// `↑2 ↓1`, `gone`, or nothing for a branch in step with its upstream (or without one).
  static String? _trackText(Track? t) {
    if (t == null) return null;
    if (t.gone) return 'gone';
    final parts = [if (t.ahead > 0) '↑${t.ahead}', if (t.behind > 0) '↓${t.behind}'];
    return parts.isEmpty ? null : parts.join(' ');
  }

  void _onOpenList() {
    widget.focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _open = true;
      _repokeText();
      _loadRemotes();
    });
  }

  /// A click on the field opens the list of all branches, or closes it when it is open. The list
  /// follows the text, which RawAutocomplete only re-reads when the text changes, so the text is
  /// changed and put back.
  void _toggleList() {
    _inList = false;
    _open = !_open;
    _repokeText();
    if (_open) _loadRemotes();
  }

  void _repokeText() {
    final v = _text.value;
    _text.value = v.copyWith(text: '${v.text} ');
    _text.value = v;
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (widget.label != null) SizedBox(width: BranchPicker.labelWidth, child: Text(widget.label!, style: T.tiny)),
      Expanded(
        child: RawAutocomplete<PickRow>(
          textEditingController: _text,
          focusNode: widget.focus,
          optionsBuilder: (v) => _optionsFor(v.text),
          displayStringForOption: (r) => r.text ?? _text.text,
          onSelected: _pickRow,
          fieldViewBuilder: (context, controller, fieldFocus, fieldSubmit) => _BranchField(
            controller: controller,
            focus: widget.focus,
            onChanged: _changed,
            onSubmitted: _submit,
            onCancel: _escape,
            onTap: _toggleList,
          ),
          optionsViewBuilder: (context, onSelected, options) {
            final rows = options.toList();
            return _BranchOptions(
              count: rows.length,
              scroll: _listScroll,
              itemBuilder: (context, i) => _itemFor(i, rows),
              fetch: widget.fetchRemotes == null ? null : _FetchButton(busy: _fetching, onTap: () => _fetch(null)),
            );
          },
        ),
      ),
    ],
  );
}

class _BranchField extends StatelessWidget {
  const _BranchField({
    required this.controller,
    required this.focus,
    required this.onChanged,
    required this.onSubmitted,
    required this.onCancel,
    required this.onTap,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onChanged, onSubmitted;
  final VoidCallback onCancel, onTap;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {const SingleActivator(LogicalKeyboardKey.escape): onCancel},
    child: ClearOnAltX(
      controller: controller,
      onCleared: onChanged,
      child: TextField(
        controller: controller,
        focusNode: focus,
        style: T.body,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.call_split, size: 13, color: C.muted),
          prefixIconConstraints: const BoxConstraints(minWidth: 28),
          suffixIcon: ClearButton(controller: controller, onCleared: onChanged),
          suffixIconConstraints: ClearButton.constraints,
          hintText: 'branch, tag or sha',
        ),
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        onTap: onTap,
      ),
    ),
  );
}

/// No Ctrl, Alt or Meta: the keys a picker takes are the plain ones.
bool _noModifier() {
  final hw = HardwareKeyboard.instance;
  return !(hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed);
}

/// The drop-down under a picker: a box of rows, built one by one, with the fetch button on top.
class _BranchOptions extends StatelessWidget {
  const _BranchOptions({required this.count, required this.scroll, required this.itemBuilder, this.fetch});

  final int count;
  final ScrollController scroll;
  final IndexedWidgetBuilder itemBuilder;
  final Widget? fetch;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: Material(
      color: C.surface2,
      elevation: 6,
      borderRadius: BorderRadius.circular(5),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 280, maxWidth: 240),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?fetch,
            Flexible(
              child: ListView.builder(
                controller: scroll,
                padding: const EdgeInsets.symmetric(vertical: 4),
                shrinkWrap: true,
                itemCount: count,
                itemBuilder: itemBuilder,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// Atoms -------------------------------------------------------------------------------------------

/// The fetch-all button at the top of the list. It never takes the focus: the field keeps the keys.
class _FetchButton extends StatelessWidget {
  const _FetchButton({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Tooltip(positionDelegate: pointerTooltipPosition, 
      message: 'Fetch every remote (F5)',
      waitDuration: const Duration(milliseconds: 600),
      child: InkWell(
        canRequestFocus: false,
        mouseCursor: SystemMouseCursors.click,
        onTap: busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: SelectionContainer.disabled(
            child: Row(
              children: [
                const Icon(Icons.sync, size: 13, color: C.muted),
                const SizedBox(width: 6),
                Text(busy ? 'fetching…' : 'Fetch all', style: T.small),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// A remote's header: its name and how many branches match; its URL in the tooltip.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({super.key, required this.row, required this.selected, required this.onTap});

  final HeaderRow row;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true, // the tooltip's own node (see CLAUDE.md, tooltip semantics)
    child: Tooltip(positionDelegate: pointerTooltipPosition, 
      message: '${row.remote}: ${row.url.isEmpty ? 'no url' : row.url}\nRight or Left opens or closes it, F5 fetches it',
      waitDuration: const Duration(milliseconds: 600),
      child: HoverRow(
        selected: selected,
        selectedColor: _BranchOption.highlight,
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            Icon(row.open ? Icons.expand_more : Icons.chevron_right, size: 14, color: C.muted),
            const SizedBox(width: 4),
            Expanded(child: Text(row.remote, style: T.body.copyWith(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis)),
            Text('${row.count}', style: T.tiny),
          ],
        ),
      ),
    ),
  );
}

class _BranchOption extends StatelessWidget {
  const _BranchOption({
    super.key,
    required this.name,
    required this.selected,
    required this.onTap,
    required this.tip,
    this.full,
    this.trailing,
    this.merged = false,
    this.tag = false,
    this.remote = false,
    this.ticked,
  });

  /// The highlight of the row the keyboard is on: the box is [C.surface2], a plain selected row.
  static final highlight = Color.alphaBlend(C.accent.withValues(alpha: 0.28), C.surface2);

  /// A branch already merged into base: struck through and muted, still pickable.
  static final _mergedStyle = T.body.copyWith(
    color: C.muted,
    decoration: TextDecoration.lineThrough,
    decorationColor: C.muted,
  );

  /// What the row shows; [full] (a remote branch, `origin/fix-login`) is what a pick hands on.
  final String name;
  final String? full, trailing;
  final bool selected, merged, tag, remote;

  /// Tick mode: whether the row is ticked; null: no box.
  final bool? ticked;
  final VoidCallback onTap;

  /// What a click does, said by the picker (it knows its mode and side).
  final String tip;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true, // the tooltip's own node (see CLAUDE.md, tooltip semantics)
    child: Tooltip(positionDelegate: pointerTooltipPosition, 
      message: tip,
      waitDuration: const Duration(milliseconds: 600),
      child: HoverRow(
        selected: selected,
        selectedColor: highlight,
        onTap: onTap,
        padding: EdgeInsets.fromLTRB(remote ? 24 : 10, 6, 10, 6),
        child: Row(
          children: [
            if (ticked != null) ...[
              Icon(ticked! ? Icons.check_box : Icons.check_box_outline_blank, size: 14, color: C.muted),
              const SizedBox(width: 6),
            ],
            Icon(tag ? Icons.sell_outlined : Icons.call_split, size: 13, color: C.muted),
            const SizedBox(width: 6),
            Expanded(child: Text(name, style: merged ? _mergedStyle : T.body, overflow: TextOverflow.ellipsis)),
            if (trailing != null) ...[const SizedBox(width: 6), Text(trailing!, style: T.tiny, maxLines: 1)],
          ],
        ),
      ),
    ),
  );
}
