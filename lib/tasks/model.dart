import 'markdown.dart';

/// Statuses of this workspace, in board order. Backlog.md's config may define its own.
const defaultStatuses = ['To Do', 'In Progress', 'Needs Test', 'Done', 'Dropped'];

final _dayRe = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// A due date: `YYYY-MM-DD`, a day that exists, with no time; null for anything else (the value
/// stays in its file as it is).
DateTime? parseDay(String value) {
  final m = _dayRe.firstMatch(value.trim());
  if (m == null) return null;
  final y = int.parse(m.group(1)!), mo = int.parse(m.group(2)!), d = int.parse(m.group(3)!);
  final day = DateTime(y, mo, d);
  return day.month == mo && day.day == d ? day : null; // 2026-02-30 would roll over
}

/// A Backlog.md task file.
class Task {
  Task({
    required this.path,
    required this.lines,
    required this.front,
    required this.sections,
    required this.archived,
    required this.mtime,
  });

  final String path;
  final List<String> lines;
  final FrontMatter front;
  final List<Section> sections;
  final bool archived;
  final DateTime mtime;

  // A task is never edited, the workspace replaces it; so what is parsed out of it is parsed once
  // (`late final`). The rows, the sidebar counts and the inbox read these for every task per frame.

  late final String id = front.str('id');
  late final String title = front.str('title');
  late final String status = front.str('status');
  late final String priority = front.str('priority');
  late final List<String> labels = List.unmodifiable(front.list('labels'));
  late final List<String> dependencies = List.unmodifiable(front.list('dependencies'));

  /// What the filter matches, lowercased once: id, title and labels.
  late final String searchText = '$id $title ${labels.join(' ')}'.toLowerCase();

  /// Backlog.md's `milestone:`, the milestone the task is planned for; empty when none.
  late final String milestone = front.str('milestone').trim();

  /// `milestone_id: m-<N>`, an Ops key next to `milestone:` (Backlog.md doesn't know it): which
  /// milestone file the name meant, so a renamed milestone still resolves. Empty when none.
  late final String milestoneId = front.str('milestone_id').trim();

  /// What `due_date:` holds, as written; empty when the key is missing or has no value.
  late final String dueRaw = switch (front.values['due_date']) {
    null => '',
    final List<Object?> l => l.join(', '),
    final v => '$v'.trim(),
  };

  /// The day the task is due; null when there is none or [dueRaw] is not a date.
  late final DateTime? due = parseDay(dueRaw);

  /// The OpenSpec change the task names as its proposal, by id: the first `Part of the OpenSpec
  /// change `<id>`` or `Change: `openspec/changes/<id>/`` (an archived folder's date dropped).
  /// Empty when the task names none; several tasks may name one change.
  late final String changeRef = _changeRef();

  String _changeRef() {
    for (final l in lines) {
      final m = _changeRefRe.firstMatch(l);
      if (m != null) return m.group(1)!.replaceFirst(_datePrefix, '');
    }
    return '';
  }

  static final _changeRefRe = RegExp(r'(?:OpenSpec change\s+|Change:\s*)`(?:openspec/changes/(?:archive/)?)?([^`/]+)/?`');
  static final _datePrefix = RegExp(r'^\d{4}-\d{2}-\d{2}-');
  String get created => front.str('created_date');
  /// A creation date recorded elsewhere in the task, for when `created_date` is no use: a label
  /// `created:2026-01-31` (or `created-2026-01-31`), else the front matter's `created_at` or
  /// `created`. Empty when there is none. How it is recorded is not settled yet.
  late final String createdHint = _createdHint();

  String _createdHint() {
    for (final l in labels) {
      final m = _createdTag.firstMatch(l);
      if (m != null) return m.group(1)!;
    }
    final v = front.str('created_at').isNotEmpty ? front.str('created_at') : front.str('created');
    return v;
  }

  static final _createdTag = RegExp(r'^created[:=-](\d{4}-\d{2}-\d{2})');
  int get ordinal => int.tryParse(front.str('ordinal')) ?? 0;
  late final int number = int.tryParse(id.replaceAll(_nonDigit, '')) ?? 0;
  static final _nonDigit = RegExp(r'\D');

  Section? section(String name) => findSection(sections, (t) => t == name.toLowerCase(), level: 2);

  List<Block> get description {
    final s = section('Description');
    return s == null ? [] : blocksIn(lines, s.start + 1, s.end);
  }

