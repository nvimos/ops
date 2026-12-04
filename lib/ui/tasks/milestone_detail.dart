import 'package:material_ui/material_ui.dart';

import '../../tasks/browser.dart';
import '../../tasks/model.dart';
import '../../tasks/workspace.dart';
import '../theme.dart';
import '../widgets.dart';
import 'change_detail.dart';
import 'detail_parts.dart';
import 'icons.dart';
import 'milestone_menu.dart';
import 'rich.dart';
import 'rows.dart' show IdText;

/// A milestone: its date, progress and requirement count, then its changes, each with the tasks
/// planned here that belong to it, then the tasks with no proposal.
class MilestoneDetail extends StatelessWidget {
  const MilestoneDetail({
    super.key,
    required this.name,
    required this.ws,
    required this.onClose,
    this.widen,
    required this.onChange,
    this.onTask,
    this.onMove,
    this.onMoveTask,
  });

  final String name;
  final Workspace ws;
  final VoidCallback onClose;
  final PanelWiden? widen;
  final void Function(Change c) onChange;
  final void Function(Task t)? onTask;

  /// "Move to…" in a change's right-click menu: plan it for a milestone ('' for none).
  final void Function(Change c, String milestone)? onMove;

  /// "Move to…" in a task's right-click menu: its `milestone:` field.
  final void Function(Task t, String milestone)? onMoveTask;

  Future<String?> _moveTo(BuildContext context, Offset at, String current) =>
      showMoveToMenu(context, at, choices: milestoneChoices(ws), current: current, onCreate: _create);

  Future<void> _menu(BuildContext context, Change c, Offset at) async {
    final to = await _moveTo(context, at, ws.plannedMilestone(c));
    if (to != null) onMove?.call(c, to);
  }

  Future<void> _taskMenu(BuildContext context, Task t, Offset at) async {
    final to = await _moveTo(context, at, ws.taskMilestone(t));
    if (to != null) onMoveTask?.call(t, to);
  }

  void _create(String name, DateTime? due) => ws.createMilestone(name, due: due);

  Widget _line(BuildContext context, MilestoneItem item) => switch (item) {
    MilestoneProposal(:final change, :final here) => Opacity(
      opacity: here ? 1 : .6,
      child: ChangeLine(
        change: change,
        taskId: ws.taskFor(change)?.id,
        onTap: () => onChange(change),
        onContextMenu: onMove == null ? null : (at) => _menu(context, change, at),
      ),
    ),
    MilestoneTask(:final task, :final nested) => MilestoneTaskLine(
      task: task,
      indent: nested ? 44 : 20,
      onTap: onTask == null ? null : () => onTask!(task),
      onContextMenu: onMoveTask == null ? null : (at) => _taskMenu(context, task, at),
    ),
    MilestoneGroup(:final label) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
      child: Text(label, style: T.tiny),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final items = milestoneItems(ws, name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelHeader(kicker: 'milestone', title: name, onClose: onClose, widen: widen),
        _MilestoneProps(name: name, ws: ws, changes: milestoneChanges(ws, name), tasks: ws.tasksOf(name)),
        const Divider(height: 1),
        Expanded(
          child: items.isEmpty
              ? const Empty('No changes or tasks in this milestone.')
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: items.length,
                  itemBuilder: (context, i) => _line(context, items[i]),
                ),
        ),
      ],
    );
  }
}

/// A task planned for a milestone: status, id, title; a finished one dimmed.
class MilestoneTaskLine extends StatelessWidget {
  const MilestoneTaskLine({super.key, required this.task, this.indent = 20, this.onTap, this.onContextMenu});

  final Task task;
  final double indent;
  final VoidCallback? onTap;

  /// A right click, at this global position ("Move to…").
  final ValueChanged<Offset>? onContextMenu;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: taskDone(task) || task.status == 'Dropped' ? .55 : 1,
    child: HoverRow(
      onTap: onTap,
      onContextMenu: onContextMenu,
      padding: EdgeInsets.fromLTRB(indent, 5, 20, 5),
      child: Row(
        children: [
          StatusIcon(task.status, size: 12),
          const SizedBox(width: 8),
          IdText(task.id),
          Expanded(child: RichLine(task.title, maxLines: 1)),
        ],
      ),
    ),
  );
}

class _MilestoneProps extends StatelessWidget {
  const _MilestoneProps({required this.name, required this.ws, required this.changes, required this.tasks});

  final String name;
  final Workspace ws;
  final List<Change> changes;
  final List<Task> tasks;

  @override
  Widget build(BuildContext context) {
    final m = ws.milestones.where((m) => m.name == name).firstOrNull;
    final date = m?.date;
    final done = changes.where((c) => c.stage == 'Completed').length;
    final tasksDone = tasks.where(taskDone).length;
    final reqs = changes.fold<int>(0, (n, c) => n + c.deltas.length);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Column(
        children: [
          if (date != null) Prop(m!.path.isNotEmpty ? 'Due' : 'Closes', Text(fmtDate(date), style: T.body)),
          if (m?.completed ?? false) Prop('State', Text('completed (archived)', style: T.body)),
          if (m?.description.isNotEmpty ?? false) Prop('Description', Text(m!.description, style: T.body)),
          Prop('Changes', Text('${changes.length}', style: T.body)),
          Prop('Progress', Progress(done, changes.length, width: 140)),
          if (tasks.isNotEmpty) ...[
            Prop('Tasks', Text('${tasks.length}, $tasksDone done', style: T.body)),
            Prop('Task progress', Progress(tasksDone, tasks.length, width: 140)),
          ],
          if (reqs > 0) Prop('Requirements', Text('$reqs changed', style: T.body)),
          Prop('Source', Text(_source(m), style: T.small)),
        ],
      ),
    );
  }

  String _source(Milestone? m) {
    if (m == null) return 'changes not archived and not planned';
    if (m.path.isNotEmpty) return m.path;
    if (m.planned) return "planned by hand: a task's milestone: field or a proposal's Milestone: line, no milestone file";
    return 'archive dates, one per month';
  }
}
