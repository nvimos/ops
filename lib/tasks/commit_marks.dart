import '../backend/models.dart';
import 'model.dart';

/// What a commit message says it belongs to (OpenSpec change ops-commit-task-marks): the `Task:`
/// and `Proposal:` trailers, and the `#id` tokens of the text. Only what is written; which of it
/// is a task or a proposal here is [MarkTargets]' to say, so a message is parsed once.
class CommitMarks {
  const CommitMarks({this.tasks = const [], this.proposals = const [], this.tokens = const []});

  factory CommitMarks.parse(String message) {
    final lines = message.replaceAll('\r\n', '\n').trimRight().split('\n');
    final tasks = <String>{}, proposals = <String>{};
    final start = _trailerStart(lines);
    for (final line in lines.skip(start)) {
      final m = _trailer.firstMatch(line);
      final value = m?.group(2)?.trim() ?? '';
      if (value.isEmpty) continue;
      switch (m!.group(1)!.toLowerCase()) {
        case 'task':
          tasks.add(value);
        case 'proposal':
          proposals.add(value);
      }
    }
    final tokens = <String>{
      for (final line in lines.take(start))
        for (final m in _token.allMatches(line)) m.group(1)!,
    };
    if (tasks.isEmpty && proposals.isEmpty && tokens.isEmpty) return none;
    return CommitMarks(tasks: [...tasks], proposals: [...proposals], tokens: [...tokens]);
  }

  static const none = CommitMarks();

  /// The trailers' values, as written.
  final List<String> tasks, proposals;

  /// The `#id` tokens without their `#`: anything may be in here, an issue number too.
  final List<String> tokens;

  bool get isEmpty => tasks.isEmpty && proposals.isEmpty && tokens.isEmpty;

  /// What may name a task (a proposal): the trailer is trusted when there is one, else the tokens.
  List<String> get taskIds => tasks.isEmpty ? tokens : tasks;
  List<String> get proposalIds => proposals.isEmpty ? tokens : proposals;

  static final _trailer = RegExp(r'^([A-Za-z0-9-]+)[ \t]*:[ \t]*(.*)$');

  /// Not inside a word, a path or a URL (`a#b`, `page/#x`); it ends on a letter or a digit, so the
  /// full stop after it is not part of it.
  static final _token = RegExp(r'(?<![\w/&#])#([A-Za-z0-9](?:[\w.-]*[A-Za-z0-9])?)(?![\w/])');

  /// The first line of the trailer block: the last paragraph, when every line in it is
  /// `Key: value`, the continuation of one, or git's cherry-pick note. The subject is never one.
  /// The end of [lines] when there is no block.
  static int _trailerStart(List<String> lines) {
    final blank = lines.lastIndexWhere((l) => l.trim().isEmpty);
    if (blank < 0 || blank + 1 >= lines.length || !_trailer.hasMatch(lines[blank + 1])) return lines.length;
    bool fits(String l) =>
        _trailer.hasMatch(l) || l.startsWith(' ') || l.startsWith('\t') || l.startsWith('(cherry picked from ');
    return lines.skip(blank + 1).every(fits) ? blank + 1 : lines.length;
  }
}

enum MarkKind { task, proposal }

/// One id a commit carries. [target] is what it opens here: a task's id or a proposal's folder;
/// null when this repository has no such task or proposal. A record: equal by its values.
typedef MarkRef = ({MarkKind kind, String id, String? target});

/// The tasks and proposals loaded for this repository, by id without case.
class MarkTargets {
  MarkTargets(Iterable<Task> tasks, Iterable<Change> changes)
    : _tasks = {for (final t in tasks) t.id.toLowerCase(): t.id},
      _changes = {
        // an active proposal wins over an archived one with the same id: it goes in last
        for (final archived in [true, false])
          for (final c in changes)
            if (c.archived == archived) c.id.toLowerCase(): (id: c.id, dir: c.dir),
      };

  final Map<String, String> _tasks;
  final Map<String, ({String id, String dir})> _changes;

  /// The ids [m] carries, tasks first. A trailer's unknown id stays, without a target; a token
  /// that is no id here is just text (`#17`, `#todo`).
  List<MarkRef> resolve(CommitMarks m) {
    if (m.isEmpty) return const [];
    return [
      for (final id in m.taskIds)
        if (_tasks[id.toLowerCase()] case final known?)
          (kind: MarkKind.task, id: known, target: known)
        else if (m.tasks.isNotEmpty)
          (kind: MarkKind.task, id: id, target: null),
      for (final id in m.proposalIds)
        if (_changes[id.toLowerCase()] case final known?)
          (kind: MarkKind.proposal, id: known.id, target: known.dir)
        else if (m.proposals.isNotEmpty)
          (kind: MarkKind.proposal, id: id, target: null),
    ];
  }
}

/// Which local branches have commits (that the default branch has not) naming an id. Built once
/// from one listing of those commits; it knows no tasks, so a planning change leaves it as it is.
class BranchMarks {
  BranchMarks._(this._tasks, this._proposals, this._parsed);

  static final empty = BranchMarks._(const {}, const {}, const {});

  /// [previous]'s parsed messages are used again: a commit never changes.
  factory BranchMarks.of(List<BranchCommit> commits, {BranchMarks? previous}) {
    final parsed = {
      for (final c in commits) c.sha: previous?._parsed[c.sha] ?? CommitMarks.parse(c.message),
    };
    final bySha = {for (final c in commits) c.sha: c};
    final tasks = <String, Set<String>>{}, proposals = <String, Set<String>>{};
    for (final tip in commits) {
      for (final branch in tip.branches) {
        for (final sha in _reachable(tip.sha, bySha)) {
          final m = parsed[sha]!;
          for (final id in m.taskIds) {
            tasks.putIfAbsent(id.toLowerCase(), () => {}).add(branch);
          }
          for (final id in m.proposalIds) {
            proposals.putIfAbsent(id.toLowerCase(), () => {}).add(branch);
          }
        }
      }
    }
    return BranchMarks._(tasks, proposals, parsed);
  }

  final Map<String, Set<String>> _tasks, _proposals;
  final Map<String, CommitMarks> _parsed;

  bool get isEmpty => _tasks.isEmpty && _proposals.isEmpty;

  /// The branches whose commits name the task (the proposal), the newest tip first.
  Iterable<String> task(String id) => _tasks[id.toLowerCase()] ?? const [];
  Iterable<String> proposal(String id) => _proposals[id.toLowerCase()] ?? const [];

  static Set<String> _reachable(String tip, Map<String, BranchCommit> bySha) {
    final seen = {tip}, todo = [tip];
    while (todo.isNotEmpty) {
      for (final p in bySha[todo.removeLast()]!.parents) {
        if (bySha.containsKey(p) && seen.add(p)) todo.add(p);
      }
    }
    return seen;
  }
}
