part of 'shell.dart';

/// App-wide and rail key handling.
mixin _ShellKeys on _ShellModes {
  // Keys -----------------------------------------------------------------------------------------

  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];

  /// A text field has the keyboard: plain keys are typing, not commands.
  static bool _typing() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    return ctx != null && (ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    final mods = hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed;
    // Ctrl+Alt is AltGr, which types characters: it goes on to the character commands, as in the
    // views; Ctrl alone, Alt alone and Meta are modifiers.
    final altGr = hw.isControlPressed && hw.isAltPressed && !hw.isMetaPressed;
    final ch = commandChar(e);
    final handled = switch (e.logicalKey) {
      // App-wide, also while typing.
      final k when hw.isAltPressed && !hw.isControlPressed => _altKey(k),
      LogicalKeyboardKey.keyB when hw.isControlPressed && !hw.isAltPressed => _run(_toggleRail),
      LogicalKeyboardKey.keyC when hw.isControlPressed && hw.isShiftPressed && !hw.isAltPressed && !hw.isMetaPressed =>
        _run(_openCommitDialog),
      LogicalKeyboardKey.keyD when hw.isControlPressed && !hw.isAltPressed && !hw.isMetaPressed && _inPr && !_typing() =>
        _run(() => _pr!.moveCursor(10)),
      LogicalKeyboardKey.keyU when hw.isControlPressed && !hw.isAltPressed && !hw.isMetaPressed && _inPr && !_typing() =>
        _run(() => _pr!.moveCursor(-10)),
      LogicalKeyboardKey.tab when _inPicker && !hw.isControlPressed && !hw.isAltPressed => _run(_prTab),
      final k when _isArrow(k) && hw.isControlPressed && !hw.isAltPressed && !hw.isMetaPressed &&
          (!_typing() || k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) =>
        _run(() => _ctrlArrow(k)),
      LogicalKeyboardKey.tab when _railFocus.hasFocus && !hw.isControlPressed && !hw.isAltPressed =>
        _run(() => _tabFromRail(hw.isShiftPressed ? -1 : 1)),
      LogicalKeyboardKey.tab when _hasNoTab && !_typing() && !hw.isControlPressed && !hw.isAltPressed =>
        _run(_focusRail),
      _ when mods && !altGr => false,
      // `?` also from a search or filter field that is still empty; a field with text types it.
      _ when ch == '?' && SearchFieldScope.emptyHasFocus => _run(_toggleHelp),
      _ when _typing() => false,
      _ when _railFocus.hasFocus && _railKeys.press(e) => true,
      _ when ch == '?' => _run(_toggleHelp),
      // Shift+C: also in Help (a capital C is not search text there); Help's own search field is typing.
      _ when ch == 'C' => _run(_openBranchSwitcher),
      _ when ch == 'P' => _run(_openHeadPicker),
      _ when ch == '/' && _mode == Mode.help => _run(() => _helpKey.currentState?.startSearch()),
      _ when _mode == Mode.help && _printable(ch) => _run(() => _helpKey.currentState?.type(ch!)),
      // An arrow from Help's own node: into the key grid, on the first key in view (TASK-247).
      final k when _mode == Mode.help && !mods && _isArrow(k) => _helpKey.currentState?.arrow(e) ?? false,
      // `b` (bug): the debug bar, as the bug button in the status bar; in Help it is search text.
      LogicalKeyboardKey.keyB when !mods && !hw.isShiftPressed => _run(() => debugBarVisible.value = !debugBarVisible.value),
      _ when _railFocus.hasFocus => false,
      _ when _mode == Mode.pullRequest => _prKey(e),
      _ => false,
    };
    return handled ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  bool _altKey(LogicalKeyboardKey k) {
    if (k == LogicalKeyboardKey.bracketRight) return _run(() => _stepMode(1));
    if (k == LogicalKeyboardKey.bracketLeft) return _run(() => _stepMode(-1));
    final i = _digits.indexOf(k), shown = _shownModes;
    // Alt+1..9 follow the rail, not the enum: a hidden mode is skipped with the rest.
    return i >= 0 && i < shown.length && _run(() => _setMode(shown[i]));
  }

  bool get _inPr => _mode == Mode.pullRequest && _pr != null;

  /// A revision picker has the keyboard: Tab still moves on, as it does from the panes.
  bool get _inPicker => _inPr && (_pr!.baseFocus.hasFocus || _pr!.headFocus.hasFocus);

  /// Tab / Shift+Tab in Pull request: base picker, head picker, files, commits, diff.
  void _prTab() {
    final pr = _pr;
    if (pr == null) return;
    final delta = HardwareKeyboard.instance.isShiftPressed ? -1 : 1;
    if (pr.leavesCycle(delta)) return _focusRail();
    (pr.nextPane(delta) ?? _focus).requestFocus();
  }

  void _prNavigate(NavKey k) {
    switch (k.dir) {
      case NavDir.up || NavDir.down:
        _prMove(k.delta, big: k.big);
      case NavDir.left:
        _prLeft();
      case NavDir.right:
        _pr?.movePane(1);
    }
  }

  /// Left in Pull request: from the diff back to its list; from a list to the rail.
  void _prLeft() {
    final pr = _pr;
    if (pr == null) return;
    pr.pane == PrPane.diff ? pr.movePane(-1) : _focusRail();
  }

  // The mode rail ----------------------------------------------------------------------------------

  /// `gi` with the rail focused: the first input field of the mode shown (Changes: the branch switcher).
  void _focusFirstInput() {
    switch (_mode) {
      case Mode.pullRequest:
        _pr?.baseFocus.requestFocus();
      case Mode.changes:
        _changesKey.currentState?.focusBranch();
      case Mode.tasks:
        _tasksKey.currentState?.filterFocus.requestFocus();
      case Mode.repos:
        _dirsKey.currentState?.focusFilter();
      case Mode.addIgnore:
        _addKey.currentState?.focusFilter();
      case Mode.help:
        _helpKey.currentState?.focusSearch();
      case Mode.history || Mode.settings || Mode.log:
        break;
    }
  }

  /// Tab / Shift+Tab from the rail: into the first (last) stop of the shown mode.
  void _tabFromRail(int delta) {
    final forward = delta > 0;
    final start = _startKey.currentState;
    if (_mode != Mode.help && start != null) return start.enter(forward: forward);
    switch (_mode) {
      case Mode.pullRequest when _pr != null:
        if (forward) {
          _pr!.baseFocus.requestFocus();
        } else {
          _pr!.goLastPane();
          _focus.requestFocus();
        }
      case Mode.changes:
        _changesKey.currentState?.enterFromRail(forward: forward);
      case Mode.tasks:
        _tasksKey.currentState?.enterFromRail(forward: forward);
      case Mode.repos:
        _dirsKey.currentState?.enterFromRail(forward: forward);
      case Mode.addIgnore:
        _addKey.currentState?.enterFromRail(forward: forward);
      case Mode.settings:
        _settings?.ensureDetected();
        _settingsKey.currentState?.enterFromRail(forward: forward);
      default:
        _focusMode(_mode);
    }
  }

  /// Ctrl+arrow: the pane in that direction. Up / Down also work in text fields (a picker, the
  /// commit message); Left / Right do not, they move the text cursor there.
  void _ctrlArrow(LogicalKeyboardKey k) {
    final vertical = k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown;
    final dir = k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowLeft ? -1 : 1;
    if (_railFocus.hasFocus) {
      if (vertical) {
        _railMove(dir);
      } else if (dir > 0) {
        _focusMode(_mode);
      }
      return;
    }
    switch (_mode) {
      case Mode.pullRequest when _pr != null:
        if (vertical) {
          _pr!.vertical(dir, _focus).requestFocus();
        } else if (dir < 0) {
          _prLeft();
        } else {
          _pr!.movePane(1);
          _focus.requestFocus();
        }
      case Mode.changes:
        _changesKey.currentState?.ctrlArrow(vertical: vertical, dir: dir);
      case Mode.tasks:
        _tasksKey.currentState?.ctrlArrow(vertical: vertical, dir: dir);
      default:
        if (!vertical && dir < 0) _focusRail();
    }
  }

  static bool _isArrow(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.arrowUp ||
      k == LogicalKeyboardKey.arrowDown ||
      k == LogicalKeyboardKey.arrowLeft ||
      k == LogicalKeyboardKey.arrowRight;

  /// Modes with no Tab of their own (Help, the connect screen): Tab goes to the rail and back.
  bool get _hasNoTab => _mode == Mode.help || SessionScope.read(context).conn != Conn.connected;

  /// Pull request keys that aren't characters: Enter, Esc, Tab, arrows; the rest go to [_prKeys].
  bool _prKey(KeyEvent e) {
    final pr = _pr;
    if (pr == null) return false;
    final hw = HardwareKeyboard.instance;
    final mods = hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed;
    final page = mods ? null : pageKey(e);
    final action = mods
        ? null
        : switch (e.logicalKey) {
            LogicalKeyboardKey.escape when pr.narrowed != null => pr.showAllCommits,
            LogicalKeyboardKey.enter => pr.enter,
            LogicalKeyboardKey.tab => _prTab,
            _ when page != null => () => pr.page(page),
            _ => null,
          };
    if (action != null) return _run(action);
    // The arrows, hjkl and wasd are one set of keys (see nav_keys.dart); a pending `g` or `z`
    // owns the next key (gs, zw).
    final nav = mods || _prKeys.pending ? null : navKey(e);
    if (nav != null) return _run(() => _prNavigate(nav));
    return _prKeys.press(e);
  }

  /// Up / Down: move in the active pane; past the top of FILES CHANGED the head picker gets the keyboard.
  void _prMove(int delta, {bool big = false}) => _pr?.moveCursor(delta, big: big)?.requestFocus();

  /// o: the selected file in Neovim at the current hunk.
  Future<void> _openPr() async {
    final err = await _pr?.openCurrent();
    if (mounted) showActionError(context, err);
  }

  /// A key that types a character (not Enter, Esc or the arrows).
  static bool _printable(String? c) => c != null && c.length == 1 && c.codeUnitAt(0) >= 32;

  static bool _run(void Function() f) {
    f();
    return true;
  }
}