  late final List<Check> acceptance = List.unmodifiable(checksIn(lines, section('Acceptance Criteria')));
  late final List<Check> verify = List.unmodifiable(checksIn(lines, section('Verify')));
  late final List<Check> definitionOfDone = List.unmodifiable(checksIn(lines, section('Definition of Done')));

  /// The fenced block under "Original notes", if any.
  List<String> get originalNotes {
    final s = section('Original notes');
    if (s == null) return [];
    for (final b in blocksIn(lines, s.start + 1, s.end)) {
      if (b is CodeBlock) return b.lines;
    }
    return [];
  }

  /// Sections other than the ones rendered on their own.
  List<Section> get otherSections => sections
      .where(
        (s) =>
            s.level == 2 &&
            !{
              'description',
              'acceptance criteria',
              'verify',
              'definition of done',
              'original notes',
            }.contains(s.title.toLowerCase()),
      )
      .toList();

  int get statusLine => front.keyLines['status'] ?? -1;
}

enum DeltaOp { added, modified, removed, renamed }

class Scenario {
  Scenario(this.name, this.steps);
  final String name;
  final List<String> steps;
}

/// A requirement, in a living spec or in a change's delta.
class Requirement {
  Requirement(this.name, this.text, this.scenarios, this.start, this.end);
  final String name;
  final String text;
  final List<Scenario> scenarios;

  /// Lines of the `### Requirement:` block in its file: [start, end).
  final int start, end;
}

class Delta {
  Delta(this.capability, this.op, this.requirement, this.lines);
  final String capability;
  final DeltaOp op;
  final Requirement requirement;

  /// The raw lines of the requirement block (for merging into the living spec).
  final List<String> lines;
}

/// An OpenSpec change folder.
class Change {
  Change({
    required this.id,
    required this.dir,
    required this.archived,
    required this.archiveDate,
    required this.proposal,
    required this.tasks,
    required this.design,
    required this.deltas,
    required this.mtime,
  });

  final String id;
  final String dir;
  final bool archived;
  final DateTime? archiveDate;
  final Doc? proposal, tasks, design;
  final List<Delta> deltas;
  final DateTime mtime;

  // Never edited, replaced (see Task): parsed once.

  late final String title = proposal?.sections.where((s) => s.level == 1).firstOrNull?.title ?? id;

  /// What the filter matches, lowercased once: id and title.
  late final String searchText = '$id $title'.toLowerCase();

  /// The proposal's `Status: X (backlog TASK-n)` line.
  late final int statusLine = proposal?.lines.indexWhere((l) => l.startsWith('Status:')) ?? -1;

  late final String status = statusLine < 0
      ? (archived ? 'Done' : 'To Do')
      : _statusRe.firstMatch(proposal!.lines[statusLine])?.group(1) ?? '';

  /// The linked Backlog.md task id, from the Status line.
  late final String? taskId =
      statusLine < 0 ? null : _taskRe.firstMatch(proposal!.lines[statusLine])?.group(0)?.toUpperCase();

  /// The proposal header's `Tags: a, b` line; its project tags count for a change without a task.
  late final List<String> tags = [
    for (final l in proposal?.lines.take(headerEnd) ?? const <String>[])
      if (l.startsWith('Tags:'))
        for (final t in l.substring('Tags:'.length).split(',')) if (t.trim().isNotEmpty) t.trim(),
  ];

  /// The proposal's own `Milestone: X` line; it counts only for a change without a task (a task's
  /// `milestone:` field owns the milestone of its change).
  late final int milestoneLine = proposal?.lines.indexWhere(_milestoneRe.hasMatch) ?? -1;

  late final String milestone =
      milestoneLine < 0 ? '' : _milestoneRe.firstMatch(proposal!.lines[milestoneLine])!.group(1)!.trim();

  /// `Milestone-Id: m-<N>` right under it, as `milestone_id` in a task.
  late final int milestoneIdLine = proposal?.lines.indexWhere(_milestoneIdRe.hasMatch) ?? -1;

  late final String milestoneId =
      milestoneIdLine < 0 ? '' : _milestoneIdRe.firstMatch(proposal!.lines[milestoneIdLine])!.group(1)!.trim();

  /// Where the proposal's header ends: its first `##` heading. `Due:` belongs above it.
  late final int headerEnd =
      proposal?.sections.where((s) => s.level >= 2).firstOrNull?.start ?? proposal?.lines.length ?? 0;

  /// The proposal's `Due: YYYY-MM-DD` line, read from the header only: a line of prose further down
  /// that starts with "Due:" is not a date, and an edit must never take it for one.
  late final int dueLine = _dueLine();

