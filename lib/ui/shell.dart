import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show kBackMouseButton, kForwardMouseButton;
import 'package:flutter/services.dart';

import '../state/add_ignore.dart';
import '../state/history.dart';
import '../state/log_state.dart';
import '../state/settings.dart';
import '../state/repos.dart';
import '../state/pr.dart';
import '../state/session.dart';
import '../tasks/model.dart';
import '../tasks/workspace.dart';
import '../timing/ui_timing.dart';
import 'add_ignore_view.dart';
import 'changes_view.dart';
import 'commit_draft_dialog.dart';
import 'connect.dart';
import 'dirs_view.dart';
import 'error_view.dart';
import 'key_sequence.dart';
import 'log_view.dart';
import 'settings_view.dart';
import 'nav_keys.dart';
import 'page_step.dart';
import 'help_view.dart';
import 'debug_bar.dart';
import 'history_view.dart';
import 'interactive_probe.dart';
import 'notice_bar.dart';
import 'nav_history.dart';
import 'active_dir_header.dart';
import 'mode_rail.dart';
import 'pr_view.dart';
import 'search_field_scope.dart';
import 'shown_stack.dart';
import 'status_bar.dart';
import 'tasks/tasks_view.dart';
import 'ui_dump.dart';

export 'mode_rail.dart' show Mode;

part 'shell_modes.dart';
part 'shell_keys.dart';
part 'shell_chrome.dart';
part 'shell_reset.dart';

/// The window: the mode rail, the modes (kept alive), the status bar. Owns the app-wide keys
/// and which mode has the keyboard.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

/// Fields shared by the shell mixins.
abstract class _ShellFields extends State<Shell> {
  Mode _mode = Mode.pullRequest;
  bool _expanded = false;
  PrState? _pr;
  Workspace? _ws;
  ReposState? _dirs;
  AddIgnoreState? _add;
  HistoryState? _graph;
  LogState? _log;
  SettingsState? _settings;

  /// The session's backend generation the mode states above were made for.
  int _epoch = 0;
  final _focus = FocusNode(debugLabel: 'shell');

  /// The task whose branch the Pull request view is reviewing (its Verify list shows beside it).
  Task? _reviewing;

  /// Where the mouse's back button goes: the places jumps came from, newest last.
  final _history = NavHistory();

  /// The rail's arrangement (order and hidden modes), from the local state file.
  RailState? _rail;

  /// The rail shows the arrangement of the Active Directory's repository (its own, when Settings
  /// tracks one for it); after the frame, since a switch notifies the shell.
  void _followProject(Session s) {
    final root = s.conn == Conn.connected ? s.repo?.root : null;
    final project = root == null || root.isEmpty ? null : root;
    if (project == _rail?.project) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _rail?.setProject(project);
    });
  }

  /// The visible mode closest to [mode] in the full order, so hiding the shown mode does not jump
  /// the user to the top of the rail.
  Mode _nearestVisible(Mode mode, List<Mode> shown) {
    final all = _rail?.order ?? Mode.values;
    final at = all.indexOf(mode);
    for (var i = at - 1; i >= 0; i--) {
      if (shown.contains(all[i])) return all[i];
    }
    for (var i = at + 1; i < all.length; i++) {
      if (shown.contains(all[i])) return all[i];
    }
    return shown.first;
  }

  List<Mode> get _shownModes => _rail?.visible ?? Mode.values;

  /// A directory was named on the command line: its opening mode was shown once.
  bool _openedProject = false;

  /// Its opening mode is still being chosen: it would switch modes after a reset.
  bool _openingProject = false;
  final _tasksKey = GlobalKey<TasksViewState>();
  final _changesKey = GlobalKey<ChangesViewState>();
  final _dirsKey = GlobalKey<DirsViewState>();
  final _addKey = GlobalKey<AddIgnoreViewState>();
  final _historyKey = GlobalKey<HistoryViewState>();
  final _settingsKey = GlobalKey<SettingsViewState>();
  final _helpKey = GlobalKey<HelpViewState>();

  /// The start screen shown while not connected.
  final _startKey = GlobalKey<ConnectScreenState>();

  /// The mode rail takes the keyboard (Left from the leftmost pane, Tab round the cycle); its cursor
  /// starts on the current mode.
  final _railFocus = FocusNode(debugLabel: 'rail');

  /// The rail cursor: 0 is the expand / collapse button, 1.. are the modes in rail order.
  int _railCursor = 1;

  /// The keys the rail takes for itself: `gi` goes to the first input of the mode shown.
  /// Wired in [_ShellState.initState] so tear-offs see the key/mode mixins.
  late KeySequence _railKeys;
  late KeySequence _prKeys;

  /// Far enough to reach the first or last item of any list.
  static const _far = 1 << 20;
}

