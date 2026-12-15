part of 'workspace.dart';

/// Optimistic file edits, status/priority/milestone writes, checks, and create helpers.
mixin WorkspaceEdits on Workspace {
  @override
  Future<String?> edit(String path, List<LineEdit> edits) async {
    final lines = _files[path];
    if (lines == null) return '$path is not loaded';
    edits = [...edits, ..._milestoneNameFix(path, edits)];
    final span = UiTiming.instance.span('tasks.edit');
    _files[path] = applyEdits(lines, edits);
    _beginWrite(path);
    _ownWrites[path] = DateTime.now();
    _forget(path);
    _rebuild();
    _notify();
    span.mark('optimistic');
    span.markPainted();
    final err = await session.run((b) => b.setLines(path, edits));
    _endWrite(path);
    _ownWrites[path] = DateTime.now(); // its git hint comes after the write
    span.mark('saved');
    if (err != null) await load();
    span.end();
    return err ?? await _fixProposalOf(path);
  }

  /// Status of a task, kept in sync in its change's proposal and in index.tsv.
  @override
  Future<String?> setTaskStatus(Task t, String status) async {
    if (t.status == status) return null;
    final err = await edit(t.path, [taskStatusEdit(t, status)]);
    if (err != null) return err;
    final c = changeFor(t);
    final ce = c == null ? null : changeStatusEdit(c, status);
    if (ce != null) {
      final e = await edit(c!.proposal!.path, [ce]);
      if (e != null) return e;
    }
    final index = _files['index.tsv'];
    final ie = index == null ? null : indexStatusEdit(index, t.id, status);
    if (ie != null) return edit('index.tsv', [ie]);
    return null;
  }

  @override
  Future<String?> setTaskPriority(Task t, String priority) =>
      t.priority == priority ? Future.value(null) : edit(t.path, [taskPriorityEdit(t, priority)]);

  /// The name and the file id to write for a milestone picked by [name]: the file's title and id,
  /// or the name alone when it has no file.
  (String, String) _milestoneRef(String name) {
    final m = milestoneFile('', name.trim());
    return m == null ? (name.trim(), '') : (m.name, m.id);
  }

  /// Plan a task for the milestone [name] ('' takes the plan off): its `milestone:` field, and
  /// `milestone_id:` when the milestone has a file.
  @override
  Future<String?> setTaskMilestone(Task t, String name) => UiTiming.instance.time('tasks.setMilestone', () async {
    final (n, id) = _milestoneRef(name);
    if (t.milestone == n && t.milestoneId == id) return null;
    return edit(t.path, taskMilestoneEdits(t, n, id: id));
  });

  /// Plan a change: through its task when it has one (the task owns the milestone), else the
  /// proposal's `Milestone:` and `Milestone-Id:` lines.
  @override
  Future<String?> setChangeMilestone(Change c, String name) {
    final t = taskFor(c);
    if (t != null) return setTaskMilestone(t, name);
    return UiTiming.instance.time('tasks.setMilestone', () async {
      final (n, id) = _milestoneRef(name);
      if (c.milestone == n && c.milestoneId == id) return null;
      if (c.proposal == null) return '${c.dir} has no proposal.md';
      final edits = changeMilestoneEdits(c, n, id: id);
      return edits.isEmpty ? null : edit(c.proposal!.path, edits);
    });
  }

  /// Set a task's due date (`YYYY-MM-DD`, '' for none): that one line of its file.
  @override
  Future<String?> setTaskDue(Task t, String day) => _setDue(t.path, () => taskDueEdit(t, day));

  /// The same for a change's own `Due:` line; its task keeps its own date.
  @override
  Future<String?> setChangeDue(Change c, String day) => c.proposal == null
      ? Future.value('${c.dir} has no proposal.md')
      : _setDue(c.proposal!.path, () => changeDueEdit(c, day));

  Future<String?> _setDue(String path, LineEdit? Function() make) => UiTiming.instance.time('tasks.setDue', () async {
    final LineEdit? change;
    try {
      change = make();
    } on StateError catch (e) {
      return e.message;
    }
    return change == null ? null : edit(path, [change]);
  });

  /// Toggle a checkbox. Ticking the last open box of a task (or of its change's tasks.md) moves the
  /// task on: to Needs Test when only hand checks are left, to Done when nothing is.
  ///
  /// [cycle]: go one step round the marks (open, x, ., ~, n) instead of ticking.
  @override
  Future<String?> toggleCheck(String path, Check c, {bool cycle = false}) async {
    final lines = _files[path];
    if (lines == null || c.line >= lines.length) return '$path changed; refresh';
    final err = await edit(path, [toggleCheckEdit(lines, c, cycle: cycle)]);
    if (err != null || nextMark(c.mark, cycle: cycle) != 'x') return err;
    return _autoStatus(path);
  }

  /// After a tick in [path]: the task's checks, or its change's Build / Verify groups.
  Future<String?> _autoStatus(String path) async {
    final task = _taskOf[path];
    final change = task == null ? allChanges.where((c) => c.tasks?.path == path).firstOrNull : null;
    final t = task ?? (change == null ? null : taskFor(change));
    if (t == null) return null;
    final groups = change?.checkGroups ?? [];
    bool isVerify(String title) => title.toLowerCase().contains('verify');
    final next = autoStatusAfterTick(
      status: t.status,
      build: task != null
          ? [...task.acceptance, ...task.definitionOfDone]
          : [for (final (title, cs) in groups) if (!isVerify(title)) ...cs],
      verify: task != null ? task.verify : [for (final (title, cs) in groups) if (isVerify(title)) ...cs],
      statuses: statuses,
    );
    if (next == null) return null;
    final from = t.status;
    final err = await setTaskStatus(t, next);
    if (err == null) autoStatus.value = AutoStatus(t.id, from, next);
    return err;
  }

  /// Undo an [AutoStatus]: put the task's status back.
  @override
  Future<String?> undoAutoStatus(AutoStatus a) async {
    final t = task(a.taskId);
    if (t == null) return null;
    final err = await setTaskStatus(t, a.from);
    if (err == null) autoStatusUndone.value = a;
    return err;
  }

  /// What the agent is asked to do for "New change".
  @override
  String newChangePrompt(String sentence) {
    final n = nextTaskNumber;
    final t = tracking;
    return [
      'Draft an OpenSpec change for this, in this repo, and stop there (no code):',
      '',
      sentence.trim(),
      '',
      if (t != null && t.elsewhere) ...[
        'The planning files are in ${t.root} (named by ${t.file}); the paths below are relative to it.',
        '',
      ],
      if (project != null) ...['Give the task the label "$project" (this repo\'s project there).', ''],
      'Follow openspec/config.yaml and the layout of the other folders in openspec/changes/:',
      '- openspec/changes/<id>/proposal.md with "# <title>", "Status: To Do (backlog TASK-$n)", ## Why,',
      '  ## What Changes, ## Impact;',
      '- openspec/changes/<id>/tasks.md with "## 1. Build" and "## 2. Verify" checklists, kept apart;',
      '- spec deltas in openspec/changes/<id>/specs/<capability>/spec.md (## ADDED / MODIFIED / REMOVED',
      '  Requirements, ### Requirement: and #### Scenario: blocks) only if behavior changes;',
      '- the matching Backlog.md task backlog/tasks/task-$n - <slug>.md (front matter id: TASK-$n,',
      '  title, status: To Do, created_date, labels, dependencies) with ## Description and ## Verify,',
      '  like the other task files;',
      '- the row for TASK-$n in index.tsv if the file exists.',
      'Use <id> = "$n-<short-slug>". Touch nothing else.',
    ].join('\n');
  }

  /// Start an agent (claude -p) that drafts a change and its task. Returns (error, job id).
  @override
  Future<(String?, int?)> newChange(String sentence) async {
    int? id;
    final err = await session.run((b) async {
      id = await b.startJob(
        'claude',
        ['-p', '--permission-mode', 'acceptEdits', '--allowedTools', 'Read,Write,Edit,Glob,Grep'],
        stdin: newChangePrompt(sentence),
        label: 'new change: ${sentence.trim()}',
      );
    });
    return (err, id);
  }

  /// Over every project's tasks: they share the numbers.
  @override
  int get nextTaskNumber => allTasks.fold<int>(0, (n, t) => t.number > n ? t.number : n) + 1;

  /// Create a task file (Backlog.md format). Returns (error, new task id).
  @override
  Future<(String?, String)> createTask({
    required String title,
    String status = 'To Do',
    List<String> labels = const [],
    List<String> description = const [],
    List<String> originalNotes = const [],
  }) async {
    final n = nextTaskNumber;
    final p = project;
    final (path, lines) = newTaskFile(
      number: n,
      title: title,
      status: status,
      labels: p == null || projects.of(labels).contains(projects.canonical(p))
          ? labels
          : ['${Projects.prefix}${projects.canonical(p)}', ...labels],
      description: description,
      originalNotes: originalNotes,
    );
    _beginWrite(path);
    final err = await session.run((b) => b.create(path, lines));
    _endWrite(path);
    if (err == null) {
      _files[path] = lines;
      _forget(path);
      _rebuild();
      _notify();
    }
    return (err, 'TASK-$n');
  }
}