import 'package:flutter/foundation.dart';

import '../tasks/commit_marks.dart';
import '../tasks/workspace.dart';
import '../timing/ui_timing.dart';
import 'pr.dart';

/// The tasks and proposals the commits of a review name (OpenSpec change ops-pr-task-jump).
/// Computed when the commits or the loaded tasks and proposals are other instances, not on every
/// notice of the two; it notifies only when an id came, went or got another target.
class ReviewMarks extends ChangeNotifier {
  ReviewMarks(this.pr, this.workspace) {
    pr.addListener(_update);
    workspace?.addListener(_update);
    _update();
  }

  final PrState pr;

  /// Null: nothing to open, the trailers' ids are text.
  final Workspace? workspace;

  static final _nothing = MarkTargets(const [], const []);

  /// Every id of the commits once, the newest commit's first.
  List<MarkRef> all = const [];

  Map<String, List<MarkRef>> _bySha = const {};

  /// The ids one commit carries.
  List<MarkRef> of(String sha) => _bySha[sha] ?? const [];

  Object? _commits;
  MarkTargets? _targets;
  Map<String, CommitMarks> _parsed = const {};

  void _update() {
    final ws = workspace;
    // Until the planning is read every id would show as unknown for a moment.
    if (ws != null && !ws.loaded && ws.error == null) return;
    final targets = ws?.markTargets ?? _nothing;
    if (identical(pr.commits, _commits) && identical(targets, _targets)) return;
    UiTiming.instance.sync('pr.marks', () => _resolve(targets));
  }

  void _resolve(MarkTargets targets) {
    if (!identical(pr.commits, _commits)) {
      _parsed = {for (final c in pr.commits) c.sha: _parsed[c.sha] ?? CommitMarks.parse(c.message)};
    }
    _commits = pr.commits;
    _targets = targets;
    final next = <String, List<MarkRef>>{};
    for (final MapEntry(key: sha, value: marks) in _parsed.entries) {
      final refs = targets.resolve(marks);
      if (refs.isNotEmpty) next[sha] = refs;
    }
    if (next.length == _bySha.length && next.entries.every((e) => listEquals(e.value, _bySha[e.key]))) return;
    _bySha = next;
    all = {for (final refs in next.values) ...refs}.toList();
    notifyListeners();
  }

  @override
  void dispose() {
    pr.removeListener(_update);
    workspace?.removeListener(_update);
    super.dispose();
  }
}
