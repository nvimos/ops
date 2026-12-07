part of 'workspace.dart';

/// Branch marks, ahead counts, and task/change branch resolution.
mixin WorkspaceGit on Workspace {
  @override
  String get defaultBranch {
    final names = branches?.list.map((b) => b.name).toSet() ?? {};
    return names.contains('main') ? 'main' : (names.contains('master') ? 'master' : (branches?.current ?? 'main'));
  }

  /// Link a task to a branch by hand (null unlinks); counts its commits.
  @override
  Future<void> linkBranch(Task t, String? branch) async {
    if (branch == null) {
      links.remove(t.id);
    } else {
      links[t.id] = branch;
    }
    await _countAhead();
    _notify();
  }

  /// Read the commit marks again when a branch tip moved: one git call for all branches, none for
  /// an index or a planning change. An older relay has no such call: no marks, the name rule.
  @override
  Future<void> readMarks() async {
    final b = session.backend, list = branches?.list ?? const <Branch>[];
    if (b == null || _disposed || list.isEmpty) return;
    final base = defaultBranch;
    final key = [session.epoch, base, for (final x in list) '${x.name} ${x.sha}'].join('\n');
    if (key == _marksKey) return;
    _marksKey = key;
    var next = BranchMarks.empty;
    try {
      final commits = await UiTiming.instance.time('tasks.marks', () => b.branchMessages(base));
      if (_disposed || key != _marksKey) return; // a tip moved meanwhile: a newer read has it
      next = BranchMarks.of(commits, previous: marks);
    } catch (_) {
      if (_disposed || key != _marksKey) return;
      _marksKey = null; // the next git hint tries again
    }
    final same = marks.isEmpty && next.isEmpty;
    marks = next;
    if (same) return;
    await _countAhead(missing: true);
    _notify();
  }

  /// The loaded tasks and proposals the marks are looked up in, made once per parse (over every
  /// project's: they share the ids).
  @override
  MarkTargets get markTargets {
    final of = (allTasks, allChanges); // equal while both lists are the same instances
    if (_targets == null || _targetsOf != of) {
      _targetsOf = of;
      _targets = MarkTargets(allTasks, allChanges);
    }
    return _targets!;
  }

  /// [missing]: only the linked branches without a count yet (their marks were just read).
  @override
  Future<void> _countAhead({bool missing = false}) async {
    final b = session.backend;
    if (b == null) return;
    final linked = <String>{for (final t in tasks) ?branchFor(t)};
    ahead.removeWhere((name, _) => !linked.contains(name));
    for (final name in linked) {
      if (missing && ahead.containsKey(name)) continue;
      try {
        ahead[name] = (await b.log(defaultBranch, name)).length;
      } catch (_) {}
    }
  }


  bool _hasBranch(String name) => branches?.list.any((b) => b.name == name) ?? false;

  /// The branch linked by hand, while it exists.
  String? _linked(Task t) {
    final manual = links[t.id];
    return manual != null && _hasBranch(manual) ? manual : null;
  }

  /// The one branch of a task: linked by hand, else the one whose commits name the task, else the
  /// one the name rule finds. When several branches name the task, the name rule picks among them,
  /// or there is none: no branch is picked in silence.
  @override
  String? branchFor(Task t) {
    final manual = _linked(t);
    if (manual != null) return manual;
    final marked = marks.task(t.id).where(_hasBranch).toList();
    if (marked.length == 1) return marked.single;
    final named = _namedAfter(t);
    return marked.isEmpty || marked.contains(named) ? named : null;
  }

  /// The branches the Pull request button of a task offers: the one linked by hand, else every
  /// one whose commits name the task, else the one the name rule finds.
  @override
  List<String> reviewBranches(Task t) {
    final manual = _linked(t);
    if (manual != null) return [manual];
    final marked = marks.task(t.id).where(_hasBranch).toList();
    return marked.isEmpty ? [?_namedAfter(t)] : marked;
  }

  /// The same for a proposal: its task's hand link, else the branches whose commits name the
  /// proposal, then its task's. Without a task: those, else the branch with its id in the name.
  @override
  List<String> changeReviewBranches(Change c) {
    final t = taskFor(c);
    final manual = t == null ? null : _linked(t);
    if (manual != null) return [manual];
    final marked = marks.proposal(c.id).where(_hasBranch);
    if (t != null) return {...marked, ...reviewBranches(t)}.toList();
    if (marked.isNotEmpty) return marked.toList();
    final id = c.id.toLowerCase(), base = defaultBranch;
    return [?branches?.list.where((b) => b.name != base && b.name.toLowerCase().contains(id)).firstOrNull?.name];
  }

  /// The name rule: the task's id (task-17, task_17) or its change's id in the branch name.
  String? _namedAfter(Task t) {
    final list = branches?.list ?? [];
    final n = t.number;
    final re = RegExp('task[-_]?$n(?!\\d)', caseSensitive: false);
    final change = changeFor(t);
    for (final b in list) {
      if (b.name == defaultBranch) continue;
      if (re.hasMatch(b.name)) return b.name;
      if (change != null && b.name.toLowerCase().contains(change.id.toLowerCase())) return b.name;
    }
    return null;
  }
}