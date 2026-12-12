part of 'shell.dart';

/// Status / debug chrome helpers for the shell.
mixin _ShellChrome on _ShellKeys {
  /// For the debug bar: what the active pane of the shown mode is, in the interface's words.
  String _paneRole() => switch (_mode) {
    Mode.pullRequest when _pr != null => prPaneRoles[_pr!.pane.name] ?? _mode.label,
    Mode.changes => changesPaneRoles[_changesKey.currentState?.paneName] ?? _mode.label,
    Mode.tasks => tasksPaneRoles[_tasksKey.currentState?.pane.name] ?? _mode.label,
    _ => _mode.label,
  };

  /// For the debug bar: the mode, where its keys act, and the place the back button would show.
  List<String> _debugInfo() => [
    ...switch (_mode) {
      Mode.pullRequest => ['Mode: ${_mode.label}', ...?_prDebug()],
      Mode.changes => ['Mode: ${_mode.label}', ...?_changesKey.currentState?.debugInfo],
      Mode.tasks => ['Mode: ${_mode.label}', ...?_tasksKey.currentState?.debugInfo],
      _ => ['Mode: ${_mode.label}'],
    },
    'Back: ${_history.label ?? 'none'}',
  ];

  /// The header of the copied UI state: what the debug bar says, less the last key and button.
  List<String> _stateHeader() => ['Focus: ${uiRole(FocusManager.instance.primaryFocus, pane: _paneRole())}', ..._debugInfo()];

  /// The Pull request items: the commit under the cursor (the active one in COMMITS), file, hunk.
  List<String>? _prDebug() {
    final pr = _pr;
    if (pr == null) return null;
    final at = pr.commits.isEmpty ? null : pr.commits[pr.commitCursor.clamp(0, pr.commits.length - 1)];
    return [
      'Commit: ${at == null ? '-' : '${pr.commitCursor + 1} of ${pr.commits.length} ${at.short}'}',
      'File: ${pr.selected ?? '-'}',
      'Hunk: ${pr.hunk < 0 ? '-' : pr.hunk + 1}',
    ];
  }
}