class _ShellState extends _ShellFields with _ShellModes, _ShellKeys, _ShellChrome, _ShellReset {
  @override
  void initState() {
    super.initState();
    InteractiveProbe.resetHandler = _softReset;
    InteractiveProbe.tasksSource = _tasksForProbe;
    InteractiveProbe.logSource = _logForProbe;
    _railKeys = KeySequence({
      'gi': _focusFirstInput,
      '<': () => _setRailExpanded(false), // collapse: icons only
      '>': () => _setRailExpanded(true), // expand: icons and labels
    });
    _prKeys = KeySequence({
      'v': () => _pr?.toggleLayout(),
      'Z': () => _pr?.cycleLayout(), // the next view: unified, side by side, merge
      'i': () => _pr?.baseFocus.requestFocus(), // input: the base picker
      'gi': () => _pr?.baseFocus.requestFocus(), // go input: the base picker
      '2gi': () => _pr?.headFocus.requestFocus(), // the head picker
      'gs': () => _pr?.swap(),
      ']f': () => _pr?.selectNext(1),
      '[f': () => _pr?.selectNext(-1),
      'zw': () => _pr?.toggleWrap(),
      'zh': () => _pr?.toggleHunkHeaders(),
      'zR': () => _pr?.expandAllDirs(),
      'zM': () => _pr?.collapseAllDirs(),
      '{': () => _pr?.jump(-1),
      '}': () => _pr?.jump(1),
      'gg': () => _pr?.moveCursor(-_ShellFields._far),
      'G': () => _pr?.moveCursor(_ShellFields._far),
      ']c': () => _pr?.moveHunk(1),
      '[c': () => _pr?.moveHunk(-1),
      'zc': () => _pr?.foldSelected(fold: true),
      'zo': () => _pr?.foldSelected(fold: false),
      'o': _openPr,
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_rail == null) {
      final rail = RailState(SessionScope.read(context).prefs)..addListener(_onRailChanged);
      _rail = rail;
      // A saved state may hide the mode the app starts on (Pull request): show the nearest one.
      if (!rail.visible.contains(_mode) && rail.visible.isNotEmpty) _mode = _nearestVisible(_mode, rail.visible);
    }
  }

  @override
  void dispose() {
    // Unsubscribe, then dispose. super.dispose() does not unmount the mode views, and they are
    // still listening when this runs, so they drop those listeners first. A mode switch does not
    // come through here: the views stay mounted and stay subscribed until the window closes.
    if (InteractiveProbe.resetHandler == _softReset) InteractiveProbe.resetHandler = null;
    InteractiveProbe.tasksSource = null;
    InteractiveProbe.logSource = null;
    _tasksKey.currentState?.detach();
    _rail?.removeListener(_onRailChanged);
    _prKeys.dispose();
    _focus.dispose();
    _railFocus.dispose();
    _history.dispose();
    _rail?.dispose();
    _pr?.dispose();
    _ws?.dispose();
    _dirs?.dispose();
    _add?.dispose();
    _graph?.dispose();
    _log?.dispose();
    _settings?.dispose();
    super.dispose();
  }

  // Layout -------------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    _resetForNewBackend(s);
    _followProject(s);
    _syncShownMode(s);
    if (s.conn == Conn.connected) {
      if (_pr == null) WidgetsBinding.instance.addPostFrameCallback((_) => _focusConnected());
      _pr ??= PrState(s);
      _ws ??= Workspace(s);
      _dirs ??= ReposState(s);
      _add ??= AddIgnoreState(s);
      _graph ??= HistoryState(s)..active(_mode == Mode.history);
      _log ??= LogState(s)..watch(_ws!);
      _settings ??= SettingsState(
        s,
        onDepth: (d) => _dirs?.browser.useDepth(d),
        onFolderLimit: (n) => _dirs?.browser.maxFolders = n,
      );
      _dirs!.onScan = _log!.addScan;
      if (s.openProjectOnConnect && !_openedProject) {
        _openedProject = _openingProject = true;
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (mounted && SessionScope.read(context).conn == Conn.connected) await _openProject();
          _openingProject = false;
        });
      }
    } else {
      _dirs ??= ReposState(s);
    }
    return NavScope(
      history: _history,
      child: Listener(
        // The mouse's back button works over any pane, like a browser's.
        onPointerDown: _onPointerDown,
        child: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: Scaffold(
            // Page Up / Page Down in a pane Flutter scrolls (Help, the preview): a view less one line.
            body: Actions(actions: _pageActions, child: _railAndModes(s.conn == Conn.connected)),
            // The bars are the Scaffold's bottom bar, so a message slides in above them, not over them.
            bottomNavigationBar: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ValueListenableBuilder<bool>(
                  valueListenable: debugBarVisible,
                  builder: (context, on, _) => on
                      ? ListenableBuilder(
                          listenable: _history,
                          builder: (context, _) => UiDumpSkip(child: DebugBar(pane: _paneRole, info: _debugInfo)),
                        )
                      : const SizedBox.shrink(),
                ),
                NoticeBar(notices: SessionScope.read(context).notices),
                UiRegion('status bar', child: StatusBar(stateHeader: _stateHeader)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static final Map<Type, Action<Intent>> _pageActions = {ScrollIntent: PageStepScrollAction()};
}
