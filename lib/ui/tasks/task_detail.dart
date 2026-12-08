import 'package:material_ui/material_ui.dart';

import '../../tasks/browser.dart' show TaskBrowser;
import '../../tasks/markdown.dart';
import '../../tasks/model.dart';
import '../../tasks/workspace.dart';
import '../theme.dart';
import '../widgets.dart';
import 'detail_parts.dart';
import 'due_menu.dart';
import 'icons.dart';
import 'milestone_menu.dart';
import 'pull_request_button.dart';
import 'rich.dart';

/// What the detail panels can ask the Tasks view to do.
abstract class TaskActions {
  void openTask(String id);
  void openChange(Change c);
  void close();

  /// The detail panel's widen / narrow toggle.
  PanelWiden get widen;
  void openInNeovim(String path, int line);

  /// There is an editor to open files in (Neovim, or in a local folder the one Settings names); the
  /// controls that open one are not drawn without it.
  bool get hasEditor;

  /// What the open controls call it: `Neovim` or `editor` (`Session.editorWord`).
  String get editorWord;
  Future<void> setStatus(Task t, String status);
  Future<void> setPriority(Task t, String priority);

  /// Plan a change for a milestone ('' for none); through its task when it has one.
  Future<void> setChangeMilestone(Change c, String name);
  Future<void> setMilestone(Task t, String name);

  /// The day the due dates are measured from.
  DateTime get today;

  /// A due date (`YYYY-MM-DD`, '' for none) of a task, or of a proposal's own `Due:` line.
  Future<void> setDue(Task t, String day);
  Future<void> setChangeDue(Change c, String day);

  /// A new milestone, as a Backlog.md milestone file (picked as "New milestone…").
  void createMilestone(String name, DateTime? due);
  Future<void> toggleCheck(String path, Check c, {bool cycle = false});

  /// Open the review of [branch]; [t] null: for a proposal without a task.
  Future<void> review(Task? t, String branch);
  Future<void> linkBranch(Task t, String? branch);
}

String priorityLabel(String p) => p.isEmpty ? 'No priority' : p[0].toUpperCase() + p.substring(1);

/// A Backlog.md task: properties, then its sections, checklists and original notes.
///
/// Not keyed by the task in the view: the next task updates these elements in place. So the parts
/// are keyed by what they are (a section by its title), a same section of the next task reuses its
/// elements, and the state that belongs to one task (the folded original notes, a check row) is
/// keyed by the file and, for a row, its line.
class TaskDetail extends StatelessWidget {
  const TaskDetail({super.key, required this.task, required this.ws, required this.actions, this.scroll});

  final Task task;
  final Workspace ws;
  final TaskActions actions;

  /// The scroll of the sections; the view puts it back to the top on a new selection.
  final ScrollController? scroll;

  void _check(Check c, bool cycle) => actions.toggleCheck(task.path, c, cycle: cycle);

  @override
  Widget build(BuildContext context) {
    final t = task;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelHeader(
          kicker: t.id,
          title: t.title,
          onClose: actions.close,
          widen: actions.widen,
          actions: [
            if (actions.hasEditor)
              OpenInNeovimButton(
                onTap: () => actions.openInNeovim(t.path, 1),
                tip: 'Open the file in ${inEditor(actions.editorWord)} (o)',
              ),
          ],
        ),
        Expanded(
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.only(bottom: 30),
            children: [
              _TaskProps(task: t, ws: ws, actions: actions),
              const Divider(height: 1),
              ..._sections(),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _sections() {
    final t = task;
    return [
      if (t.description.isNotEmpty)
        DetailSection(
          'Description',
          Blocks(t.description, onTask: actions.openTask, onCheck: _check, owner: t.path),
          key: const ValueKey('section Description'),
        ),
      for (final (title, checks) in [
        ('Acceptance criteria', t.acceptance),
        ('Verify', t.verify),
        ('Definition of done', t.definitionOfDone),
      ])
        if (checks.isNotEmpty)
          ChecksSection(
            key: ValueKey('checks $title'),
            title: title,
            checks: checks,
            onCheck: _check,
            onTask: actions.openTask,
            owner: t.path,
          ),
      for (final s in t.otherSections)
        DetailSection(
          s.title,
          Blocks(blocksIn(t.lines, s.start + 1, s.end), onTask: actions.openTask, onCheck: _check, owner: t.path),
          key: ValueKey('section ${s.title}'),
        ),
      if (t.originalNotes.isNotEmpty) _OriginalNotes(t.originalNotes, key: ValueKey('notes ${t.path}')),
    ];
  }
}

/// The properties block: status, priority, labels, links, branch, dates, file.
class _TaskProps extends StatelessWidget {
  const _TaskProps({required this.task, required this.ws, required this.actions});

  final Task task;
  final Workspace ws;
  final TaskActions actions;

  @override
  Widget build(BuildContext context) {
    final t = task;
    final change = ws.changeFor(t);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
      child: Column(
        children: [
          Prop('Status', _statusMenu()),
          Prop('Priority', _priorityMenu()),
          Prop('Milestone', MilestoneMenu(
              value: ws.taskMilestone(t),
              choices: milestoneChoices(ws),
              tip: "Milestone (the task's milestone: field)",
              onPick: (m) => actions.setMilestone(t, m),
              onCreate: actions.createMilestone,
            )),
          Prop('Due', _dueMenu()),
          if (t.labels.isNotEmpty) Prop('Labels', pillRow(t.labels.map(labelPill).toList())),
          if (change != null)
            Prop('Change', LinkChip(icon: Icons.description_outlined, label: change.title, onTap: () => actions.openChange(change))),
          if (t.dependencies.isNotEmpty) Prop('Blocked by', _dependencies()),
          Prop('Branch', _branch()),
          if (t.created.isNotEmpty) Prop('Created', Text(t.created, style: T.small)),
          Prop('File', LinkText(
              t.path,
              tooltip: actions.hasEditor ? 'open in ${inEditor(actions.editorWord)}; Ctrl+click: in a new nvim-qt' : null,
              onTap: actions.hasEditor ? () => actions.openInNeovim(t.path, 1) : null,
            )),
        ],
      ),
    );
  }

  /// The linked branch, and under it (the row is full) the Pull request button when there is a
  /// branch to review, linked or only named by its commits.
  Widget _branch() {
    final branches = ws.reviewBranches(task);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        _BranchProp(task: task, ws: ws, actions: actions),
        if (branches.isNotEmpty)
          PullRequestButton(branches: branches, onPick: (b) => actions.review(task, b)),
      ],
    );
  }

