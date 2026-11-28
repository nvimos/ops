import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/state/history.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/diff_view.dart';
import 'package:nvimos_poc/ui/history_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/tooltip_semantics.dart';

Map<String, Object?> c(String sha, List<String> parents, String subject, [List<String> refs = const []]) =>
    {'sha': sha, 'parents': parents, 'author': 'Mira', 'date': 1764300000, 'subject': subject, 'refs': refs};

/// The repo: main with a merged and deleted PR-x, and a stack PR-a <- PR-b on it.
final _commits = [
  c('b2', ['b1'], 'b two', ['PR-b']),
  c('b1', ['a1'], 'b one'),
  c('a1', ['m2'], 'a one', ['PR-a']),
  c('m2', ['mm'], 'main two', ['main']),
  c('mm', ['m1', 'x1'], "Merge branch 'PR-x'"),
  c('x1', ['m1'], 'x one'),
  c('m1', [], 'root'),
];

/// Answers the History queries from [_commits]; everything else is not in this test.
class FakeHistoryBackend implements RepoBackend {
  final asked = <String>[];

  @override
  Future<Branches> branches() async => Branches({
    'current': 'main',
    'branches': [
      {'name': 'main', 'sha': 'm2', 'current': true},
      {'name': 'PR-a', 'sha': 'a1'},
      {'name': 'PR-b', 'sha': 'b2'},
    ],
  });

  @override
  Future<List<GraphCommit>> graph({int limit = 500}) async => [for (final m in _commits) GraphCommit(m)];

  @override
  Future<CommitInfo> commitInfo(String sha) async {
    asked.add(sha);
    final m = _commits.firstWhere((x) => x['sha'] == sha);
    return CommitInfo({
      ...m,
      'email': 'mira@example.com',
      'committer': 'Mira',
      'committer_date': m['date'],
      'message': '${m['subject']}\n\nThe body of $sha.',
      'files': [
        {
          'path': 'lib/$sha.dart',
          'status': 'modified',
          'additions': 1,
          'deletions': 1,
          'hunks': [
            {
              'header': '@@ -1 +1 @@',
              'old_start': 1,
              'old_count': 1,
              'new_start': 1,
              'new_count': 1,
              'lines': [
                {'kind': 'del', 'text': 'old $sha', 'old': 1},
                {'kind': 'add', 'text': 'new $sha', 'new': 1},
              ],
            },
          ],
        },
        {'path': 'README.md', 'status': 'added', 'additions': 2, 'deletions': 0, 'hunks': []},
      ],
    });
  }

  @override
  Stream<NvimEvent> get events => const Stream.empty();

  @override
  Future<void> close() async {}

  @override
  Future<void> get done => Future.value();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

void main() {
  // Session() keeps its prefs in memory (Prefs.memory): the user's state file is never touched.
  late Session session;
  late HistoryState state;
  late FakeHistoryBackend backend;

  setUp(() {
    backend = FakeHistoryBackend();
    session = Session()..backend = backend;
    state = HistoryState(session);
  });

  tearDown(() {
    state.dispose();
    session.dispose();
  });

  Future<HistoryViewState> mount(WidgetTester t) async {
    await t.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: HistoryView(state: state)),
      ),
    );
    final view = t.state<HistoryViewState>(find.byType(HistoryView));
    view.focus.requestFocus();
    await t.pump();
    await t.pump();
    return view;
  }

  testWidgets('the graph lists every commit with its labels; the first is selected with its detail', (t) async {
    await mount(t);
    expect(find.text('History · 7 commits'), findsOneWidget);
    for (final s in ['b two', 'a one', 'main two', 'x one', 'root']) {
      expect(find.text(s), findsWidgets);
    }
    expect(find.text('PR-b'), findsWidgets);
    expect(find.text('on PR-a · 2 commits'), findsOneWidget); // the stack's header
    expect(state.selection.value, 0);
    expect(find.textContaining('The body of b2.'), findsOneWidget);
    expect(find.text('lib/b2.dart'), findsWidgets); // the file row and the diff's header
    expect(find.byType(DiffView), findsOneWidget);
    expect(find.text('new b2'), findsOneWidget);
  });

  testWidgets('j moves the selection and the detail follows; a deleted branch is named from its merge', (t) async {
    await mount(t);
    for (var i = 0; i < 5; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
    }
    await t.pump();
    expect(state.selectedRow?.commit.sha, 'x1');
    expect(find.textContaining('The body of x1.'), findsOneWidget);
    expect(find.text('PR-x'), findsWidgets);
    expect(find.textContaining('merged into main by mm'), findsOneWidget);
  });

  testWidgets('Right goes into the files, Down picks the next file, Right into the diff, Left back', (t) async {
    await mount(t);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    expect(state.pane.value, HistoryPane.files);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(state.file.value, 1);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(state.pane.value, HistoryPane.diff);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(state.pane.value, HistoryPane.list);
  });

  testWidgets('a click on a row selects it; a parent link jumps to the parent', (t) async {
    await mount(t);
    await t.tap(find.text('main two'));
    await t.pump();
    await t.pump();
    expect(state.selectedRow?.commit.sha, 'm2');
    await t.tap(find.text('mm').last);
    await t.pump();
    await t.pump();
    expect(state.selectedRow?.commit.sha, 'mm');
    expect(find.textContaining('Parents'), findsOneWidget);
  });

  testWidgets('a move to a commit seen before does not ask the backend again', (t) async {
    await mount(t);
    await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await t.pump();
    expect(backend.asked, ['b2', 'b1']);
  });

  testWidgets('a move keeps the graph and its rows', (t) async {
    await mount(t);
    final before = state.graph;
    await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await t.pump();
    expect(identical(state.graph, before), isTrue);
  });

  testWidgets('every tooltip has its own semantics node', (t) async {
    await mount(t);
    await expectTooltipsInSemantics(t);
  });
}
