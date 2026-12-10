part of 'shell.dart';

/// The soft reset the interactive harness asks for between cases: the window goes back to a known
/// place without a new process, folder or connection.
mixin _ShellReset on _ShellModes {
  /// Close what is open over the window, forget where the user has been, and show Pull request (or
  /// the nearest mode the rail shows) with the keyboard. False while the app is still opening.
  Future<bool> _softReset() async {
    if (!mounted || _pr == null || _openingProject) return false;
    Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
    Tooltip.dismissAllToolTips();
    _railKeys.clear();
    _prKeys.clear();
    _beforeHelp = null;
    _reviewing = null;
    _expanded = false;
    final shown = _shownModes;
    _setMode(shown.contains(Mode.pullRequest) ? Mode.pullRequest : _nearestVisible(Mode.pullRequest, shown), record: false);
    _lastFocus.clear(); // after _setMode, which notes the element of the mode it leaves
    _history.clear();
    // _setMode gives the keyboard after the frame, and the focus moves after that.
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    return mounted;
  }

  /// What the status file says about the tasks the workspace holds (`tasks`): id, title, status and
  /// the ticked and total boxes of Acceptance Criteria and Verify.
  List<Map<String, Object?>> _tasksForProbe() => [
        for (final t in _ws?.allTasks ?? const <Task>[])
          {
            'id': t.id,
            'title': t.title,
            'status': t.status,
            'acceptance': [t.acceptance.where((c) => c.done).length, t.acceptance.length],
            'verify': [t.verify.where((c) => c.done).length, t.verify.length],
          },
      ];

  /// The Log mode's last 50 lines for the status file (`log`), newest first: time, title, whether
  /// it is a failure, and the first line of its detail.
  List<Map<String, Object?>> _logForProbe() => [
        for (final e in (_log?.entries ?? const []).take(50))
          {'time': e.time, 'title': e.title, 'error': e.error, 'detail': e.detail.split('\n').first},
      ];
}
