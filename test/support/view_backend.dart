import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';

/// A made-up `webshop` for view tests: branches, two commits, a range diff, a working tree with
/// staged, unstaged, untracked and unmerged files, and a merge that stops on a conflict.
/// No I/O, so a widget test can pump it on the fake clock.
class ViewBackend implements RepoBackend {
  ViewBackend({this.conflicting = const [], this.preflightError});

  /// What a merge of head into base conflicts on.
  final List<String> conflicting;

  /// Set: the conflict check fails with it.
  final String? preflightError;

  @override
  Future<Branches> branches() async => Branches({
    'current': 'main',
    'branches': [
      {'name': 'main', 'sha': 'm0'},
      {'name': 'invoices', 'sha': 'i0'},
      {'name': 'totals', 'sha': 't0'},
    ],
  });

  @override
  Future<List<Commit>> log(String base, String head) async => [
    for (final (i, subject) in ['print totals', 'add invoices'].indexed)
      Commit({'sha': 'c$i', 'short': 'c0ffee$i', 'author': 'Mira', 'subject': subject, 'message': '$subject\n\nTask: TASK-${17 + i}'}),
  ];

  @override
  Future<PrDiff> diff(String base, String head) async => PrDiff({
    'base': base,
    'head': head,
    'merge_base': 'b45e1',
    'files': [_file('lib/cart.dart'), _file('lib/tax.dart'), _file('README.md')],
  });

  @override
  Future<Status> status() async => Status({
    'branch': 'main',
    'files': [
      {'path': 'lib/cart.dart', 'index': 'M', 'worktree': 'M', 'staged': true, 'unstaged': true},
      {'path': 'lib/new.dart', 'index': '?', 'worktree': '?', 'unstaged': true, 'untracked': true},
      {'path': 'lib/tax.dart', 'index': 'U', 'worktree': 'U', 'conflicted': true},
    ],
  });

  @override
  Future<DiffFile?> diffFile(String path, {required bool staged, bool? untracked}) async => DiffFile(_file(path));

  @override
  Future<Set<String>> merged(String base) async => {'totals'};

  @override
  Future<List<String>> mergePreflight(String base, String head) async {
    if (preflightError case final e?) throw StateError(e);
    return conflicting;
  }

  @override
  Future<MergeWaiting?> mergeWaiting(String base, String head) async => null;

  @override
  Future<List<String>?> checkoutOverwrites(String ref) async => const [];

  @override
  Future<List<String>?> rebaseOverwrites(String base, String head) async => const [];

  @override
  Future<MergeStart> mergeStart(String base, String head) async =>
      MergeStart({'path': '/webshop-merge', 'files': conflicting});

  @override
  Future<List<ConflictHunk>> mergeHunks(String path, String file) async => [
    ConflictHunk({
      'ours': ['total = net'],
      'theirs': ['total = gross'],
    }),
  ];

  @override
  Stream<NvimEvent> get events => const Stream.empty();
  @override
  Stream<PlanningChange> get planningChanges => const Stream.empty();
  @override
  Future<void> get done async {}
  @override
  Future<void> close() async {}
  @override
  dynamic noSuchMethod(Invocation i) => Future<Never>.error(UnimplementedError('${i.memberName}'));

  static Map<String, Object?> _file(String path) => {
    'path': path,
    'old_path': path,
    'status': 'modified',
    'additions': 1,
    'deletions': 1,
    'hunks': [
      {
        'header': '@@ -1,2 +1,2 @@',
        'old_start': 1,
        'old_count': 2,
        'new_start': 1,
        'new_count': 2,
        'section': '',
        'lines': [
          {'kind': 'context', 'text': 'void main() {', 'old': 1, 'new': 1},
          {'kind': 'del', 'text': '  old();', 'old': 2},
          {'kind': 'add', 'text': '  fresh();', 'new': 2},
        ],
      },
    ],
  };
}
