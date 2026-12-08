import 'package:material_ui/material_ui.dart';

import '../../tasks/browser.dart';
import '../../tasks/model.dart';
import '../error_view.dart';
import 'tasks_view.dart';

/// The Tasks view's part for due dates, beside it: the day, as long as the view lives, and the two
/// edits of the Due menus.
mixin TaskDueActions on State<TasksView> {
  TaskBrowser get browser;

  @override
  void initState() {
    super.initState();
    browser.clock.start();
  }

  DateTime get today => browser.today;

  Future<void> setDue(Task t, String day) async => _report(await widget.ws.setTaskDue(t, day));

  Future<void> setChangeDue(Change c, String day) async => _report(await widget.ws.setChangeDue(c, day));

  void _report(String? error) {
    if (mounted) showActionError(context, error);
  }
}
