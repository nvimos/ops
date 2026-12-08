import 'package:material_ui/material_ui.dart';

import '../../tasks/browser.dart';
import 'tasks_view.dart';

/// The Tasks view's part for due dates, beside it: the day, as long as the view lives.
mixin TaskDueActions on State<TasksView> {
  TaskBrowser get browser;

  @override
  void initState() {
    super.initState();
    browser.clock.start();
  }
}
