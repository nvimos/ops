import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/state/history.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/timing/ui_timing.dart';
import 'package:nvimos_poc/ui/dates.dart';
import 'package:nvimos_poc/ui/diff_view.dart';
import 'package:nvimos_poc/ui/history/commit_detail.dart';
import 'package:nvimos_poc/ui/history/graph_headings.dart';
import 'package:nvimos_poc/ui/history/graph_list.dart';
import 'package:nvimos_poc/ui/history/history_header.dart';
import 'package:nvimos_poc/ui/history/history_split.dart';
import 'package:nvimos_poc/ui/history/lanes_view.dart';
import 'package:nvimos_poc/ui/view_bar.dart';
import 'package:nvimos_poc/ui/history/unmerged_map.dart';
import 'package:nvimos_poc/ui/history/worktrees_view.dart';
import 'package:nvimos_poc/ui/history_view.dart';
import 'package:nvimos_poc/ui/side_pane.dart';
import 'package:nvimos_poc/ui/theme.dart';
import 'package:nvimos_poc/ui/widgets.dart' show HoverRow;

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

  /// The main checkout, a linked worktree on a branch, and a detached one.
  @override
  Future<List<Worktree>> worktrees() async => const [
    Worktree(path: 'C:/repo', branch: 'main', head: 'abc1234', isMain: true),
    Worktree(path: 'C:/wt/pr-a', branch: 'PR-a', head: 'def5678'),
    Worktree(path: 'C:/wt/old', head: '0123456'),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

void main() {
  // The range and the layout are kept in Prefs: a temp state file per test, never the user's.
  setUp(() => Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_history_')).path);
  tearDown(() => Prefs.baseOverride = null);

  late Session session;
  late HistoryState state;
  late FakeHistoryBackend backend;
  var repoN = 0;

  Future<HistoryViewState> mount(
    WidgetTester t, {
    FakeHistoryBackend? with_,
    String? root,
    double width = 1400,
    double height = 800,
    ValueChanged<String>? onPutInBase,
    ValueChanged<String>? onPutInHead,
  }) async {
    backend = with_ ?? FakeHistoryBackend();
    session = Session(prefs: Prefs.load())..backend = backend;
    final r = root ?? '/repo${repoN++}';
    session.repo = RepoInfo({'cwd': r, 'root': r});
    state = HistoryState(session);
    final (s, ses) = (state, session); // a second mount in one test sets new ones
    addTearDown(() {
      s.dispose();
      ses.dispose();
    });
    await t.binding.setSurfaceSize(Size(width, height));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        key: UniqueKey(), // a second mount in one test starts over, as a restart does
        theme: buildTheme(),
        home: Scaffold(body: HistoryView(state: state, onPutInBase: onPutInBase, onPutInHead: onPutInHead)),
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

  /// A capital letter: the key with the character it types (what the commands read).
  Future<void> capital(WidgetTester t, LogicalKeyboardKey k, String char) async {
    await t.sendKeyEvent(k, character: char);
    await t.pump();
    await t.pump();
  }

  testWidgets('the graph lists every commit with its labels; the first is selected with its detail', (t) async {
    await mount(t);
    expect(find.text('History · 7 commits'), findsOneWidget);
    for (final s in ['b two', 'a one', 'main two', 'x one', 'root']) {
      expect(find.text(s), findsWidgets);
    }
    // what a stacked branch sits on is only in its pill's tooltip
    expect(find.textContaining('· 2 commits'), findsNothing);
    expect(find.byTooltip('PR-b\non PR-a · 2 commits'), findsOneWidget);
    expect(find.byTooltip('main'), findsOneWidget);
    expect(state.selection.value, 0);
    expect(find.textContaining('The body of b2.'), findsOneWidget);
    expect(find.text('lib/b2.dart'), findsWidgets); // the file row and the diff's header
    expect(find.byType(DiffView), findsOneWidget);
    expect(find.text('new b2'), findsOneWidget);
  });

  testWidgets('hovering a stacked branch\'s pill says what it sits on; another pill of the commit does not', (t) async {
    final commits = [
      c('b2', ['a1'], 'b two', ['PR-b', 'origin/PR-b', 'tag: v1']),
      c('a1', ['m1'], 'a one', ['PR-a']),
      c('m1', [], 'root', ['main']),
    ];
    const branches = [
      {'name': 'main', 'sha': 'm1'},
      {'name': 'PR-a', 'sha': 'a1'},
      {'name': 'PR-b', 'sha': 'b2'},
    ];
    await mount(t, with_: FakeHistoryBackend(commits: commits, branches: branches));
    expect(find.byTooltip('origin/PR-b'), findsOneWidget);
    expect(find.byTooltip('◆ v1'), findsOneWidget);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(t.getCenter(find.byTooltip('PR-b\non PR-a · 1 commit')));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('PR-b\non PR-a · 1 commit'), findsOneWidget); // the bubble
    await mouse.moveTo(Offset.zero);
    await t.pumpAndSettle();
    expect(find.text('PR-b\non PR-a · 1 commit'), findsNothing);
    await expectTooltipsInSemantics(t);
  });

  testWidgets('b and the header button open the ref filter; a tick draws those refs, the chip clears them', (t) async {
    await mount(t);
    expect(find.text('Branches to draw'), findsNothing);
    await key(t, LogicalKeyboardKey.keyB);
    await t.pump();
    expect(find.text('Branches to draw'), findsOneWidget);
    await t.tap(find.widgetWithText(HoverRow, 'PR-a').last);
    await t.pump();
    expect(state.ticks, ['PR-a']);
    expect(backend.graphCalls.last, contains('revs=refs/heads/PR-a'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await t.tapAt(const Offset(5, 5)); // the barrier
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Branches to draw'), findsNothing);
    expect(find.text('1 ref'), findsOneWidget);
    await expectTooltipsInSemantics(t);

    await t.tap(find.byTooltip('Choose the branches to draw (b)'));
    await t.pump();
    expect(find.text('Branches to draw'), findsOneWidget);
    await t.tapAt(const Offset(5, 5));
    await t.pump(const Duration(milliseconds: 400));

    await t.tap(find.text('1 ref'));
    await t.pump();
    expect(state.ticks, isEmpty);
    expect(find.text('1 ref'), findsNothing);
  });

  testWidgets('Escape alone gets out of the ref filter: the list, the field, then the dialog', (t) async {
    await mount(t);
    await key(t, LogicalKeyboardKey.keyB);
    await t.pump();
    expect(find.text('Branches to draw'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await key(t, LogicalKeyboardKey.escape);
    }
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Branches to draw'), findsNothing);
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

  testWidgets('Alt and Meta letters are not commands; AltGr and the plain letter run them', (t) async {
    await mount(t);
    Future<void> mod(List<LogicalKeyboardKey> mods, LogicalKeyboardKey k, String ch) async {
      for (final m in mods) {
        await t.sendKeyDownEvent(m);
      }
      await t.sendKeyEvent(k, character: ch);
      for (final m in mods.reversed) {
        await t.sendKeyUpEvent(m);
      }
      await t.pump();
      await t.pump();
    }

    await mod([LogicalKeyboardKey.altLeft], LogicalKeyboardKey.keyC, 'c');
    await mod([LogicalKeyboardKey.metaLeft], LogicalKeyboardKey.keyC, 'c');
    expect(state.grouped, isFalse, reason: 'Alt+C and Meta+C are not the plain c command');

    await mod([], LogicalKeyboardKey.keyC, 'c');
    expect(state.grouped, isTrue, reason: 'plain c toggles the grouped view');

    await mod([LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.altRight], LogicalKeyboardKey.keyC, 'c');
    expect(state.grouped, isFalse, reason: 'Ctrl+Alt is AltGr: typing c runs the letter');
  });

  group('a commit\'s right-click menu:', () {
    testWidgets('the timeline offers base and head; base selects the row, stays and says so', (t) async {
      final bases = <String>[], heads = <String>[];
      final view = await mount(t, onPutInBase: bases.add, onPutInHead: heads.add);
      await t.tap(find.text('main two'), buttons: kSecondaryButton);
      await t.pumpAndSettle();
      expect(find.text('Put in base'), findsOneWidget);
      expect(find.text('Put in head'), findsOneWidget);
      await t.tap(find.text('Put in base'));
      await t.pumpAndSettle();
      expect(bases, ['m2']);
      expect(heads, isEmpty);
      expect(state.selection.value, 3); // the row that was right-clicked
      expect(find.byType(GraphList), findsOneWidget); // still in History
      expect(find.text('Base set to m2. Right-click a commit for head.'), findsOneWidget);
      expect(view.focus.hasPrimaryFocus, isTrue);
    });

    testWidgets('the grouped view offers the same menu; head gets the full sha', (t) async {
      final bases = <String>[], heads = <String>[];
      await mount(t, onPutInBase: bases.add, onPutInHead: heads.add);
      await key(t, LogicalKeyboardKey.keyC);
      expect(find.byType(GroupedList), findsOneWidget);
      await t.tap(
        find.descendant(of: find.byType(GroupedList), matching: find.text('b two')),
        buttons: kSecondaryButton,
      );
      await t.pumpAndSettle();
      expect(find.text('Put in base'), findsOneWidget);
      expect(find.text('Put in head'), findsOneWidget);
      await t.tap(find.text('Put in head'));
      await t.pumpAndSettle();
      expect(bases, isEmpty);
      expect(heads, ['b2']);
    });

    testWidgets('head in the timeline gets the full sha', (t) async {
      final heads = <String>[];
      await mount(t, onPutInBase: (_) {}, onPutInHead: heads.add);
      await t.tap(find.text('main two'), buttons: kSecondaryButton);
      await t.pumpAndSettle();
      await t.tap(find.text('Put in head'));
      await t.pumpAndSettle();
      expect(heads, ['m2']);
    });

    testWidgets('without both callbacks a right click shows no menu', (t) async {
      await mount(t, onPutInBase: (_) {});
      await t.tap(find.text('main two'), buttons: kSecondaryButton);
      await t.pumpAndSettle();
      expect(find.text('Put in base'), findsNothing);
      expect(find.text('Put in head'), findsNothing);
    });
  });

  group('range', () {
    testWidgets('the label steps to the next range, the menu picks any; kept per repo', (t) async {
      await mount(t, root: '/kept');
      expect(find.text('7 days'), findsOneWidget);
      expect(backend.graphCalls.first, startsWith('since=7.days.ago'));
      await t.tap(find.text('7 days'));
      await t.pump();
      await t.pump();
      expect(state.range, HistoryRange.days30);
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
      expect(state.range, HistoryRange.days7);
    });

    testWidgets('a saved range stays, whatever a first visit starts at', (t) async {
      Prefs.load().setText('historyRange:/saved', 'days30');
      await mount(t, root: '/saved');
      expect(state.range, HistoryRange.days30);
      expect(Prefs.load().text('historyRange:/saved'), 'days30');
    });

    testWidgets('a first visit widens on its own until the range has a commit', (t) async {
      final b = FakeHistoryBackend(bySince: {'7.days.ago': const [], '30.days.ago': const [], '6.months.ago': const []});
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
      // the 7 days have only PR-b's tip; its older commits come with revs ^main PR-b
      final b = FakeHistoryBackend(
        bySince: {'7.days.ago': [c('b2', ['b1'], 'b two', ['PR-b'])]},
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
    expect(find.textContaining('· 2 commits'), findsNothing);
    expect(find.byTooltip('PR-b\non PR-a · 2 commits'), findsNWidgets(2)); // its heading and its tip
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

    testWidgets('the subjects line up, whatever labels a row has, in both views at every width', (t) async {
      await mount(t, with_: FakeHistoryBackend(commits: crowded, branches: branches));

      /// Where the subject starts (its x, from the row's left edge) in every row on screen.
      Set<double> starts(Type list) => {
        for (final e in find.descendant(of: find.byType(list), matching: find.byType(GraphRowContent)).evaluate())
          t.getTopLeft(find.descendant(
                of: find.byWidget(e.widget),
                matching: find.byWidgetPredicate((w) => w is LayoutId && w.id == HistoryColumn.subject),
              )).dx -
              t.getTopLeft(find.byWidget(e.widget)).dx,
      };
      for (final width in [1400.0, 1200.0, 700.0, 450.0, 287.0]) {
        await t.binding.setSurfaceSize(Size(width, 800));
        await t.pump();
        await t.pump();
        expect(find.text('top one').evaluate(), isNotEmpty); // has no labels
        final timeline = starts(GraphList);
        expect(timeline, hasLength(1), reason: 'timeline at $width');
        await key(t, LogicalKeyboardKey.keyC);
        expect(starts(GroupedList), hasLength(1), reason: 'grouped at $width');
        await key(t, LogicalKeyboardKey.keyC);
        state.columns.toggle(HistoryColumn.labels);
        await t.pump();
        expect(starts(GraphList).single, lessThan(timeline.single)); // the subject takes the column's room
        state.columns.toggle(HistoryColumn.labels);
        await t.pump();
        expect(t.takeException(), isNull);
      }
    });
  });

  group('the divider and the detail:', () {
    double detailWidth(WidgetTester t) => t.getSize(find.byKey(const ValueKey('detail'))).width;
    final divider = find.byType(PaneLeftEdge);
    final detail = find.byKey(const ValueKey('detail'));

    Future<void> resize(WidgetTester t, double width) async {
      await t.binding.setSurfaceSize(Size(width, 800));
      await t.pump();
      await t.pump(); // the fit is told after the frame that found it
      expect(t.takeException(), isNull);
    }

    /// Waits out the double tap, so the next drag is not taken for its second half.
    Future<void> drag(WidgetTester t, List<double> moves) async {
      final g = await t.startGesture(t.getCenter(divider), kind: PointerDeviceKind.mouse);
      for (final dx in moves) {
        await g.moveBy(Offset(dx, 0)); // no pump in between, as several events arrive in one frame
      }
      await g.up();
      await t.pump(const Duration(milliseconds: 400));
    }

    testWidgets('5 : 6 at first; moves without a frame between add up exactly; saved at the end of the drag', (t) async {
      await mount(t);
      final before = detailWidth(t);
      expect(before, closeTo((1400 - historyDividerWidth) * 6 / 11, .01));
      final g = await t.startGesture(t.getCenter(divider), kind: PointerDeviceKind.mouse);
      for (final dx in [-30.0, -25.0, 10.0, -40.0]) {
        await g.moveBy(Offset(dx, 0));
      }
      await t.pump();
      expect(detailWidth(t), closeTo(before + 85, .01));
      expect(Prefs.load().number(HistoryPanes.widthKey), isNull);
      await g.up();
      await t.pump(const Duration(milliseconds: 400));
      expect(Prefs.load().number(HistoryPanes.widthKey), (before + 85).round());

      await mount(t);
      expect(detailWidth(t), (before + 85).round());
    });

    testWidgets('a drag rebuilds neither side, and is timed once per frame', (t) async {
      await mount(t);
      final list = t.widget(find.byType(GraphList)), commit = t.widget(find.byType(CommitDetail));
      final diff = t.widget(find.byType(DiffView));
      final row = t.widget(find.byType(GraphRowContent).first);
      List<double> samples() => UiTiming.instance.samples['history.resizeDetail/paint'] ?? const [];
      final timed = samples().length;
      final g = await t.startGesture(t.getCenter(divider), kind: PointerDeviceKind.mouse);
      for (var frame = 0; frame < 3; frame++) {
        await g.moveBy(const Offset(-20, 0));
        await g.moveBy(const Offset(-20, 0));
        await t.pump();
      }
      await g.up();
      await t.pump(const Duration(milliseconds: 400));
      expect(samples().length - timed, 3);
      expect(identical(t.widget(find.byType(GraphList)), list), isTrue);
      expect(identical(t.widget(find.byType(GraphRowContent).first), row), isTrue);
      expect(identical(t.widget(find.byType(CommitDetail)), commit), isTrue);
      expect(identical(t.widget(find.byType(DiffView)), diff), isTrue);
    });

    testWidgets('past a limit and back the divider is under the pointer again; the limit is what is saved', (t) async {
      await mount(t);
      final before = detailWidth(t);
      final g = await t.startGesture(t.getCenter(divider), kind: PointerDeviceKind.mouse);
      await g.moveBy(const Offset(-1200, 0));
      await t.pump();
      expect(detailWidth(t), 1400 - historyDividerWidth - historySideMin);
      await g.moveBy(const Offset(1150, 0));
      await t.pump();
      expect(detailWidth(t), closeTo(before + 50, .01));
      await g.moveBy(const Offset(1200, 0));
      await t.pump();
      expect(detailWidth(t), historySideMin);
      await g.up();
      await t.pump(const Duration(milliseconds: 400));
      expect(Prefs.load().number(HistoryPanes.widthKey), historySideMin);
    });

    testWidgets('a double click goes back to 5 : 6 and forgets the width', (t) async {
      await mount(t);
      final before = detailWidth(t);
      await drag(t, [-100]);
      expect(detailWidth(t), closeTo(before + 100, .01));
      await t.tap(divider);
      await t.pump(const Duration(milliseconds: 60));
      await t.tap(divider);
      await t.pump(const Duration(milliseconds: 400));
      expect(detailWidth(t), closeTo(before, .01));
      expect(Prefs.load().number(HistoryPanes.widthKey), isNull);
    });

    testWidgets('the button hides and shows the detail, kept over a restart; Right shows it and goes in', (t) async {
      await mount(t);
      await t.tap(find.byTooltip('Hide the commit detail'));
      await t.pump();
      expect(detail, findsNothing);
      expect(divider, findsNothing);
      expect(t.getSize(find.byType(GraphList)).width, 1400);
      expect(Prefs.load().flag(HistoryPanes.detailKey, fallback: true), isFalse);
      await expectTooltipsInSemantics(t);

      await mount(t);
      expect(detail, findsNothing);
      await key(t, LogicalKeyboardKey.arrowRight);
      expect(detail, findsOneWidget);
      expect(state.pane.value, HistoryPane.files);
      expect(state.file.value, 0);
      expect(Prefs.load().flag(HistoryPanes.detailKey, fallback: false), isTrue);

      // Hidden from inside the detail: the keys go back to the list.
      await t.tap(find.byTooltip('Hide the commit detail'));
      await t.pump();
      expect(state.pane.value, HistoryPane.list);
      await t.tap(find.byTooltip('Show the commit detail (Right)'));
      await t.pump();
      expect(detail, findsOneWidget);
      expect(state.pane.value, HistoryPane.list);
    });

    testWidgets('too narrow for 280 a side: 5 : 6 without a drag; the dragged width comes back', (t) async {
      await mount(t);
      await drag(t, [-100]);
      final dragged = detailWidth(t);
      await resize(t, 560 + historyDividerWidth - 1);
      expect(detailWidth(t), closeTo(559 * 6 / 11, .01));
      expect(divider, findsNothing);
      await expectTooltipsInSemantics(t);
      await resize(t, 560 + historyDividerWidth);
      expect(divider, findsOneWidget);
      expect(detailWidth(t), historySideMin); // the dragged width, as far as there is room
      await resize(t, 1400);
      expect(detailWidth(t), closeTo(dragged, .01));
      await resize(t, 440 + historyDividerWidth); // the smaller side is exactly 200
      expect(find.byType(GraphList).hitTestable(), findsOneWidget);
      expect(detail, findsOneWidget);
      await expectTooltipsInSemantics(t);
      await resize(t, 440 + historyDividerWidth - 1);
      expect(detail, findsNothing);
    });

    testWidgets('one side at a time: a button on each side, Right and Left; widening brings both back', (t) async {
      await mount(t, width: 287); // the smallest window beside the expanded rail
      expect(t.takeException(), isNull);
      expect(detail, findsNothing);
      expect(find.byType(GraphList).hitTestable(), findsOneWidget);
      await expectTooltipsInSemantics(t);

      await t.tap(find.byTooltip('Show the commit detail (Right)'));
      await t.pump();
      expect(t.takeException(), isNull);
      expect(detailWidth(t), 287);
      expect(find.byType(GraphList), findsNothing); // offstage
      await expectTooltipsInSemantics(t);
      // The detail's own Graph button, not the view bar's.
      await t.tap(find.descendant(of: find.byType(HistorySplit), matching: find.text('Graph')));
      await t.pump();
      expect(detail, findsNothing);
      expect(find.byType(GraphList).hitTestable(), findsOneWidget);

      await key(t, LogicalKeyboardKey.arrowRight);
      expect(detail, findsOneWidget);
      await key(t, LogicalKeyboardKey.arrowRight);
      expect(state.pane.value, HistoryPane.diff);
      await key(t, LogicalKeyboardKey.arrowLeft);
      await key(t, LogicalKeyboardKey.arrowLeft);
      expect(detail, findsNothing);
      expect(Prefs.load().flag(HistoryPanes.detailKey, fallback: true), isTrue);

      state.selectSha('mm'); // a merge: its switch beside the files header
      await key(t, LogicalKeyboardKey.arrowRight);
      expect(t.takeException(), isNull);
      await resize(t, 1400);
      expect(detail, findsOneWidget);
      expect(find.byType(GraphList).hitTestable(), findsOneWidget);
    });

    testWidgets('one side at a time leaves a hidden detail hidden when there is room again', (t) async {
      await mount(t);
      await t.tap(find.byTooltip('Hide the commit detail'));
      await t.pump();
      await resize(t, 287);
      await key(t, LogicalKeyboardKey.arrowRight);
      expect(detail, findsOneWidget);
      expect(Prefs.load().flag(HistoryPanes.detailKey, fallback: true), isFalse);
      await resize(t, 1400);
      expect(detail, findsNothing);
      expect(state.pane.value, HistoryPane.list); // not in a side that is not there
    });

    testWidgets('one side: the search key brings the graph back and takes the keys', (t) async {
      final view = await mount(t, width: 287);
      await key(t, LogicalKeyboardKey.arrowRight);
      expect(detail, findsOneWidget);
      await key(t, LogicalKeyboardKey.slash);
      expect(detail, findsNothing);
      expect(view.queryFocus.hasFocus, isTrue);
    });

    testWidgets('one side: a tooltip on the graph does not outlive the switch', (t) async {
      await mount(t, width: 287);
      final handle = t.ensureSemantics();
      final tip = find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Show the commit detail (Right)');
      t.state<TooltipState>(tip).ensureTooltipVisible();
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(tip);
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 30));
        expect(orphanOverlayNodes(t), isEmpty);
      }
      handle.dispose();
    });

    for (final range in HistoryRange.values) {
      testWidgets('the header fits every width, range ${range.label}', (t) async {
        await mount(t);
        state.setRange(range);
        await t.pump();
        await t.pump();
        for (final width in [287.0, 360.0, 447.0, 500.0, 567.0, 800.0]) {
          await resize(t, width);
        }
      });
    }
  });

  group('columns:', () {
    final texts = {
      HistoryColumn.subject: 'b two',
      HistoryColumn.author: 'Mira',
      HistoryColumn.hash: 'b2',
      HistoryColumn.labels: 'PR-b',
    };
    Finder item(HistoryColumn c) => find.widgetWithText(CheckboxMenuButton, c.label);
    CheckboxMenuButton button(WidgetTester t, HistoryColumn c) => t.widget(item(c));

    /// The text of [column] in the row of b2, in the timeline or grouped.
    Finder cell(Type list, HistoryColumn column) => find.descendant(
      of: find.descendant(
        of: find.byType(list),
        matching: find.byWidgetPredicate((w) => w is GraphRowContent && w.row.commit.sha == 'b2'),
      ),
      matching: find.text(texts[column]!),
    );
    Finder lanes() => find.descendant(
      of: find.byType(GraphList),
      matching: find.byWidgetPredicate((w) => w is CustomPaint && w.painter is LanePainter),
    );

    Future<void> open(WidgetTester t) async {
      await t.tap(find.byTooltip('Pick the columns of the graph'));
      await t.pumpAndSettle();
    }

    Future<void> pick(WidgetTester t, HistoryColumn c) async {
      await t.tap(item(c));
      await t.pump(); // a menu button acts after the frame
      await t.pump();
      expect(t.takeException(), isNull);
      expect(item(c), findsOneWidget, reason: 'the menu stays open');
    }

    testWidgets('each one off and on in the timeline, with the menu open and no git call', (t) async {
      await mount(t);
      final calls = backend.graphCalls.length;
      final list = t.widget(find.byType(GraphList)), commit = t.widget(find.byType(CommitDetail));
      final header = t.widget(find.byType(HistoryFilterBar));
      await open(t);
      for (final c in HistoryColumn.values) {
        final shown = switch (c) {
          HistoryColumn.lanes => lanes(),
          HistoryColumn.date => find.byWidgetPredicate((w) => w is LayoutId && w.id == HistoryColumn.date),
          _ => cell(GraphList, c),
        };
        expect(shown, findsWidgets, reason: c.name);
        await pick(t, c);
        expect(shown, findsNothing, reason: c.name);
        expect(button(t, c).value, isFalse);
        await pick(t, c);
        expect(shown, findsWidgets, reason: c.name);
      }
      expect(backend.graphCalls, hasLength(calls));
      expect(identical(t.widget(find.byType(GraphList)), list), isTrue);
      expect(identical(t.widget(find.byType(CommitDetail)), commit), isTrue);
      expect(identical(t.widget(find.byType(HistoryFilterBar)), header), isTrue);
    });

    testWidgets('each one off and on in the grouped view, the labels too', (t) async {
      await mount(t);
      await key(t, LogicalKeyboardKey.keyC);
      await open(t);
      for (final c in texts.keys) {
        expect(cell(GroupedList, c), findsWidgets, reason: c.name);
        await pick(t, c);
        expect(cell(GroupedList, c), findsNothing, reason: c.name);
        await pick(t, c);
      }
    });

    testWidgets('the subject takes the room of a hidden column', (t) async {
      await mount(t);
      final subject = find.descendant(of: find.byType(GraphList), matching: find.text('main two'));
      final left = t.getTopLeft(subject).dx, before = t.getSize(subject).width;
      state.columns.toggle(HistoryColumn.author);
      await t.pump();
      expect(t.getSize(subject).width + t.getTopLeft(subject).dx, closeTo(before + left + 110, .01));
    });

    for (final last in HistoryColumn.values) {
      testWidgets('the last one, ${last.name}, is checked and dimmed, and fits every width', (t) async {
        await mount(t);
        await open(t);
        for (final c in HistoryColumn.values) {
          if (c != last) await pick(t, c);
        }
        expect(state.columns.value, {last});
        expect(button(t, last).value, isTrue);
        expect(button(t, last).onChanged, isNull);
        state.columns.toggle(last);
        expect(state.columns.value, {last});
        await expectTooltipsInSemantics(t);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        for (final width in [1400.0, 700.0, 450.0, 287.0]) {
          await t.binding.setSurfaceSize(Size(width, 800));
          await t.pump();
          await t.pump();
          expect(t.takeException(), isNull);
          if (texts.containsKey(last)) {
            expect(t.getSize(cell(GraphList, last)).width, greaterThan(10), reason: '${last.name} at $width');
          }
        }
        expect(state.columns.value, {last}); // a resize never changes the choice
      });
    }

    testWidgets('the choice is restored, unknown names are dropped, and hiding all is forgotten', (t) async {
      await mount(t);
      state.columns
        ..toggle(HistoryColumn.hash)
        ..toggle(HistoryColumn.lanes);
      expect(Prefs.load().strings(HistoryColumns.hiddenKey), ['lanes', 'hash']);
      await mount(t);
      expect(state.columns.value, {HistoryColumn.labels, HistoryColumn.subject, HistoryColumn.author, HistoryColumn.date});
      expect(lanes(), findsNothing);
      expect(cell(GraphList, HistoryColumn.hash), findsNothing);

      Prefs.load().setStrings(HistoryColumns.hiddenKey, ['gone', 'hash']);
      expect(HistoryColumns(Prefs.load()).value, HistoryColumn.values.toSet()..remove(HistoryColumn.hash));

      Prefs.load().setStrings(HistoryColumns.hiddenKey, [for (final c in HistoryColumn.values) c.name]);
      await mount(t);
      expect(state.columns.value, HistoryColumn.values.toSet());
      expect(Prefs.load().strings(HistoryColumns.hiddenKey), isEmpty);
      expect(cell(GraphList, HistoryColumn.subject), findsOneWidget);
    });

    testWidgets('grouped with only lanes and labels on: the subject stands in, the choice stays', (t) async {
      await mount(t);
      for (final c in [HistoryColumn.subject, HistoryColumn.author, HistoryColumn.date, HistoryColumn.hash]) {
        state.columns.toggle(c);
      }
      await key(t, LogicalKeyboardKey.keyC);
      expect(cell(GroupedList, HistoryColumn.subject), findsOneWidget);
      expect(cell(GroupedList, HistoryColumn.labels), findsOneWidget);
      expect(cell(GroupedList, HistoryColumn.author), findsNothing);
      expect(state.columns.value, {HistoryColumn.lanes, HistoryColumn.labels});
      await key(t, LogicalKeyboardKey.keyC);
      expect(cell(GraphList, HistoryColumn.subject), findsNothing);
    });

    testWidgets('a narrow pane drops a checked column, never brings an unchecked one back', (t) async {
      await mount(t);
      state.columns.toggle(HistoryColumn.date);
      await t.binding.setSurfaceSize(const Size(700, 800));
      await t.pump();
      await t.pump();
      expect(t.getSize(cell(GraphList, HistoryColumn.author)).width, 0);
      expect(find.byWidgetPredicate((w) => w is LayoutId && w.id == HistoryColumn.date), findsNothing);
      await open(t);
      expect(button(t, HistoryColumn.author).value, isTrue);
      expect(button(t, HistoryColumn.date).value, isFalse);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.binding.setSurfaceSize(const Size(1400, 800));
      await t.pumpAndSettle();
      expect(t.getSize(cell(GraphList, HistoryColumn.author)).width, 110);
      expect(find.byWidgetPredicate((w) => w is LayoutId && w.id == HistoryColumn.date), findsNothing);
    });

    testWidgets('the open menu: tooltips, cursor; closing it gives the keys back to the list', (t) async {
      final view = await mount(t);
      await open(t);
      await expectTooltipsInSemantics(t);
      final cursor = button(t, HistoryColumn.author).style!.mouseCursor!;
      expect(cursor.resolve({}), SystemMouseCursors.click);
      expect(cursor.resolve({WidgetState.disabled}), SystemMouseCursors.basic);
      await pick(t, HistoryColumn.author);
      await t.tap(find.byTooltip('Pick the columns of the graph'));
      await t.pumpAndSettle();
      expect(item(HistoryColumn.author), findsNothing);
      expect(view.focus.hasPrimaryFocus, isTrue);
      await key(t, LogicalKeyboardKey.keyJ);
      expect(state.selectedRow?.commit.sha, 'b1');
    });

    group('the heading row', () {
      final bar = find.byType(GraphHeadings);
      // in the row's layout: the open menu is below the bar in the widget tree too
      Finder heading(HistoryColumn c) => find.descendant(
        of: find.descendant(of: bar, matching: find.byType(CustomMultiChildLayout)),
        matching: find.text(c.label),
      );

      /// Where [column]'s cell is, in the heading row or in the row of b2 (which has a label).
      Rect place(WidgetTester t, Finder within, HistoryColumn column) => t.getRect(
        find.descendant(of: within, matching: find.byWidgetPredicate((w) => w is LayoutId && w.id == column)),
      );
      final b2 = find.byWidgetPredicate((w) => w is GraphRowContent && w.row.commit.sha == 'b2');

      void expectLinedUp(WidgetTester t, String reason) {
        final on = state.grouped ? HistoryColumns.grouped(state.columns.value) : state.columns.value;
        for (final c in on.where((c) => !state.grouped || c != HistoryColumn.lanes)) {
          final head = place(t, bar, c), cell = place(t, b2, c);
          expect(head.left, closeTo(cell.left, .01), reason: '${c.name} $reason');
          // the text of a label is as wide as it is; the other cells are as wide as their column
          if (c != HistoryColumn.labels) expect(head.right, closeTo(cell.right, .01), reason: '${c.name} $reason');
        }
        expect(t.takeException(), isNull, reason: reason);
      }

      testWidgets('names the columns, lined up with them in both views at every width', (t) async {
        await mount(t);
        for (final c in HistoryColumn.values) {
          expect(heading(c), findsOneWidget, reason: c.name);
        }
        for (final hidden in [null, HistoryColumn.lanes, HistoryColumn.labels, HistoryColumn.subject]) {
          if (hidden != null) state.columns.toggle(hidden);
          for (final width in [1400.0, 1200.0, 700.0, 450.0, 287.0]) {
            await t.binding.setSurfaceSize(Size(width, 800));
            await t.pump();
            await t.pump();
            expectLinedUp(t, 'timeline at $width without ${hidden?.name}');
            await key(t, LogicalKeyboardKey.keyC);
            expectLinedUp(t, 'grouped at $width without ${hidden?.name}');
            expect(heading(HistoryColumn.lanes), findsNothing); // a dot, not the lanes
            await key(t, LogicalKeyboardKey.keyC);
          }
          if (hidden != null) state.columns.toggle(hidden);
        }
      });

      testWidgets('stays put when the list scrolls; none without commits', (t) async {
        final many = [for (var i = 0; i < 100; i++) c('s$i', i == 99 ? [] : ['s${i + 1}'], 'commit $i')];
        await mount(t, with_: FakeHistoryBackend(commits: many, branches: const [{'name': 'main', 'sha': 's0'}]));
        final before = t.getRect(bar);
        final list = find.descendant(of: find.byType(GraphList), matching: find.byType(ListView));
        expect(t.getRect(list).top, before.bottom);
        await t.drag(list, const Offset(0, -600));
        await t.pump();
        expect(find.descendant(of: list, matching: find.text('commit 0')), findsNothing);
        expect(t.getRect(bar), before);
        expect(heading(HistoryColumn.subject).hitTestable(), findsOneWidget);
        state.setQuery('nothing has this');
        await t.pump();
        expect(bar, findsNothing);
      });

      for (final grouped in [false, true]) {
        testWidgets('a right click opens the columns menu there, grouped: $grouped', (t) async {
          final view = await mount(t);
          if (grouped) await key(t, LogicalKeyboardKey.keyC);
          final at = t.getCenter(heading(HistoryColumn.subject));
          await t.tapAt(at, buttons: kSecondaryButton);
          await t.pumpAndSettle();
          for (final c in HistoryColumn.values) {
            expect(item(c), findsOneWidget, reason: c.name);
          }
          final first = t.getTopLeft(item(HistoryColumn.lanes));
          expect((first - at).distance, lessThan(40), reason: 'the menu opens at the pointer');
          await expectTooltipsInSemantics(t);

          await pick(t, HistoryColumn.author); // checks that the menu stays open
          expect(button(t, HistoryColumn.author).value, isFalse);
          expect(heading(HistoryColumn.author), findsNothing);
          expect(cell(grouped ? GroupedList : GraphList, HistoryColumn.author), findsNothing);
          expect(Prefs.load().strings(HistoryColumns.hiddenKey), ['author']);

          await t.tapAt(t.getTopLeft(bar) + const Offset(2, 2)); // a click on the row closes it
          await t.pumpAndSettle();
          expect(item(HistoryColumn.author), findsNothing);
          expect(view.focus.hasPrimaryFocus, isTrue);

          await open(t); // the button's menu is the same one
          expect(button(t, HistoryColumn.author).value, isFalse);
          await pick(t, HistoryColumn.author);
          expect(heading(HistoryColumn.author), findsOneWidget);
        });
      }

      testWidgets('it has the pointer cursor and a tooltip', (t) async {
        await mount(t);
        expect(find.byTooltip('Right-click to show or hide columns'), findsOneWidget);
        final regions = t.widgetList<MouseRegion>(find.descendant(of: bar, matching: find.byType(MouseRegion)));
        expect(regions.map((r) => r.cursor), contains(SystemMouseCursors.click));
        await expectTooltipsInSemantics(t);
      });
    });
  });

  group('merge rows:', () {
    Finder row(String sha) => find.byWidgetPredicate((w) => w is GraphRowContent && w.row.commit.sha == sha);

    /// The row's own background: the nearest decoration around its content.
    BoxDecoration background(WidgetTester t, String sha) =>
        t.widget<DecoratedBox>(find.ancestor(of: row(sha), matching: find.byType(DecoratedBox)).first).decoration
            as BoxDecoration;
    void expectMerge(WidgetTester t, String sha, {bool merge = true}) =>
        expect(background(t, sha).gradient, merge ? mergeRowBackground.gradient : isNull, reason: sha);

    testWidgets('a merge has its background in the timeline and grouped, an ordinary commit has none', (t) async {
      await mount(t);
      expectMerge(t, 'mm');
      expectMerge(t, 'm2', merge: false);
      expect(t.getSize(row('mm')).height, t.getSize(row('m2')).height);
      state.columns.toggle(HistoryColumn.subject);
      await t.pump();
      expectMerge(t, 'mm');
      await key(t, LogicalKeyboardKey.keyC);
      state.toggleFold(''); // the commits in no stack
      await t.pump();
      expect(find.byType(GroupedList), findsOneWidget);
      expectMerge(t, 'mm');
      expectMerge(t, 'm2', merge: false);
    });

    testWidgets('selection and hover replace it', (t) async {
      await mount(t);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(t.getCenter(row('mm')));
      await t.pump();
      await mouse.moveBy(const Offset(2, 0));
      await t.pump();
      expectMerge(t, 'mm', merge: false);
      expect(background(t, 'mm').color, C.hover);
      await mouse.moveTo(Offset.zero);
      await t.pump();
      expectMerge(t, 'mm');
      state.selectSha('mm');
      await t.pump();
      expectMerge(t, 'mm', merge: false);
      expect(background(t, 'mm').color, C.surface2);
    });

    testWidgets('the text and the stack filter keep it', (t) async {
      final commits = [
        c('a1', ['mm'], 'a one', ['PR-a']),
        c('mm', ['m1', 'x1'], 'no merge by its name', ['main']),
        c('x1', ['m1'], "Merge branch 'only-by-name'"),
        c('m1', [], 'root'),
      ];
      const branches = [{'name': 'main', 'sha': 'mm'}, {'name': 'PR-a', 'sha': 'a1'}];
      await mount(t, with_: FakeHistoryBackend(commits: commits, branches: branches));
      expectMerge(t, 'x1', merge: false);
      await key(t, LogicalKeyboardKey.keyF);
      expect(state.shown!.rows.map((r) => r.commit.sha), ['a1', 'mm']);
      expectMerge(t, 'mm');
      await key(t, LogicalKeyboardKey.keyF);
      state.setQuery('m'); // "merge" in both, and m1 by its hash
      state.selectSha('m1');
      await t.pump();
      expectMerge(t, 'mm');
      expectMerge(t, 'x1', merge: false);
    });

    testWidgets('the text filter cannot match across subject, author and sha', (t) async {
      final commits = [
        {...c('s1', [], 'ends with foo'), 'author': 'Mira'},
      ];
      await mount(t, with_: FakeHistoryBackend(commits: commits, branches: const [{'name': 'main', 'sha': 's1'}]));
      state.setQuery('foo mira'); // the phrase spans the subject/author boundary: no match
      await t.pump();
      expect(state.shown!.rows.map((r) => r.commit.sha), isEmpty);
      state.setQuery('/foo.mira/'); // '.' does not cross the field boundary either
      await t.pump();
      expect(state.shown!.rows.map((r) => r.commit.sha), isEmpty);
      state.setQuery('mira'); // within the author field
      await t.pump();
      expect(state.shown!.rows.map((r) => r.commit.sha), ['s1']);
      state.setQuery('s1'); // within the sha field (the full sha is its own field)
      await t.pump();
      expect(state.shown!.rows.map((r) => r.commit.sha), ['s1']);
    });

    testWidgets('a path filter goes by the real parents, as does the merge switch', (t) async {
      final b = FakeHistoryBackend(
        byPath: {
          'a': [
            {...c('b2', ['mm', 'm1'], 'b two'), 'merge': false},
            {...c('mm', ['m1'], "Merge branch 'PR-x'"), 'merge': true},
            {...c('m1', [], 'root'), 'merge': false},
          ],
        },
      );
      await mount(t, with_: b);
      await state.setPath('a');
      state.selectSha('m1');
      await t.pump();
      expectMerge(t, 'mm');
      expectMerge(t, 'b2', merge: false);
      state.selectSha('mm');
      await t.pump();
      await t.pump();
      expect(find.text('What the merge did'), findsOneWidget);
    });

    testWidgets('"Merge branch \'x\'" is an icon and the branch, 2 px smaller; other subjects stay', (t) async {
      final commits = [
        c('m4', ['mm', 'y1'], "Merge branch 'PR-y' into main", ['main']),
        c('y1', ['mm'], "Merge branch 'only-by-name'"),
        c('mm', ['m1', 'x1'], "Merge branch 'PR-x'"),
        c('x1', ['m1'], 'x one'),
        c('m1', [], 'root'),
      ];
      await mount(t, with_: FakeHistoryBackend(commits: commits, branches: const [{'name': 'main', 'sha': 'm4'}]));
      Finder inRow(String sha, Finder f) => find.descendant(of: row(sha), matching: f);
      double size(Finder f) => t.widget<Text>(f).style!.fontSize!;

      void expectSubjects(String reason) {
        expect(inRow('mm', find.byIcon(Icons.merge_type_rounded)), findsOneWidget, reason: reason);
        expect(inRow('mm', find.text("Merge branch 'PR-x'")), findsNothing, reason: reason);
        final plain = inRow('mm', find.text('PR-x')), other = inRow('m4', find.text("Merge branch 'PR-y' into main"));
        expect(size(plain), size(other) - 2, reason: reason);
        expect(t.getSize(plain).width, greaterThan(20), reason: reason);
        expect(inRow('y1', find.text("Merge branch 'only-by-name'")), findsOneWidget, reason: reason);
        expect(find.byType(MergeSubject), findsOneWidget, reason: reason);
        // the text starts at the same x with and without the icon, and so does its heading
        final heading = find.descendant(of: find.byType(GraphHeadings), matching: find.text('Subject'));
        for (final text in [other, inRow('x1', find.text('x one')), heading]) {
          expect(t.getTopLeft(text).dx, closeTo(t.getTopLeft(plain).dx, .01), reason: reason);
        }
        expect(t.takeException(), isNull, reason: reason);
      }

      for (final width in [1400.0, 700.0, 450.0, 287.0]) {
        await t.binding.setSurfaceSize(Size(width, 800));
        await t.pump();
        await t.pump();
        expectSubjects('at $width');
      }
      await t.binding.setSurfaceSize(const Size(1400, 800));
      await key(t, LogicalKeyboardKey.keyC);
      state.toggleFold('');
      await t.pump();
      expectSubjects('grouped');
      await key(t, LogicalKeyboardKey.keyC);

      state.selectSha('mm');
      await t.pump();
      final detail = find.byType(CommitDetail);
      expect(find.descendant(of: detail, matching: find.text("Merge branch 'PR-x'")), findsOneWidget);
      state.setQuery("merge branch 'pr-x"); // the filter goes by the full subject
      await t.pump();
      expect(state.shown!.rows.map((r) => r.commit.sha), ['mm']);
      expect(find.byType(MergeSubject), findsOneWidget);
    });
  });

  testWidgets('the date column has no "ago"; hovering a date shows the date and time, in both views', (t) async {
    await mount(t);
    final date = DateTime.fromMillisecondsSinceEpoch(1764300000 * 1000); // c()'s, in local time
    final full = dateAndTime(date);
    expect(full, matches(RegExp(r'^\d{4}-\d\d-\d\d \d\d:\d\d$')));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    for (final list in [GraphList, GroupedList]) {
      if (list == GroupedList) await key(t, LogicalKeyboardKey.keyC);
      final rows = find.byType(list);
      expect(find.descendant(of: rows, matching: find.textContaining('ago')), findsNothing);
      expect(find.descendant(of: rows, matching: find.text(age(date))), findsWidgets);
      await mouse.moveTo(t.getCenter(find.descendant(of: rows, matching: find.byTooltip(full)).first));
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(find.text(full), findsOneWidget); // the bubble
      await mouse.moveTo(Offset.zero);
      await t.pumpAndSettle();
      expect(find.text(full), findsNothing);
      await expectTooltipsInSemantics(t);
    }
    expect(find.descendant(of: find.byType(CommitDetail), matching: find.textContaining('$full · ${ago(date)}')), findsWidgets);

    // a pane that gets too narrow for the column while the bubble shows takes the bubble along
    await key(t, LogicalKeyboardKey.keyC);
    final handle = t.ensureSemantics();
    await mouse.moveTo(t.getCenter(find.byTooltip(full).first));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.text(full), findsOneWidget);
    await t.binding.setSurfaceSize(const Size(450, 800));
    await t.pump();
    await t.pump();
    expect(find.byTooltip(full), findsNothing);
    expect(find.text(full), findsNothing);
    expect(orphanOverlayNodes(t), isEmpty);
    handle.dispose();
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

  group('the unmerged map:', () {
    testWidgets('u swaps the graph and the detail for the map of the current branch', (t) async {
      await mount(t);
      expect(find.byType(GraphList), findsOneWidget);
      await key(t, LogicalKeyboardKey.keyU);
      await t.pump();
      expect(state.overview, isTrue);
      expect(find.text('Unmerged off main'), findsOneWidget);
      expect(find.byType(UnmergedMapView), findsOneWidget);
      expect(find.text('3 branches · 2 stacked'), findsOneWidget);
      // the normal list, its filter bar and the commit detail are gone
      expect(find.byType(GraphList), findsNothing);
      expect(find.byType(HistoryFilterBar), findsNothing);
      expect(find.byType(CommitDetail), findsNothing);
      // the map points at PR-a and PR-b, in the stack
      expect(state.unmerged!.branches.map((b) => b.name), ['main', 'PR-a', 'PR-b']);
    });

    testWidgets('each node has its name under it, in the same tooltip as the dot', (t) async {
      await mount(t);
      await key(t, LogicalKeyboardKey.keyU);
      await t.pump();
      for (final name in ['main', 'PR-a', 'PR-b']) {
        final label = find.descendant(of: find.byType(UnmergedMapView), matching: find.text(name));
        expect(label, findsOneWidget, reason: name);
        final tip = t.widget<Tooltip>(find.ancestor(of: label, matching: find.byType(Tooltip)).first);
        expect(tip.message!.split('\n').first, name, reason: 'hovering the label shows the full name');
      }
      await expectTooltipsInSemantics(t);
    });

    test('a label is cut to 16 characters with an ellipsis at the end', () {
      expect(unmergedLabel('PR-a'), 'PR-a');
      expect(unmergedLabel('PR-sixteen-chars'), 'PR-sixteen-chars'); // exactly 16: whole
      expect(unmergedLabel('PR-seventeen-char'), 'PR-seventeen-ch…');
      expect(unmergedLabel('PR-seventeen-char').length, 16);
    });

    testWidgets('Esc or u returns to the graph; the list keys do not move the hidden graph', (t) async {
      await mount(t);
      state.select(0);
      await key(t, LogicalKeyboardKey.keyU);
      await t.pump();
      final selected = state.selection.value;
      await key(t, LogicalKeyboardKey.keyJ);
      expect(state.selection.value, selected); // the hidden list did not move
      await key(t, LogicalKeyboardKey.escape);
      expect(state.overview, isFalse);
      expect(find.byType(GraphList), findsOneWidget);
      expect(find.text('Unmerged off main'), findsNothing);

      await key(t, LogicalKeyboardKey.keyU);
      await t.pump();
      expect(state.overview, isTrue);
      await key(t, LogicalKeyboardKey.keyU);
      expect(state.overview, isFalse);
      expect(find.byType(GraphList), findsOneWidget);
    });

    testWidgets('the view bar switches between Graph and Unmerged', (t) async {
      await mount(t);
      // The label is part of the button: a click on the word switches.
      await t.tap(find.text('Unmerged'));
      await t.pump();
      await t.pump();
      expect(state.overview, isTrue);
      expect(find.text('Unmerged off main'), findsOneWidget);
      await expectTooltipsInSemantics(t);
      await t.tap(find.text('Unmerged')); // already shown: stays
      await t.pump();
      expect(state.overview, isTrue);
      await t.tap(find.text('Graph'));
      await t.pump();
      expect(state.overview, isFalse);
      expect(find.byType(GraphList), findsOneWidget);
    });

    testWidgets('the Lanes view: a column per unmerged branch; Esc goes back; u goes to the map', (t) async {
      await mount(t);
      await t.tap(find.descendant(of: find.byType(ViewBar), matching: find.text('Lanes')));
      await t.pump();
      await t.pump();
      expect(state.lanes, isTrue);
      expect(state.overview, isFalse);
      expect(find.text('Lanes off main'), findsOneWidget);
      expect(find.byType(LanesView), findsOneWidget);
      expect(find.byType(GraphList), findsNothing);
      expect(state.lanesMap!.branches.map((b) => b.name), ['main', 'PR-a', 'PR-b']);
      for (final name in ['main', 'PR-a', 'PR-b']) {
        expect(find.descendant(of: find.byType(LanesView), matching: find.text(name)), findsOneWidget, reason: name);
      }
      await expectTooltipsInSemantics(t);
      await key(t, LogicalKeyboardKey.keyU);
      await t.pump();
      expect(state.lanes, isFalse);
      expect(state.overview, isTrue);
      await t.tap(find.descendant(of: find.byType(ViewBar), matching: find.text('Lanes')));
      await t.pump();
      await key(t, LogicalKeyboardKey.escape);
      expect(state.lanes, isFalse);
      expect(find.byType(GraphList), findsOneWidget);
    });

    testWidgets('a click on a lane pill shows its whole name and cuts it again; a right click offers the merge', (t) async {
      await mount(t);
      await t.tap(find.descendant(of: find.byType(ViewBar), matching: find.text('Lanes')));
      await t.pump();
      await t.pump();
      Finder pill(String name) => find.descendant(of: find.byType(LanesView), matching: find.text(name));
      String tip(String name) => t.widget<Tooltip>(find.ancestor(of: pill(name), matching: find.byType(Tooltip)).first).message!;
      final cut = t.getSize(pill('PR-a')).width;
      expect(tip('PR-a'), contains('Click: the whole name'));
      await t.tap(pill('PR-a'));
      await t.pump();
      expect(tip('PR-a'), contains('Click: cut the name'));
      expect(pill('PR-a'), findsOneWidget);
      await t.tap(pill('PR-a'));
      await t.pump();
      expect(tip('PR-a'), contains('Click: the whole name'));
      expect(t.getSize(pill('PR-a')).width, cut);

      // the base has no parent to merge into; a branch offers it, and Esc closes the menu unmerged
      await t.tap(pill('main'), buttons: kSecondaryButton);
      await t.pump();
      expect(find.textContaining('Merge into'), findsNothing);
      await t.tap(pill('PR-b'), buttons: kSecondaryButton);
      await t.pump();
      expect(find.text('Merge into PR-a'), findsOneWidget);
      expect(find.text('Detach worktree'), findsNothing); // no worktree holds PR-b
      await key(t, LogicalKeyboardKey.escape);
      await t.pump();
      expect(find.textContaining('Merge into'), findsNothing);

      // a branch checked out in a linked worktree also offers to detach it, the base too
      state.worktreeList = const [
        Worktree(path: 'C:/repo', branch: 'main', isMain: true),
        Worktree(path: 'C:/wt/pr-b', branch: 'PR-b'),
        Worktree(path: 'C:/wt/main', branch: 'main'),
      ];
      await t.tap(pill('PR-b'), buttons: kSecondaryButton);
      await t.pump();
      expect(find.text('Merge into PR-a'), findsOneWidget);
      expect(find.text('Detach worktree'), findsOneWidget);
      await key(t, LogicalKeyboardKey.escape);
      await t.pump();
      await t.tap(pill('main'), buttons: kSecondaryButton);
      await t.pump();
      expect(find.textContaining('Merge into'), findsNothing);
      expect(find.text('Detach worktree'), findsOneWidget);
      await key(t, LogicalKeyboardKey.escape);
      await t.pump();
    });

    // The app is a Windows one: the scrollbar's thumb is interactive there (on a phone it is not).
    testWidgets('a narrow Lanes view pans by mouse drag and has a scrollbar; the wheel still scrolls the list', (t) async {
      // Four stacks of ten chained branches: wider and taller than the pane.
      final commits = <Map<String, Object?>>[
        for (var i = 0; i < 4; i++)
          for (var j = 0; j < 10; j++)
            c('c$i$j', [j == 0 ? 'm' : 'c$i${j - 1}'], 'c $i $j', ['s$i-$j']),
        c('m', [], 'root', ['main']),
      ];
      final branches = <Map<String, Object?>>[
        {'name': 'main', 'sha': 'm'},
        for (var i = 0; i < 4; i++)
          for (var j = 0; j < 10; j++) {'name': 's$i-$j', 'sha': 'c$i$j'},
      ];
      await mount(t, with_: FakeHistoryBackend(commits: commits, branches: branches), width: 500, height: 500);
      await t.tap(find.descendant(of: find.byType(ViewBar), matching: find.text('Lanes')));
      await t.pumpAndSettle(); // the lanes load, and the scrollbar fades in
      expect(find.byType(LanesView), findsOneWidget);

      final scrollables = find.descendant(of: find.byType(LanesView), matching: find.byType(Scrollable));
      expect(scrollables, findsNWidgets(2)); // the list down, the lanes sideways
      ScrollableState down() => t.state<ScrollableState>(scrollables.first);
      ScrollableState sideways() => t.state<ScrollableState>(scrollables.last);
      expect(sideways().position.axis, Axis.horizontal);
      expect(sideways().position.maxScrollExtent, greaterThan(0), reason: 'the lanes exceed the view');
      expect(down().position.maxScrollExtent, greaterThan(0), reason: 'the stacks exceed the view');

      // the scrollbar is the lanes' own, and it has a thumb to show
      final bar = t.widgetList<Scrollbar>(find.descendant(of: find.byType(LanesView), matching: find.byType(Scrollbar)))
          .firstWhere((s) => s.controller != null && s.controller!.positions.any((p) => p.axis == Axis.horizontal));
      expect(bar.thumbVisibility, isTrue);
      expect(bar.controller!.position.maxScrollExtent, greaterThan(0));

      // the thumb is painted: along the bottom edge, at the left while the lanes are not panned
      ScrollbarPainter thumb() => t
          .widgetList<CustomPaint>(find.descendant(of: find.byWidget(bar), matching: find.byType(CustomPaint)))
          .map((p) => p.foregroundPainter)
          .whereType<ScrollbarPainter>()
          .first;
      final barSize = t.getSize(find.byWidget(bar));
      final onThumb = Offset(4, barSize.height - 4);
      expect(thumb().hitTestOnlyThumbInteractive(onThumb, PointerDeviceKind.mouse), isTrue, reason: 'the thumb is at the bottom left');

      // a mouse drag pans the lanes, and leaves the list where it was; it starts on a pill, whose
      // tap must lose to it
      final anyPill = find.byWidgetPredicate((w) => w is Text && RegExp(r'^s\d-\d+$').hasMatch(w.data ?? '')).hitTestable().first;
      final name = t.widget<Text>(anyPill).data!;
      final pill = find.text(name);
      final x0 = t.getTopLeft(pill).dx;
      await t.dragFrom(t.getCenter(anyPill), const Offset(-200, 0), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      expect(sideways().position.pixels, greaterThan(0));
      expect(t.getTopLeft(pill).dx, lessThan(x0), reason: 'the pills moved with the pan');
      expect(down().position.pixels, 0);

      // A real mouse can deliver the whole pre-slop movement as one move: the pan still follows.
      final before = sideways().position.pixels;
      final next = find.byWidgetPredicate((w) => w is Text && RegExp(r'^s\d-\d+$').hasMatch(w.data ?? '')).hitTestable().first;
      final gesture = await t.startGesture(t.getCenter(next), kind: PointerDeviceKind.mouse);
      await gesture.moveBy(const Offset(-100, 0));
      await gesture.up();
      await t.pumpAndSettle();
      final pos = sideways().position;
      expect(pos.pixels, before + 100 > pos.maxScrollExtent ? pos.maxScrollExtent : before + 100, reason: 'one coalesced move pans the whole way');
      expect(thumb().hitTestOnlyThumbInteractive(onThumb, PointerDeviceKind.mouse), isFalse, reason: 'the thumb moved with the pan');

      // the wheel goes down, not sideways: the list scrolls and the lanes stay
      final pan = sideways().position.pixels;
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(t.getCenter(find.byType(LanesView)));
      await t.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      await t.pump();
      expect(down().position.pixels, greaterThan(0), reason: 'the wheel scrolled the list');
      expect(sideways().position.pixels, pan, reason: 'the wheel did not pan the lanes');
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('a Lanes view that fits does not pan', (t) async {
      await mount(t);
      await t.tap(find.descendant(of: find.byType(ViewBar), matching: find.text('Lanes')));
      await t.pump();
      await t.pump();
      final sideways = t.state<ScrollableState>(find.descendant(of: find.byType(LanesView), matching: find.byType(Scrollable)).last);
      expect(sideways.position.maxScrollExtent, 0);
      await t.dragFrom(t.getCenter(find.byType(LanesView)), const Offset(-200, 0), kind: PointerDeviceKind.mouse);
      await t.pump();
      expect(sideways.position.pixels, 0);
      // nothing to scroll: no thumb
      final bar = t.widgetList<Scrollbar>(find.descendant(of: find.byType(LanesView), matching: find.byType(Scrollbar)))
          .firstWhere((s) => s.controller != null && s.controller!.positions.any((p) => p.axis == Axis.horizontal));
      final painter = t
          .widgetList<CustomPaint>(find.descendant(of: find.byWidget(bar), matching: find.byType(CustomPaint)))
          .map((p) => p.foregroundPainter)
          .whereType<ScrollbarPainter>()
          .first;
      final size = t.getSize(find.byWidget(bar));
      expect(painter.hitTestOnlyThumbInteractive(Offset(4, size.height - 4), PointerDeviceKind.mouse), isFalse);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the keys L and T open the lanes and the worktrees from the graph; Esc goes back', (t) async {
      await mount(t);
      await capital(t, LogicalKeyboardKey.keyL, 'L'); // not Right, big
      await t.pump();
      expect(state.lanes, isTrue);
      expect(find.byType(LanesView), findsOneWidget);
      await capital(t, LogicalKeyboardKey.keyT, 'T'); // from one sub view to another
      await t.pump();
      expect(state.worktreeTable, isTrue);
      expect(state.lanes, isFalse);
      await capital(t, LogicalKeyboardKey.keyT, 'T'); // again: the graph
      await t.pump();
      expect(state.subView, isFalse);
      expect(find.byType(GraphList), findsOneWidget);
      await capital(t, LogicalKeyboardKey.keyT, 'T');
      await key(t, LogicalKeyboardKey.escape);
      await t.pump();
      expect(find.byType(GraphList), findsOneWidget);
    });

    testWidgets('the Worktrees view: a table of pills and paths, the main checkout first', (t) async {
      await mount(t);
      await t.tap(find.descendant(of: find.byType(ViewBar), matching: find.text('Worktrees')));
      await t.pump();
      await t.pump();
      expect(state.worktreeTable, isTrue);
      expect(find.text('Worktrees · 3'), findsOneWidget);
      expect(find.byType(WorktreesView), findsOneWidget);
      Finder inView(String text) => find.descendant(of: find.byType(WorktreesView), matching: find.text(text));
      expect(inView('BRANCH'), findsOneWidget);
      expect(inView('PATH'), findsOneWidget);
      for (final text in ['main', 'PR-a', 'detached 0123456']) {
        expect(inView(text), findsOneWidget, reason: text);
      }
      for (final path in ['C:/repo', 'C:/wt/pr-a', 'C:/wt/old']) {
        expect(find.descendant(of: find.byType(WorktreesView), matching: find.textContaining(path)), findsWidgets, reason: path);
      }
      // main checkout, then the linked branch, then the one without a branch
      double y(String text) => t.getTopLeft(inView(text)).dy;
      expect(y('main'), lessThan(y('PR-a')));
      expect(y('PR-a'), lessThan(y('detached 0123456')));
      // the pill and the path of a row share a column: the paths line up
      final x = [for (final p in ['C:/repo', 'C:/wt/pr-a', 'C:/wt/old']) t.getTopLeft(find.textContaining(p)).dx];
      expect(x.toSet().length, 1);
      await expectTooltipsInSemantics(t);
    });

    testWidgets('the view bar lights the button of the shown sub view, whichever it came from', (t) async {
      await mount(t);
      String lit() => [
        for (final b in t.widgetList<ViewButton>(find.descendant(of: find.byType(ViewBar), matching: find.byType(ViewButton))))
          if (b.selected && ['Graph', 'Unmerged', 'Lanes', 'Worktrees'].contains(b.label)) b.label,
      ].join(',');
      expect(lit(), 'Graph');
      for (final name in ['Unmerged', 'Lanes', 'Worktrees', 'Lanes', 'Unmerged', 'Worktrees', 'Graph']) {
        await t.tap(find.descendant(of: find.byType(ViewBar), matching: find.text(name)));
        await t.pump();
        await t.pump();
        expect(lit(), name, reason: 'after a click on $name');
      }
    });

    testWidgets('v steps through the views: graph, unmerged, lanes, worktrees, and round', (t) async {
      await mount(t);
      final seen = <HistorySub>[];
      for (var i = 0; i < 5; i++) {
        await capital(t, LogicalKeyboardKey.keyV, 'v');
        seen.add(state.sub);
      }
      expect(seen, [HistorySub.unmerged, HistorySub.lanes, HistorySub.worktrees, HistorySub.graph, HistorySub.unmerged]);
    });

    testWidgets('the open worktree is marked as in Repos: Active Directory label', (t) async {
      await mount(t);
      state.session.repo = RepoInfo({'cwd': 'C:/wt/pr-a', 'root': 'C:/wt/pr-a', 'head': 'PR-a'});
      await t.tap(find.descendant(of: find.byType(ViewBar), matching: find.text('Worktrees')));
      await t.pump();
      await t.pump();
      expect(find.text('Active Directory'), findsOneWidget);
      // on the row of PR-a
      final y = t.getCenter(find.text('Active Directory')).dy;
      expect((t.getCenter(find.descendant(of: find.byType(WorktreesView), matching: find.text('PR-a'))).dy - y).abs(), lessThan(4));
    });

    testWidgets('a worktree row is a button: pointer over its text, hover look, a click opens that folder', (t) async {
      await mount(t);
      await t.tap(find.descendant(of: find.byType(ViewBar), matching: find.text('Worktrees')));
      await t.pump();
      await t.pump();
      expect(find.descendant(of: find.byType(WorktreesView), matching: find.byType(SelectionArea)), findsOneWidget);
      final path = find.text('C:/wt/pr-a');
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      // over the path text and over the pill: the pointing hand, not the text cursor
      for (final over in [path, find.descendant(of: find.byType(WorktreesView), matching: find.text('PR-a'))]) {
        await mouse.moveTo(t.getCenter(over));
        await t.pump();
        expect(RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1), SystemMouseCursors.click);
      }
      // a click: with Neovim the session cannot switch in place, and says so
      await t.tap(path);
      await t.pump();
      expect(find.textContaining('needs the local backend'), findsOneWidget);
      // local mode: the click opens the folder (a path that is no repository: the error says so)
      state.session.kind = BackendKind.local;
      state.session.backend = null; // nothing to close: the fake is not a real connection
      await t.tap(path);
      await t.runAsync(() async {
        for (var i = 0; i < 100 && state.session.error == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await t.pump();
      expect(state.session.error ?? '', contains('cannot open C:/wt/pr-a'));
    });

    testWidgets('a branch with nothing unmerged off it shows the empty state', (t) async {
      await mount(t, with_: FakeHistoryBackend(branches: const [{'name': 'main', 'sha': 'm2'}]));
      await key(t, LogicalKeyboardKey.keyU);
      await t.pump();
      expect(find.text('No unmerged branches off main.'), findsOneWidget);
    });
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
