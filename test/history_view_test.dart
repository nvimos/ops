import 'dart:io';

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/state/history.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/diff_view.dart';
import 'package:nvimos_poc/ui/history/graph_list.dart';
import 'package:nvimos_poc/ui/history_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/semantics_focus.dart';
import 'support/temp_dirs.dart';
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

final _branches = [
  {'name': 'main', 'sha': 'm2', 'current': true},
  {'name': 'PR-a', 'sha': 'a1'},
  {'name': 'PR-b', 'sha': 'b2'},
];

/// Answers the History queries from [commits]: [bySince] says what a range has (missing: all of
/// them), [older] what `revs` (a branch's older commits) brings, [byPath] what a path filter finds.
class FakeHistoryBackend implements RepoBackend {
  FakeHistoryBackend({
    List<Map<String, Object?>>? commits,
    this.bySince = const {},
    this.older = const [],
    this.byPath = const {},
    List<Map<String, Object?>>? branches,
  }) : commits = commits ?? _commits,
       branchList = branches ?? _branches;

  final List<Map<String, Object?>> commits, branchList, older;
  final Map<String, List<Map<String, Object?>>> bySince;
  final Map<String, List<Map<String, Object?>>> byPath;
  final asked = <String>[];
  final graphCalls = <String>[];

  @override
  Future<Branches> branches() async => Branches({'current': 'main', 'branches': branchList});

  @override
  Future<List<GraphCommit>> graph({
    int limit = 500,
    int skip = 0,
    String since = '',
    String path = '',
    List<String> revs = const [],
  }) async {
    graphCalls.add('since=$since skip=$skip path=$path revs=${revs.join(',')}');
    final List<Map<String, Object?>> src = revs.isNotEmpty
        ? older
        : path.isNotEmpty
        ? (byPath[path] ?? const [])
        : (bySince[since] ?? commits);
    return [for (final m in src.skip(skip).take(limit)) GraphCommit(m)];
  }

