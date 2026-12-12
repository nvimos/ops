part of 'tasks_view.dart';

/// What the Tasks mode adds to the debug bar and the copied UI state.
extension TasksDebug on TasksViewState {
  List<String> get debugInfo => [
    'View: ${browser.title}',
    'Selected: ${browser.selected ?? 'none'}',
    'Project: ${ws.project == null ? 'none' : '${ws.project}${ws.projectOnly ? ' (only)' : ' (all shown)'}'}',
    'Filter: ${filter.text.isEmpty ? 'none' : filter.text}',
  ];
}