  int _dueLine() {
    var fence = false;
    for (var i = 0; i < headerEnd; i++) {
      final l = proposal!.lines[i];
      if (l.trimLeft().startsWith('```')) fence = !fence;
      if (!fence && l.startsWith('Due:')) return i;
    }
    return -1;
  }

  late final String dueRaw = dueLine < 0 ? '' : proposal!.lines[dueLine].substring('Due:'.length).trim();

  /// The day the proposal is due (its own, never the task's); null when none or not a date.
  late final DateTime? due = parseDay(dueRaw);

  static final _milestoneRe = RegExp(r'^Milestone:\s*(.*)$');
  static final _milestoneIdRe = RegExp(r'^Milestone-Id:\s*(.*)$');
  static final _statusRe = RegExp(r'^Status:\s*([^(]+?)\s*(\(|$)');
  static final _taskRe = RegExp(r'TASK-\d+', caseSensitive: false);

  /// Draft / Active / Completed, as OpenSpec's view groups changes.
  late final String stage = archived || status == 'Done'
      ? 'Completed'
      : allChecks.isEmpty || allChecks.every((c) => !c.done)
      ? 'Draft'
      : 'Active';

  late final List<Check> allChecks = List.unmodifiable(
    tasks == null ? <Check>[] : checksIn(tasks!.lines, Section(0, '', -1, tasks!.lines.length)),
  );

  /// Build and Verify checklists of tasks.md (`## 1. Build`, `## 2. Verify`); other `##`
  /// sections come as their own groups. A tasks.md whose checks sit outside any `##` section (one
  /// flat list) gets them as one group, so a check is never lost from the detail panel.
  late final List<(String, List<Check>)> checkGroups = List.unmodifiable(() {
    final groups = [
      for (final s in tasks?.sections.where((s) => s.level == 2) ?? const <Section>[])
        (s.title.replaceFirst(_numberPrefixRe, ''), checksIn(tasks!.lines, s)),
    ];
    if (allChecks.isEmpty || groups.any((g) => g.$2.isNotEmpty)) return groups;
    return <(String, List<Check>)>[('Checks', allChecks)];
  }());
  static final _numberPrefixRe = RegExp(r'^\d+\.\s*');
}

/// A Markdown file read into lines and sections.
class Doc {
  Doc(this.path, this.lines) : sections = parseSections(lines);
  final String path;
  final List<String> lines;
  final List<Section> sections;

  List<Block> body(Section s) => blocksIn(lines, s.start + 1, s.end);
}

/// A capability of the living spec, `openspec/specs/<capability>/spec.md`.
class Spec {
  Spec(this.capability, this.doc, this.purpose, this.requirements);
  final String capability;
  final Doc doc;
  final String purpose;
  final List<Requirement> requirements;
}

/// One top-level checklist bullet of the old notes in `legacy/`.
class LegacyItem {
  LegacyItem({
    required this.file,
    required this.section,
    required this.line,
    required this.done,
    required this.text,
    required this.notes,
  });

  final String file;
  final String section;
  final int line;
  final bool done;
  final String text;
  final List<String> notes;

  bool get untested => '$text ${notes.join(' ')}'.toLowerCase().contains('untested');

  /// Short commit hashes mentioned in the item, e.g. `(b829ae5)`.
  List<String> get commits =>
      RegExp(r'\b[0-9a-f]{7,10}\b').allMatches('$text ${notes.join(' ')}').map((m) => m.group(0)!).toSet().toList();

  /// Group key: the year in the file name (todo-2027.md), else the file name.
  String get group {
    final m = RegExp(r'(20\d\d)').firstMatch(file);
    return m?.group(1) ?? file.replaceAll('.md', '');
  }
}

/// A milestone: a name and the date it closes. Changes planned for it (their task's `milestone:`)
/// belong to it, and so do unplanned changes archived on or before it (and after the previous one).
///
/// The defined ones are Backlog.md milestone files (`backlog/milestones/m-<N> - <title>.md`, done
/// ones in `backlog/archive/milestones/`); without any, the archive months stand in.
class Milestone {
  Milestone(this.name, this.date, {this.planned = false, this.id = '', this.path = '', this.description = '', this.completed = false});
  final String name;
  final DateTime? date; // the file's due_date, or the date a name implies; null: none
  /// Only named by a task's `milestone:` or a proposal's `Milestone:`, no file and no archive month.
  final bool planned;

  /// Of a milestone file: its id (`m-0`), its path, its `## Description`; archived = completed.
  final String id;
  final String path;
  final String description;
  final bool completed;
}