  @override
  Future<CommitInfo> commitInfo(String sha, {bool combined = false}) async {
    asked.add(combined ? '$sha:cc' : sha);
    final m = [...commits, ...older].firstWhere((x) => x['sha'] == sha);
    return CommitInfo({
      ...m,
      'email': 'mira@example.com',
      'committer': 'Mira',
      'committer_date': m['date'],
      'message': '${m['subject']}\n\nThe body of $sha.',
      'combined': combined,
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
                {'kind': 'add', 'text': 'new $sha${combined ? ' (merge)' : ''}', 'new': 1},
              ],
            },
          ],
        },
        if (!combined) {'path': 'README.md', 'status': 'added', 'additions': 2, 'deletions': 0, 'hunks': []},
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
  // The range is kept in Prefs: a temp state file, never the user's.
  setUpAll(() => Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_history_')).path);
  tearDownAll(() => Prefs.baseOverride = null);

  late Session session;
  late HistoryState state;
  late FakeHistoryBackend backend;
  var repoN = 0;

  Future<HistoryViewState> mount(WidgetTester t, {FakeHistoryBackend? with_, String? root}) async {
    backend = with_ ?? FakeHistoryBackend();
    session = Session(prefs: Prefs.load())..backend = backend;
    final r = root ?? '/repo${repoN++}';
    session.repo = RepoInfo({'cwd': r, 'root': r});
    state = HistoryState(session);
    addTearDown(() {
      state.dispose();
      session.dispose();
    });
    await t.binding.setSurfaceSize(const Size(1400, 800));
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
    await t.pump();
    return view;
  }

  Future<void> key(WidgetTester t, LogicalKeyboardKey k) async {
    await t.sendKeyEvent(k);
    await t.pump();
    await t.pump();
  }

  testWidgets('the graph lists every commit with its labels; the first is selected with its detail', (t) async {
    await mount(t);
    expect(find.text('History · 7 commits'), findsOneWidget);
    for (final s in ['b two', 'a one', 'main two', 'x one', 'root']) {
      expect(find.text(s), findsWidgets);
    }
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
    expect(find.textContaining('merged into main by mm'), findsOneWidget);
  });

  testWidgets('Right goes into the files, Down picks the next file, Right into the diff, Left back', (t) async {
    await mount(t);
    await key(t, LogicalKeyboardKey.arrowRight);
    expect(state.pane.value, HistoryPane.files);
    await key(t, LogicalKeyboardKey.arrowDown);
    expect(state.file.value, 1);
    await key(t, LogicalKeyboardKey.arrowRight);
    expect(state.pane.value, HistoryPane.diff);
    await key(t, LogicalKeyboardKey.arrowLeft);
    await key(t, LogicalKeyboardKey.arrowLeft);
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
  });

  testWidgets('a move to a commit seen before does not ask the backend again, and keeps the graph', (t) async {
    await mount(t);
    final before = state.graph;
    await key(t, LogicalKeyboardKey.keyJ);
    await key(t, LogicalKeyboardKey.keyK);
    expect(backend.asked, ['b2', 'b1']);
    expect(identical(state.graph, before), isTrue);
  });

  group('range', () {
    testWidgets('the label steps to the next range, the menu picks any; kept per repo', (t) async {
      await mount(t, root: '/kept');
      expect(find.text('30 days'), findsOneWidget);
      await t.tap(find.text('30 days'));
      await t.pump();
      await t.pump();
      expect(state.range, HistoryRange.months6);
      expect(backend.graphCalls, contains(startsWith('since=6.months.ago')));
      await t.tap(find.byIcon(Icons.arrow_drop_down));
      await t.pumpAndSettle();
      await t.tap(find.text('full history').last);
      await t.pumpAndSettle();
      expect(state.range, HistoryRange.all);
      expect(Prefs.load().text('historyRange:/kept'), 'all');
      await key(t, LogicalKeyboardKey.keyT); // the key does what the label does: wraps round
      expect(state.range, HistoryRange.days30);
    });

    testWidgets('a first visit widens on its own until the range has a commit', (t) async {
      final b = FakeHistoryBackend(bySince: {'30.days.ago': const [], '6.months.ago': const []});
      await mount(t, with_: b, root: '/fresh');
      expect(state.range, HistoryRange.year1);
      expect(find.text('1 year'), findsOneWidget);
      expect(find.text('History · 7 commits'), findsOneWidget);
      expect(Prefs.load().text('historyRange:/fresh'), 'year1');
    });

    testWidgets('only a repo without any commit says so', (t) async {
      await mount(t, with_: FakeHistoryBackend(commits: const [], branches: const []));
      expect(state.range, HistoryRange.all);
      expect(find.text('No commits yet'), findsOneWidget);
    });

    testWidgets('a range loads in pages of 500; the next page when the list reaches its end', (t) async {
      final many = [for (var i = 0; i < 620; i++) c('s$i', i == 619 ? [] : ['s${i + 1}'], 'commit $i', i == 0 ? ['main'] : [])];
      await mount(t, with_: FakeHistoryBackend(commits: many, branches: const [{'name': 'main', 'sha': 's0'}]));
      expect(state.shown!.rows, hasLength(500));
      expect(find.text('History · 500+ commits'), findsOneWidget);
      await t.drag(find.byType(ListView).first, const Offset(0, -20000));
      await t.pump();
      await t.pump();
      await t.pump();
      expect(state.shown!.rows, hasLength(620));
      expect(backend.graphCalls.where((c) => c.contains('skip=500')), hasLength(1));
    });

    testWidgets('a branch with commits in the range pulls in its older ones, back to where it leaves main', (t) async {
      // the 30 days have only PR-b's tip; its older commits come with revs ^main PR-b
      final b = FakeHistoryBackend(
        bySince: {'30.days.ago': [c('b2', ['b1'], 'b two', ['PR-b'])]},
        older: [c('b2', ['b1'], 'b two', ['PR-b']), c('b1', ['a1'], 'b one'), c('a1', ['m2'], 'a one', ['PR-a'])],
      );
      await mount(t, with_: b);
      expect(b.graphCalls, contains('since= skip=0 path= revs=^main,PR-b'));
      expect(state.shown!.rows.map((r) => r.commit.sha), ['b2', 'b1', 'a1']);
    });
  });

  testWidgets('grouped view: a heading per stack, its commits by branch; a click folds it', (t) async {
    await mount(t);
    await key(t, LogicalKeyboardKey.keyC);
    expect(state.grouped, isTrue);
    expect(find.text('stack: PR-a → PR-b, 3 commits'), findsOneWidget);
    expect(find.text('main and merged work, 4 commits'), findsOneWidget);
    expect(find.text('on PR-a · 2 commits'), findsOneWidget); // PR-b's heading
    Finder inList(String s) => find.descendant(of: find.byType(GroupedList), matching: find.text(s));
    expect(inList('b two'), findsOneWidget);
    // the grouped order: PR-a's commit, then PR-b's two
    await key(t, LogicalKeyboardKey.keyJ);
    expect(state.selectedRow?.commit.sha, 'b1');
    await key(t, LogicalKeyboardKey.keyK);
    await key(t, LogicalKeyboardKey.keyK);
    expect(state.selectedRow?.commit.sha, 'a1');
    await t.tap(find.text('stack: PR-a → PR-b, 3 commits'));
    await t.pump();
    expect(inList('b two'), findsNothing);
    await key(t, LogicalKeyboardKey.keyC);
    expect(find.byType(GroupedList), findsNothing); // the timeline again
    expect(find.text('b two'), findsWidgets);
  });

  testWidgets('a merge shows a switch to what the merge itself did, and back', (t) async {
    await mount(t);
    expect(find.text('What the merge did'), findsNothing); // b2 is no merge
    state.selectSha('mm');
    await t.pump();
    await t.pump();
    expect(find.text('FILES BROUGHT IN · 2'), findsOneWidget);
    await t.tap(find.text('What the merge did'));
    await t.pump();
    await t.pump();
    expect(backend.asked, contains('mm:cc'));
    expect(find.text('WHAT THE MERGE DID · 1'), findsOneWidget);
    expect(find.text('new mm (merge)'), findsOneWidget);
    await key(t, LogicalKeyboardKey.keyM);
    expect(find.text('FILES BROUGHT IN · 2'), findsOneWidget);
  });

  group('filters', () {
    testWidgets('f shows only the stack of the commit and where it starts; again: everything', (t) async {
      await mount(t);
      await key(t, LogicalKeyboardKey.keyF);
      expect(state.shown!.rows.map((r) => r.commit.sha), ['b2', 'b1', 'a1', 'm2']);
      expect(find.text('only stack PR-a'), findsOneWidget);
      await key(t, LogicalKeyboardKey.keyF);
      expect(state.shown!.rows, hasLength(7));
    });

    testWidgets('the search filters on message, author and hash; Esc clears', (t) async {
      final view = await mount(t);
      await key(t, LogicalKeyboardKey.slash);
      expect(view.queryFocus.hasFocus, isTrue);
      await t.enterText(find.byType(TextField).first, 'x one');
      await t.pump();
      expect(state.shown!.rows.map((r) => r.commit.sha), ['x1']);
      expect(state.selectedRow?.commit.sha, 'x1');
      state.setQuery('m2');
      await t.pump();
      expect(state.shown!.rows.map((r) => r.commit.sha), ['m2']);
      view.focus.requestFocus();
      await t.pump();
      await key(t, LogicalKeyboardKey.escape);
      expect(state.shown!.rows, hasLength(7));
    });

    testWidgets('a path from a file row\'s right-click menu shows only the commits that touched it', (t) async {
      final b = FakeHistoryBackend(byPath: {'lib/b2.dart': [c('b2', ['m2'], 'b two', ['PR-b']), c('m2', [], 'main two', ['main'])]});
      await mount(t, with_: b);
      await t.tap(find.text('lib/b2.dart').first, buttons: kSecondaryButton);
      await t.pumpAndSettle();
      await t.tap(find.text('Only commits that touched this file'));
      await t.pumpAndSettle();
      expect(b.graphCalls.last, contains('path=lib/b2.dart'));
      expect(state.shown!.rows.map((r) => r.commit.sha), ['b2', 'm2']);
      expect(find.text('History · 2 commits'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'lib/b2.dart'), findsOneWidget);
    });
  });

  group('a crowded row fits its pane:', () {
    // a stack of two long names, a commit with several labels, and a lane per open branch
    const long = 'PR-a-branch-with-a-name-that-is-much-longer-than-the-pane-has-room-for';
    final crowded = [
      c('t2', ['t1'], 'top two', ['$long-top', 'origin/$long-top', 'tag: v2026-11-28-0414']),
      c('t1', ['l1'], 'top one'),
      c('l1', ['m1'], 'low one', [long]),
      for (var i = 0; i < 24; i++) c('w$i', ['m1'], 'wide $i', ['PR-wide-$i']),
      c('m1', [], 'root', ['main']),
    ];
    final branches = [
      {'name': 'main', 'sha': 'm1', 'current': true},
      {'name': long, 'sha': 'l1'},
      {'name': '$long-top', 'sha': 't2'},
      for (var i = 0; i < 24; i++) {'name': 'PR-wide-$i', 'sha': 'w$i'},
    ];

    for (final width in [1200.0, 700.0]) {
      testWidgets('a $width px wide view, timeline, grouped and one stack', (t) async {
        await mount(t, with_: FakeHistoryBackend(commits: crowded, branches: branches));
        await t.binding.setSurfaceSize(Size(width, 800));
        await t.pump();
        expect(t.takeException(), isNull);
        final subject = find.descendant(of: find.byType(GraphList), matching: find.text('top two'));
        expect(t.getSize(subject).width, greaterThan(40)); // the labels leave room for the subject
        await key(t, LogicalKeyboardKey.keyC);
        expect(find.byType(GroupedList), findsOneWidget);
        expect(t.takeException(), isNull);
        await key(t, LogicalKeyboardKey.keyC);
        await key(t, LogicalKeyboardKey.keyF);
        expect(find.textContaining('only stack'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }
  });

  testWidgets('every tooltip has its own semantics node', (t) async {
    await mount(t);
    await expectTooltipsInSemantics(t);
  });

  testWidgets('every tooltip of a merge, the grouped view and one stack has its own semantics node', (t) async {
    await mount(t);
    state.selectSha('mm');
    await t.pump();
    await t.pump();
    await expectTooltipsInSemantics(t);
    await key(t, LogicalKeyboardKey.keyC);
    await expectTooltipsInSemantics(t);
    await key(t, LogicalKeyboardKey.keyC);
    state.selectSha('b2');
    await key(t, LogicalKeyboardKey.keyF);
    await expectTooltipsInSemantics(t);
  });

  testWidgets(
    'the search field keeps the keyboard while the clear button comes',
    (t) async {
      final view = await mount(t);
      view.queryFocus.requestFocus();
      await t.pump();
      await expectStableFocusWhileTyping(t, view.queryFocus);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
