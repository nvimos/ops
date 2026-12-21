import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../backend/models.dart';
import '../../state/merge_conflict.dart';
import '../../state/merge_view.dart';
import '../error_view.dart';
import '../key_sequence.dart';
import '../merge_steps.dart';
import '../theme.dart';
import '../widgets.dart';
import 'merge_rows.dart';

/// The merge view of one conflicted file (OpenSpec change `ops-merge-view`, not settled): ours |
/// result | theirs as whole files in aligned chunks, the base on demand, one scroll for all. Safe
/// chunks are resolved on open; a conflict takes ours, theirs or both, or is typed in the result.
/// Keys: `]c` / `[c` next and previous conflict, `zb` the base column, Alt+Left / Alt+Right take
/// ours / theirs, Alt+Down / Alt+Up take both (ours / theirs first).
class MergePanes extends StatefulWidget {
  const MergePanes({
    super.key,
    required this.controller,
    required this.conflict,
    required this.file,
    this.onOpenInMeld,
    this.structural,
  });

  /// Tier 2 for this file (Mergiraf), or null when there is none.
  final Future<String?> Function(MergeSides sides)? structural;

  final ConflictController controller;
  final MergeConflict conflict;
  final String file;

  /// Open the file's merge in Meld; null hides the button (no Meld found).
  final VoidCallback? onOpenInMeld;

  @override
  State<MergePanes> createState() => _MergePanesState();
}

class _MergePanesState extends State<MergePanes> {
  late final MergeViewState _state;
  final _scroll = ScrollController();
  final _focus = FocusNode(debugLabel: 'merge view');
  final _texts = <int, TextEditingController>{};
  late final KeySequence _keys;
  bool _committing = false;
  late int _rev;

  @override
  void initState() {
    super.initState();
    _rev = widget.conflict.revision;
    widget.controller.addListener(_controllerChanged);
    _state = MergeViewState(
      widget.controller.run,
      path: widget.conflict.path,
      file: widget.file,
      structural: widget.structural,
      onWrite: (text) => widget.controller.noteFileWritten(widget.file, text),
    )
      ..addListener(_changed)
      ..load();
    _keys = KeySequence({']c': _next, '[c': _previous, 'zb': _state.toggleBase});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_controllerChanged);
    _state
      ..removeListener(_changed)
      ..dispose();
    for (final t in _texts.values) {
      t.dispose();
    }
    _scroll.dispose();
    _focus.dispose();
    _keys.dispose();
    super.dispose();
  }

  /// The panes took the keyboard once the file loaded.
  bool _tookKeys = false;

  /// An outside change bumped the conflict's revision: read the file again (a stale view is dropped).
  void _controllerChanged() {
    if (!mounted || widget.controller.current != widget.conflict) return;
    if (widget.conflict.revision == _rev) return;
    _rev = widget.conflict.revision;
    _state.reloadFromDisk();
  }

  void _changed() {
    // a file opened in the view: its keys (Alt+C, ]c, ...) work at once, without a click into a
    // result line first (found by the window case verify-merge-view-combine, TASK-310)
    if (_state.loaded && !_tookKeys) {
      _tookKeys = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_state.resolvedOutside) _focus.requestFocus();
      });
    }
    for (final e in _texts.entries) {
      final text = _state.shownLines(e.key).join('\n');
      if (e.value.text != text) e.value.text = text;
    }
    _autoCommit();
  }

  /// With auto commit on, a file with nothing open is added, and the merge committed on
  /// `merge/<head>` once no file is left.
  Future<void> _autoCommit() async {
    if (!MergeViewState.autoCommit.value || _state.openCount > 0 || _committing || !_state.loaded) return;
    final c = widget.controller.current;
    if (c == null || c.committed || !c.unresolved.contains(widget.file)) return;
    _committing = true;
    await _state.save();
    final err = await widget.controller.addFile(widget.file);
    if (mounted && err == null && c.unresolved.isEmpty) await commitMerge(context, widget.controller);
    _committing = false;
  }

  TextEditingController _text(int i) =>
      _texts.putIfAbsent(i, () => TextEditingController(text: _state.shownLines(i).join('\n')));

  void _next() {
    _state.nextConflict();
    _reveal();
  }

  void _previous() {
    _state.previousConflict();
    _reveal();
  }

  /// Scroll the cursor's row to the top third: rows have known heights, so no layout is needed.
  void _reveal() {
    final at = _state.cursor;
    if (at == null || !_scroll.hasClients) return;
    var y = 0.0;
    for (var i = 0; i < at; i++) {
      y += _state.rowLines(_state.results[i]) * mergeLineHeight;
    }
    final target = (y - _scroll.position.viewportDimension / 3).clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(target, duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final at = _state.cursor;
    final hw = HardwareKeyboard.instance;
    if (hw.isAltPressed && !hw.isControlPressed && !hw.isMetaPressed && at != null) {
      final pick = switch (e.logicalKey) {
        LogicalKeyboardKey.arrowLeft => () => _state.takeOurs(at),
        LogicalKeyboardKey.arrowRight => () => _state.takeTheirs(at),
        LogicalKeyboardKey.arrowDown => () => _state.takeBoth(at),
        LogicalKeyboardKey.arrowUp => () => _state.takeBoth(at, theirsFirst: true),
        LogicalKeyboardKey.keyC => () => _state.takeCombined(at),
        _ => null,
      };
      pick?.call();
      return pick == null ? KeyEventResult.ignored : KeyEventResult.handled;
    }
    return _keys.press(e) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _state,
    builder: (context, _) {
      if (!_state.loaded) return const Center(child: CircularProgressIndicator());
      if (_state.error != null && _state.results.isEmpty) return ErrorPane(_state.error!, onRetry: _state.load);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MergeTools(state: _state, onOpenInMeld: widget.onOpenInMeld, onNext: _next, onPrevious: _previous),
          MergeHeader(state: _state, ours: widget.conflict.base, theirs: widget.conflict.head),
          Expanded(child: _state.resolvedOutside ? _Outside(state: _state) : _rows()),
        ],
      );
    },
  );

  Widget _rows() => Focus(
    focusNode: _focus,
    onKeyEvent: _onKey,
    // a click on a row outside a result line gives the panes the keys too
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _takeKeys(),
      child: _list(),
    ),
  );

  void _takeKeys() {
    if (!_focus.hasFocus) _focus.requestFocus();
  }

  Widget _list() => ListView.builder(
      controller: _scroll,
      itemCount: _state.results.length,
      itemExtentBuilder: (i, _) => i < _state.results.length ? _state.rowLines(_state.results[i]) * mergeLineHeight : null,
      itemBuilder: (context, i) => MergeChunkRow(
        state: _state,
        index: i,
        result: MergeResultCell(state: _state, index: i, controller: _text(i)),
      ),
    );
}

