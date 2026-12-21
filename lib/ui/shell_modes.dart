part of 'shell.dart';

/// Mode stack, focus hand-off, mode views and the rail column.
mixin _ShellModes on _ShellFields {
  // Event handlers -------------------------------------------------------------------------------

  /// The rail's arrangement changed (a drag, or a hide/show): show the rail again, and leave the
  /// mode it holds if that one was just hidden.
  void _onRailChanged() {
    if (!mounted) return;
    final shown = _shownModes;
    if (!shown.contains(_mode)) {
      if (shown.isNotEmpty) _setMode(_nearestVisible(_mode, shown), record: false);
    } else {
      setState(() {});
    }
  }

  void _openTask(String id) {
    // From another mode (the review panel's banner) the mode switch records the way back; from one
    // task to another (a link in the detail) Tasks records the task it leaves.
    final inTasks = _mode == Mode.tasks;
    _setMode(Mode.tasks);
    _tasksKey.currentState?.openTask(id, record: inTasks);
  }

  /// A proposal's id in the review: the mode switch records the way back.
  void _openChange(String dir) {
    _setMode(Mode.tasks);
    _tasksKey.currentState?.openChangeDir(dir);
  }

  /// [t] null: a proposal without a task, so no task's banner and Verify list.
  void _review(Task? t, String branch) {
    final previous = _mode;
    _history.push(
      NavPlace('Back to ${previous.label}', () {
        if (_reviewing != null) _stopReview();
        _setMode(previous, record: false);
      }),
    );
    setState(() => _reviewing = t);
    _setMode(Mode.pullRequest, record: false);
    _pr!.pick(base: _ws!.defaultBranch, head: branch);
  }

  /// A commit's right-click in History: pre-fill the Pull request view's base or head. Head also
  /// switches there (recording the way back) and clears a review's banner; base stays in History.
  void _useHistoryCommit(String sha, {required bool base}) {
    _pr!.pick(base: base ? sha : null, head: base ? null : sha);
    if (_reviewing != null) _stopReview();
    if (base) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    _setMode(Mode.pullRequest);
  }

  /// Open the Active Directory in the first mode with something to do: Pull request when there is
  /// a branch to review, else Changes when the checkout is dirty, else Tasks.
  Future<void> _openProject() async {
    final target = await _dirs!.openingTarget();
    if (!mounted) return;
    _setMode(switch (target) {
      OpenTarget.pullRequest => Mode.pullRequest,
      OpenTarget.changes => Mode.changes,
      OpenTarget.tasks => Mode.tasks,
    });
  }

  void _stopReview() => setState(() => _reviewing = null);

  void _toggleRail() => setState(() => _expanded = !_expanded);

  void _setRailExpanded(bool expanded) {
    if (_expanded != expanded) setState(() => _expanded = expanded);
  }

  void _focusRail() {
    setState(() => _railCursor = _shownModes.indexOf(_mode) + 1);
    _railFocus.requestFocus();
  }

  void _railMove(int dir) => setState(() => _railCursor = (_railCursor + dir).clamp(0, _shownModes.length));

  /// Keys while the rail has the keyboard: Up / Down (k, j, w, s) move the cursor over the
  /// expand / collapse button and the modes; Enter, Right (l, d) or Space presses the button, or
  /// picks the mode under the cursor and goes into it; Esc goes back.
  KeyEventResult _railKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    final mods = hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed;
    // Ctrl+Alt is AltGr, which types characters: only Alt or Meta without it (and Ctrl alone) are
    // modifiers here. navKey also ignores every modifier.
    final altGr = hw.isControlPressed && hw.isAltPressed && !hw.isMetaPressed;
    if (mods && !altGr) return KeyEventResult.ignored;
    final key = e.logicalKey, nav = navKey(e);
    if (nav != null && nav.vertical) {
      _railMove(nav.delta);
    } else if (nav?.dir == NavDir.right || key == LogicalKeyboardKey.enter || commandChar(e) == ' ') {
      final shown = _shownModes;
      if (_railCursor == 0 || shown.isEmpty) {
        _toggleRail();
      } else {
        _setMode(shown[(_railCursor - 1).clamp(0, shown.length - 1)]);
      }
    } else if (key == LogicalKeyboardKey.escape) {
      _focusShownMode(_mode);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// The rail's right-click menu: hide a mode; the listener shows another if it was the current one.
  void _hideMode(Mode mode) => _rail?.hide(mode);

  /// Where `?` came from: the mode and the element that had the keyboard (a list, a pane, a field;
  /// the cursor in it is kept by the mode's state). `?` in Help goes back there.
  ({Mode mode, FocusNode? focus})? _beforeHelp;

  /// `?`: the Help mode, remembering where it came from; `?` again in Help goes back to that mode
  /// and gives the keyboard back to the element that had it. Help reached another way (the rail,
  /// Alt+9) has nothing to go back to: `?` stays.
  void _toggleHelp() {
    final back = _beforeHelp;
    if (_mode != Mode.help) {
      _beforeHelp = (mode: _mode, focus: FocusManager.instance.primaryFocus);
      _setMode(Mode.help);
      return;
    }
    if (back == null) return;
    _beforeHelp = null;
    _setMode(back.mode);
    // after _setMode's own focus step: the exact element, if it is still there
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final f = back.focus;
      if (f != null && f.context?.mounted == true && f.canRequestFocus) f.requestFocus();
    });
  }

  /// The element that had the keyboard in each mode when it was left (a list, a pane, a field; the
  /// cursor in it is kept by the mode's state). A switch back gives it the keyboard again.
  final _lastFocus = <Mode, FocusNode>{};

  /// The mode being left keeps the element that has the keyboard, unless that is the rail or
  /// nothing of the mode.
  void _rememberFocus() {
    final f = FocusManager.instance.primaryFocus;
    if (f == null || f == _railFocus || _railFocus.hasFocus || f.context == null) return;
    _lastFocus[_mode] = f;
  }

  /// Every switch (Alt+[ / Alt+], Alt+1..9, a rail click, the wheel) gives the keyboard to the mode:
  /// the element it had when it was left, else its own first pane; never the rail.
  void _focusShownMode(Mode m) {
    final f = _lastFocus[m];
    if (_startKey.currentState == null && f != null && f.context?.mounted == true && f.canRequestFocus) {
      f.requestFocus();
    } else {
      _focusMode(m);
    }
  }

  /// Switch modes and give the keyboard to the new one (Tasks and Directories have their own keys).
  /// Shows [m]; [record] puts the mode being left on the back stack (a composite jump records the
  /// whole place itself, once). The keyboard goes where it was in that mode ([_focusShownMode]), so
  /// the keys that follow act in the mode that is shown.
  void _setMode(Mode m, {bool record = true}) {
    if (record && m != _mode) {
      final previous = _mode;
      _history.push(NavPlace('Back to ${previous.label}', () => _setMode(previous, record: false)));
    }
    final click = _railClick;
    _railClick = null;
    click?.mark('tap'); // mouse down -> onTap: a gesture that waits (a double tap) shows here
    click?.markPainted();
    UiTiming.instance.span('shell.setMode').markPainted(); // setState -> the new mode on screen
    // A shown tooltip's bubble lives in the root overlay, outside the mode's ExcludeSemantics: once
    // its mode is hidden the bubble's semantics node has no parent, and the Windows accessibility
    // bridge rejects it on every frame. Dismissing removes the bubble in the same frame.
    if (m != _mode) Tooltip.dismissAllToolTips();
    if (m != _mode) _rememberFocus();
    if (m != Mode.repos) _dirs?.showStart(false); // coming back to Repos shows its list
    _graph?.active(m == Mode.history);
    final session = SessionScope.read(context);
    session.shownMode.value = m.name; // hidden modes skip git hints until shown
    setState(() => _mode = m);
    unawaited(session.conflicts.refreshExternal());
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusShownMode(m));
  }

  /// Started when a mouse button goes down on the rail; [_setMode] marks the tap and the paint.
  Span? _railClick;

  void _onRailPointerDown(PointerDownEvent _) => _railClick = UiTiming.instance.span('shell.railClick');

  /// The mouse's back button: show the previous place (a task link, a review, a mode switch, a
  /// markdown link); its forward button repeats the jump back undid.
  void _onPointerDown(PointerDownEvent e) {
    if (e.buttons & kBackMouseButton != 0) _history.back();
    if (e.buttons & kForwardMouseButton != 0) _history.forward();
  }

  void _openSettings() {
    _settings?.ensureDetected();
    _settingsKey.currentState?.focus.requestFocus();
  }

  void _focusMode(Mode m) => switch (m) {
    _ when m != Mode.help && _startKey.currentState != null => _startKey.currentState!.takeFocus(),
    Mode.changes => _changesKey.currentState?.focus.requestFocus(),
    Mode.tasks => _tasksKey.currentState?.focus.requestFocus(),
    Mode.repos => _dirsKey.currentState?.focusFilter(),
    Mode.addIgnore => _addKey.currentState?.focus.requestFocus(),
    Mode.history => _historyKey.currentState?.focus.requestFocus(),
    Mode.settings => _openSettings(),
    _ => _focus.requestFocus(),
  };

  bool _commitDialogOpen = false;

  /// Ctrl+Shift+C: the commit message as a dialog over whatever mode is shown.
  Future<void> _openCommitDialog() async {
    if (_commitDialogOpen) return;
    _commitDialogOpen = true;
    try {
      await showCommitDraftDialog(context, SessionScope.read(context));
    } finally {
      _commitDialogOpen = false;
    }
  }

  /// Shift+C: the Changes mode, with the branch switcher focused and its list open.
  void _openBranchSwitcher() {
    _setMode(Mode.changes);
    WidgetsBinding.instance.addPostFrameCallback((_) => _changesKey.currentState?.openBranchSwitcher());
  }

  /// Shift+P: the Pull request mode, with the head picker focused and its list open.
  void _openHeadPicker() {
    _setMode(Mode.pullRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) => _pr?.openHead.value++);
  }

  /// The next or previous shown mode, wrapping round; hidden modes are skipped. A step is not a
  /// place to go back to: four steps would take four presses of the back button.
  void _stepMode(int delta) {
    final shown = _shownModes;
    if (shown.isEmpty) return;
    final at = shown.indexOf(_mode);
    _setMode(shown[at < 0 ? 0 : (at + delta) % shown.length], record: false);
  }


  /// A different backend (or none) than the one the mode states were made for: they hold its rows,
  /// branches and tasks, so they are dropped and made again for the new one.
  void _resetForNewBackend(Session s) {
    if (s.epoch == _epoch) return;
    _epoch = s.epoch;
    // disposed after this frame: the views of the old states are still in the tree until it ends
    final old = <ChangeNotifier?>[_pr, _ws, _dirs, _add, _graph, _log, _settings];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final o in old) {
        o?.dispose();
      }
    });
    _pr = _ws = _dirs = _add = _graph = _log = _settings = null;
    _openedProject = false;
  }

  /// Tell the states which mode is on screen. The first time at once (no state listens yet); a
  /// change that did not come through [_setMode] (the rail hid the shown mode) after the frame.
  void _syncShownMode(Session s) {
    if (s.shownMode.value == _mode.name) return;
    if (s.shownMode.value == null) {
      s.shownMode.value = _mode.name;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) s.shownMode.value = _mode.name;
    });
  }

  /// The start screen gave way to the modes, and its focus went with it: the shown mode takes the
  /// keyboard (Repos on its list, so Esc leads straight back).
  void _focusConnected() {
    if (!mounted || _mode == Mode.help || _railFocus.hasFocus) return;
    _mode == Mode.repos ? _dirsKey.currentState?.focus.requestFocus() : _focusMode(_mode);
  }

  Widget _railAndModes(bool connected) {
    final shown = _shownModes;
    return Row(
      children: [
        Focus(
          focusNode: _railFocus,
          onKeyEvent: _railKey,
          child: ListenableBuilder(
            listenable: Listenable.merge([SessionScope.read(context).diffPrefs, SessionScope.read(context).conflicts, _railFocus]),
            builder: (context, _) => Listener(
              onPointerDown: _onRailPointerDown,
              child: UiRegion('mode rail', child: ModeRail(
                mode: _mode,
                modes: shown,
                expanded: _expanded,
                cursor: _railFocus.hasFocus && _railCursor > 0 && shown.isNotEmpty
                    ? shown[(_railCursor - 1).clamp(0, shown.length - 1)]
                    : null,
                toggleCursor: _railFocus.hasFocus && _railCursor == 0,
                onSelect: _setMode,
                onStep: _stepMode,
                onToggle: _toggleRail,
                onReorder: _rail?.reorderVisible,
                onHide: _hideMode,
              )),
            ),
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: Column(
            children: [
              if (connected && ActiveDirHeader.modes.contains(_mode)) const UiRegion('header', child: ActiveDirHeader()),
              // keyed: the header coming and going must not remount the modes below it
              Expanded(key: const ValueKey('modes'), child: _content(connected)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _help() => HelpView(key: _helpKey, onLeave: _focus.requestFocus);

  /// Help works without Neovim; the other modes need the connection.
  Widget _content(bool connected) {
    if (connected && _pr != null) return _modes();
    return _mode == Mode.help ? _help() : ConnectScreen(key: _startKey, onRail: _focusRail, autofocus: true);
  }

  /// Every mode stays built (its state and scroll survive a switch), but only the shown one is laid
  /// out on a resize and is in the semantics tree ([ShownStack], TASK-198). Without the
  /// ExcludeSemantics the hidden modes kept sending semantics updates for nodes the Windows
  /// accessibility tree never got ("Failed to update ui::AXTree, error: N will not be in the tree and
  /// is not the new root", in bursts while a hidden mode refreshed).
  Widget _modes() => ShownStack(
    index: _mode.index,
    children: [
      for (final (i, child) in _modeViews().indexed) ExcludeSemantics(excluding: i != _mode.index, child: child),
    ],
  );

  /// The mode views, kept as the same widget instances while their inputs stay the same. A mode
  /// switch is a setState of the shell; with new instances every view, hidden ones too, rebuilt its
  /// whole subtree on each click (a few hundred ms in a debug build: the rail answered late, as if
  /// it waited for a double click). An identical widget is skipped by Flutter, so a switch now only
  /// rebuilds the ShownStack and the two ExcludeSemantics that change. The views still rebuild on
  /// their own listeners and inherited widgets.
  List<Widget> _modeViews() {
    final inputs = (_pr, _reviewing, _ws, _add, _graph, _dirs, _settings, _log);
    if (_views != null && _viewsInputs == inputs) return _views!;
    _viewsInputs = inputs;
    return _views = [
      PrView(
        state: _pr,
        reviewing: _reviewing,
        workspace: _ws,
        onStopReview: _stopReview,
        onOpenTask: _openTask,
        onOpenChange: _openChange,
        paneFocus: _focus,
      ),
      ChangesView(key: _changesKey, onRail: _focusRail),
      AddIgnoreView(key: _addKey, state: _add!, onRail: _focusRail),
      HistoryView(
        key: _historyKey,
        state: _graph!,
        onRail: _focusRail,
        onPutInBase: (sha) => _useHistoryCommit(sha, base: true),
        onPutInHead: (sha) => _useHistoryCommit(sha, base: false),
      ),
      TasksView(key: _tasksKey, ws: _ws!, onReview: _review, onRail: _focusRail),
      DirsView(key: _dirsKey, state: _dirs!, onRail: _focusRail, onOpen: _openProject),
      SettingsView(key: _settingsKey, state: _settings!, layout: _rail, onRail: _focusRail),
      LogView(log: _log!, onOpenTask: _openTask),
      _help(),
    ];
  }

  List<Widget>? _views;
  Object? _viewsInputs;
}
