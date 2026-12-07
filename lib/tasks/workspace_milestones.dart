part of 'workspace.dart';

/// Milestone files, planning maps, and create-milestone.
mixin WorkspaceMilestones on Workspace {
  /// The milestone file an id and a name mean: by the id first when it names a file (so a renamed
  /// milestone still resolves, and the id wins when the two disagree), else the name matched
  /// against the ids (`m-3`), then the titles, ignoring case. Null for a name without a file.
  @override
  Milestone? milestoneFile(String id, String name) {
    final byId = id.isEmpty ? null : _milestoneByKey[id.toLowerCase()];
    if (byId != null && byId.id.toLowerCase() == id.toLowerCase()) return byId;
    return name.isEmpty ? null : _milestoneByKey[name.toLowerCase()];
  }

  /// The milestone name an id and a name come to: the file's current title, else the name.
  String _milestoneName(String id, String name) => milestoneFile(id, name)?.name ?? name;

  /// The milestone a task is planned for (its `milestone_id`, else its `milestone:`); '' for none.
  @override
  String taskMilestone(Task t) => _milestoneName(t.milestoneId, t.milestone);

  /// The milestone a change is planned for by hand: its task's when it has a task, else the
  /// proposal's own `Milestone:` / `Milestone-Id:` lines; '' when neither.
  @override
  String plannedMilestone(Change c) {
    final t = taskFor(c);
    return t != null ? taskMilestone(t) : _milestoneName(c.milestoneId, c.milestone);
  }

  /// A task whose `milestone_id` (or a task-less proposal whose `Milestone-Id:`) names a file with
  /// another title (renamed since): the edit that writes the current title into its name line,
  /// unless [edits] touch that line already. Only on an edit of the file, never just from reading.
  @override
  List<LineEdit> _milestoneNameFix(String path, List<LineEdit> edits) {
    final (lines, i, id, name, line) = switch (_taskOf[path]) {
      final t? => (t.lines, t.front.keyLines['milestone'] ?? -1, t.milestoneId, t.milestone, (String n) => 'milestone: ${yamlScalar(n)}'),
      null => switch (_ownProposal(path)) {
        final c? => (c.proposal!.lines, c.milestoneLine, c.milestoneId, c.milestone, (String n) => 'Milestone: $n'),
        null => (const <String>[], -1, '', '', (String n) => n),
      },
    };
    final m = id.isEmpty ? null : milestoneFile(id, '');
    if (i < 0 || m == null || m.name == name) return [];
    if (edits.any((e) => e.first <= i && i < e.last || e.first == i)) return [];
    return [LineEdit(i, i + 1, [line(m.name)], expect: [lines[i]])];
  }

  /// The change whose own `proposal.md` is [path], when it has no task (with a task, the task
  /// holds the milestone).
  Change? _ownProposal(String path) {
    final dir = Workspace._changeDir(path);
    final c = dir == null ? null : _changeOf[dir];
    if (c == null || c.proposal?.path != path || taskFor(c) != null) return null;
    return c;
  }

  /// After an edit of another file of a change (a box in its tasks.md): the proposal's stale
  /// milestone name, if any, gets the current title too, as an edit of the proposal itself would.
  @override
  Future<String?> _fixProposalOf(String path) async {
    final dir = Workspace._changeDir(path);
    final p = dir == null ? null : _changeOf[dir]?.proposal?.path;
    if (p == null || p == path || _milestoneNameFix(p, const []).isEmpty) return null;
    return edit(p, const []);
  }

  /// A new Backlog.md milestone file (`backlog/milestones/m-<N> - <title>.md`) for [title], unless
  /// one with that title exists. In memory first, so a task can be planned for it at once.
  @override
  Future<String?> createMilestone(String title, {DateTime? due, String description = ''}) async {
    title = title.trim();
    if (title.isEmpty || milestoneFile('', title) != null) return null;
    final span = UiTiming.instance.span('tasks.createMilestone');
    final (path, lines) = newMilestoneFile(nextMilestoneId(milestoneFiles), title, due: due, description: description);
    _files[path] = lines;
    _ownWrites[path] = DateTime.now();
    _rebuild();
    _notify();
    span.markPainted();
    final err = await session.run((b) => b.create(path, lines));
    _ownWrites[path] = DateTime.now();
    if (err != null) await load();
    span.end();
    return err;
  }

  /// The milestones from the milestone files or the archive months, plus the planned ones.
  @override
  void _planMilestones() {
    final planned = plannedMilestone;
    final dated = milestonesFromFile ? milestoneFiles : monthlyMilestones(changes.where((c) => planned(c).isEmpty).toList());
    final tasksPlanned = [
      for (final t in tasks)
        if (taskMilestone(t) case final n when n.isNotEmpty) (task: t, name: n),
    ];
    final plan = planMilestones(dated, [
      for (final c in changes) (key: c.dir, archived: c.archived, archiveDate: c.archiveDate, planned: planned(c)),
      // a task planned for a milestone no change is in still makes it a milestone
      for (final p in tasksPlanned) (key: 'task:${p.task.path}', archived: p.task.archived, archiveDate: null, planned: p.name),
    ]);
    milestones = plan.milestones;
    _milestoneOf = plan.of;
    _planTasks(tasksPlanned);
  }

  /// Each planned task under its milestone, and its proposal: the change it names
  /// ([Task.changeRef]; an active folder wins over an archived one), else the change whose
  /// Status line names it ([changeFor]).
  void _planTasks(List<({Task task, String name})> planned) {
    final byId = <String, Change>{
      for (final archived in [true, false])
        for (final c in allChanges)
          if (c.archived == archived) c.id.toLowerCase(): c,
    };
    final tasksOf = <String, List<Task>>{};
    final proposalOf = <String, Change>{};
    for (final (:task, :name) in planned) {
      tasksOf.putIfAbsent(name, () => []).add(task);
      final c = task.changeRef.isEmpty ? changeFor(task) : byId[task.changeRef.toLowerCase()] ?? changeFor(task);
      if (c != null) proposalOf[task.id] = c;
    }
    _tasksOf = tasksOf;
    _proposalOf = proposalOf;
  }

  /// The changes of the milestone named [name] ([openMilestone] included).
  @override
  List<Change> changesOf(String name) => changes.where((c) => _milestoneOf[c.dir] == name).toList();

  /// The tasks planned for the milestone named [name] (by their `milestone:` field), in task order.
  @override
  List<Task> tasksOf(String name) => _tasksOf[name] ?? const [];

  /// The proposal a planned task belongs to, if any (see [_planTasks]).
  @override
  Change? proposalOf(Task t) => _proposalOf[t.id];
}