  Widget _dueMenu() => DueMenu(
    value: task.due,
    raw: task.dueRaw,
    today: actions.today,
    open: TaskBrowser.isOpen(task),
    tip: "Due date (the task's due_date: field)",
    onPick: (day) => actions.setDue(task, day),
  );

  Widget _statusMenu() => ChoiceMenu(
    value: task.status,
    options: ws.statuses,
    icon: StatusIcon.new,
    label: (s) => s,
    tip: 'Status (S)',
    onPick: (s) => actions.setStatus(task, s),
  );

  Widget _priorityMenu() => ChoiceMenu(
    value: task.priority,
    options: priorities,
    icon: PriorityIcon.new,
    label: priorityLabel,
    tip: 'Priority (P)',
    onPick: (p) => actions.setPriority(task, p),
  );

  Widget _dependencies() => pillRow([
    for (final d in task.dependencies) LinkChip(icon: Icons.link, label: d, onTap: () => actions.openTask(d)),
  ]);
}

/// The task's branch with Review, commits ahead and Unlink; or a menu to link one.
class _BranchProp extends StatelessWidget {
  const _BranchProp({required this.task, required this.ws, required this.actions});

  final Task task;
  final Workspace ws;
  final TaskActions actions;

  @override
  Widget build(BuildContext context) {
    final branch = ws.branchFor(task);
    if (branch == null) return _LinkBranchMenu(branches: _candidates(), onPick: (b) => actions.linkBranch(task, b));
    final ahead = ws.ahead[branch] ?? 0;
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: LinkChip(icon: Icons.call_split, label: branch, onTap: () => actions.review(task, branch)),
          ),
        ),
        if (ahead > 0)
          Flexible(
            child: Text('  $ahead commit${ahead == 1 ? '' : 's'} ahead', style: T.tiny, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        if (ws.links[task.id] == branch) _UnlinkButton(onTap: () => actions.linkBranch(task, null)),
        const SizedBox(width: 8),
        SmallButton('Review', icon: Icons.merge_type, primary: true, onPressed: () => actions.review(task, branch)),
      ],
    );
  }

  List<String> _candidates() => [
    for (final b in ws.branches?.list ?? []) if (b.name != ws.defaultBranch) b.name,
  ];
}

class _LinkBranchMenu extends StatelessWidget {
  const _LinkBranchMenu({required this.branches, required this.onPick});

  final List<String> branches;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: 'Link a branch',
    color: C.surface2,
    onSelected: onPick,
    itemBuilder: (_) => [for (final b in branches) PopupMenuItem(value: b, height: 32, child: Text(b, style: T.body))],
    child: const Text('Link a branch…', style: TextStyle(fontSize: 12, color: C.accent)),
  );
}

class _UnlinkButton extends StatelessWidget {
  const _UnlinkButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Unlink',
    visualDensity: VisualDensity.compact,
    iconSize: 14,
    onPressed: onTap,
    icon: const Icon(Icons.link_off, color: C.muted),
  );
}

/// The notes the task was promoted from, folded until asked for.
class _OriginalNotes extends StatefulWidget {
  const _OriginalNotes(this.lines, {super.key});

  final List<String> lines;

  @override
  State<_OriginalNotes> createState() => _OriginalNotesState();
}

class _OriginalNotesState extends State<_OriginalNotes> {
  bool _open = false;

  void _toggle() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) => DetailSection(
    'Original notes',
    _open ? _NotesBox(widget.lines) : const SizedBox.shrink(),
    trailing: LinkText(_open ? 'hide' : 'show ${widget.lines.length} lines', onTap: _toggle),
  );
}

class _NotesBox extends StatelessWidget {
  const _NotesBox(this.lines);

  final List<String> lines;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: C.surface2, borderRadius: BorderRadius.circular(5)),
    child: Text(lines.join('\n'), style: T.code.copyWith(fontSize: 12, color: C.muted)),
  );
}