/// The merge view's own tools: conflict moves, the base column, undo, auto commit, Meld.
class _MergeTools extends StatelessWidget {
  const _MergeTools({required this.state, required this.onNext, required this.onPrevious, this.onOpenInMeld});

  final MergeViewState state;
  final VoidCallback onNext, onPrevious;
  final VoidCallback? onOpenInMeld;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    child: Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        MergeBarButton('previous', 'The previous conflict ([c)', onPrevious, icon: Icons.keyboard_arrow_up),
        MergeBarButton('next', 'The next conflict (]c)', onNext, icon: Icons.keyboard_arrow_down),
        MergeBarButton(state.showBase ? 'hide base' : 'base', 'Show or hide the common ancestor (zb)', state.toggleBase),
        MergeBarButton('undo', 'Undo the last pick or edit', state.canUndo ? state.undo : null, icon: Icons.undo),
        const _AutoCommitBox(),
        if (onOpenInMeld != null) MergeBarButton('Meld', 'Open this file\'s merge in Meld', onOpenInMeld),
      ],
    ),
  );
}

/// "auto commit": off at every start of Ops; on, the merge is committed on `merge/<head>` once no
/// conflict is left (never into base). The label is part of the box.
class _AutoCommitBox extends StatelessWidget {
  const _AutoCommitBox();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: MergeViewState.autoCommit,
    builder: (context, on, _) => Tip(
      'Commit the merge on merge/<head> by itself once no conflict is left; off again at the next start of Ops',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => MergeViewState.autoCommit.value = !on,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(on ? Icons.check_box : Icons.check_box_outline_blank, size: 15, color: on ? C.accent : C.muted),
              const SizedBox(width: 4),
              Text('auto commit', style: T.small),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A file resolved outside the view (no markers left): its whole result, editable.
class _Outside extends StatefulWidget {
  const _Outside({required this.state});

  final MergeViewState state;

  @override
  State<_Outside> createState() => _OutsideState();
}

class _OutsideState extends State<_Outside> {
  late final _text = TextEditingController(text: widget.state.outside);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.all(8),
        child: Text('This file has no conflict markers left: it was resolved outside this view. Its result:', style: T.small),
      ),
      Expanded(
        child: TextField(
          controller: _text,
          maxLines: null,
          expands: true,
          style: T.code,
          decoration: const InputDecoration.collapsed(hintText: ''),
          onChanged: widget.state.editOutside,
        ),
      ),
    ],
  );
}
