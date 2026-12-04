import 'dart:io';

import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/state/pr.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/review_marks.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/workspace.dart';
import 'package:nvimos_poc/ui/mark_chip.dart';
import 'package:nvimos_poc/ui/mode_rail.dart' show Mode, ModeRail;
import 'package:nvimos_poc/ui/pr_view.dart';
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/tasks/pull_request_button.dart';
import 'package:nvimos_poc/ui/tasks/tasks_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/temp_dirs.dart';
import 'support/tooltip_semantics.dart';

const _files = {
  'backlog/tasks/task-17 - invoices.md': ['---', 'id: TASK-17', 'title: migrate invoices', 'status: To Do', '---'],
  'backlog/tasks/task-18 - totals.md': ['---', 'id: TASK-18', 'title: print totals', 'status: To Do', '---'],
  'openspec/changes/invoice-schema/proposal.md': ['# the invoice schema', '', 'Status: To Do'],
  'openspec/changes/print-totals/proposal.md': ['# totals on paper', '', 'Status: To Do (backlog TASK-18)'],
};

const _both = '#TASK-17 #invoice-schema\n\nTask: TASK-17\nProposal: invoice-schema';

/// A `webshop` with branches whose commits (newest first) carry the given messages.
class FakeBackend implements RepoBackend {
  FakeBackend(this.messages);

  final Map<String, List<String>> messages;

  @override
  Future<Branches> branches() async => Branches({
    'current': 'main',
    'branches': [
      {'name': 'main', 'sha': 'm0'},
      for (final b in messages.keys) {'name': b, 'sha': '$b-0'},
    ],
  });

  @override
  Future<List<Commit>> log(String base, String ref) async {
    final head = ref.replaceFirst('refs/heads/', ''); // Pull request passes full refs
    return [
      for (final (i, m) in (messages[head] ?? const <String>[]).indexed)
        Commit({'sha': '$head-$i', 'short': 'sha$i', 'author': 'Mira', 'subject': 'commit $i', 'message': 'commit $i\n\n$m'}),
    ];
  }

  @override
  Future<List<BranchCommit>> branchMessages(String base, {int limit = 5000}) async => [
    for (final MapEntry(key: b, value: list) in messages.entries)
      for (final (i, m) in list.indexed)
        BranchCommit({
          'sha': '$b-$i',
          'parents': ['$b-${i + 1}'],
          'branches': [if (i == 0) b],
          'message': 'commit $i\n\n$m',
        }),
  ];

  @override
  Future<PrDiff> diff(String base, String head) async => PrDiff({'base': base, 'head': head, 'files': []});
  @override
  Future<Set<String>> merged(String base) async => {};
  @override
  Future<List<String>> mergePreflight(String base, String head) async => [];
  @override
  Future<Status> status() async => Status({'branch': 'main', 'files': []});
  @override
  Future<List<FileEntry>> listFiles(List<String> dirs) async => [
    for (final p in _files.keys) FileEntry({'path': p, 'mtime': 1764300000}),
  ];
  @override
  Future<List<FileText>> readFiles(List<String> paths) async => [
    for (final p in paths) FileText({'path': p, 'exists': _files.containsKey(p), 'lines': _files[p] ?? const []}),
  ];
  @override
  Stream<PlanningChange> get planningChanges => const Stream.empty();
  @override
  Stream<NvimEvent> get events => const Stream.empty();
  @override
  Future<void> get done async {}
  @override
  Future<void> close() async {}
  @override
  dynamic noSuchMethod(Invocation i) => Future<Never>.error(UnimplementedError('${i.memberName}'));
}

void main() {
  late Session s;

  setUp(() {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_jump_')).path;
  });
  tearDown(() => Prefs.baseOverride = null);

  Session session(Map<String, List<String>> messages) => s = Session(prefs: Prefs.load())
    ..backend = FakeBackend(messages)
    ..repo = RepoInfo({'cwd': '/webshop', 'root': '/webshop', 'head': 'main'});

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> show(WidgetTester t, Widget child, {double width = 1200}) async {
    await t.binding.setSurfaceSize(Size(width, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: Scaffold(body: child))));
    await settle(t);
  }

  /// The review of `fix`, with what its buttons opened.
  Future<(PrState, Workspace, List<String>)> review(
    WidgetTester t,
    List<String> messages, {
    double width = 1200,
    bool fromTask17 = false,
  }) async {
    session({'fix': messages});
    final pr = PrState(s), ws = Workspace(s);
    addTearDown(s.dispose);
    addTearDown(pr.dispose);
    addTearDown(ws.dispose);
    await settle(t);
    final opened = <String>[];
    await show(
      t,
      PrView(
        state: pr,
        workspace: ws,
        reviewing: fromTask17 ? ws.task('TASK-17') : null,
        onOpenTask: opened.add,
        onOpenChange: opened.add,
      ),
      width: width,
    );
    expect((pr.head, ws.loaded, pr.commits.length), ('fix', true, messages.length));
    return (pr, ws, opened);
  }

  final header = find.byType(MarksHeader), rows = find.byType(CommitRow);
  Finder within(Finder of, String text) => find.descendant(of: of, matching: find.text(text));
  List<String> chips(WidgetTester t, Finder of) => [
    for (final c in t.widgetList<MarkChip>(find.descendant(of: of, matching: find.byType(MarkChip)))) c.mark.id,
  ];

  group('the review', () {
    testWidgets('names the task and the proposal of its commits; each button opens its item', (t) async {
      final (_, _, opened) = await review(t, [_both, _both]);
      expect(chips(t, header), ['TASK-17', 'invoice-schema']);
      await t.tap(within(header, 'TASK-17'));
      await t.tap(within(header, 'invoice-schema'));
      await t.tap(within(rows.first, 'TASK-17'));
      expect(opened, ['TASK-17', 'openspec/changes/invoice-schema', 'TASK-17']);
    });

    testWidgets('two tasks: both in the header, the newest first; each row has its own', (t) async {
      final (pr, _, _) = await review(t, [_both, 'Task: TASK-18']);
      expect(chips(t, header), ['TASK-17', 'invoice-schema', 'TASK-18']);
      expect(chips(t, rows.at(0)), ['TASK-17', 'invoice-schema']);
      expect(chips(t, rows.at(1)), ['TASK-18']);
      await t.tap(within(rows.at(1), 'TASK-18'));
      expect(pr.narrowed, isNull, reason: 'the chip is not a click on the row');
    });

    testWidgets('an id that is not here is text, without a tooltip; no mark, no header', (t) async {
      final (_, _, opened) = await review(t, ['Task: NOTE-3']);
      final note = find.descendant(of: header, matching: find.byType(MarkChip));
      expect(within(note, 'NOTE-3'), findsOneWidget);
      expect(find.descendant(of: note, matching: find.byType(InkWell)), findsNothing);
      expect(find.descendant(of: note, matching: find.byType(Tooltip)), findsNothing);
      await t.tap(within(note, 'NOTE-3'));
      expect(opened, isEmpty);
    });

    testWidgets('no mark: no header', (t) async {
      await review(t, ['fixes #17']);
      expect(find.byType(MarkChip), findsNothing);
      expect(t.getSize(header).height, 0);
    });

    testWidgets('opened from a task the commits do not name: the banner and the header show both', (t) async {
      await review(t, ['Task: TASK-18'], fromTask17: true);
      expect(find.text('Done reviewing'), findsOneWidget);
      expect(find.text('TASK-17'), findsWidgets);
      expect(chips(t, header), ['TASK-18']);
    });

    testWidgets('a button has the pointer, a tooltip and a semantics node of its own', (t) async {
      await review(t, [_both]);
      expect(find.descendant(of: header, matching: find.byTooltip('Open this task')), findsOneWidget);
      expect(find.descendant(of: header, matching: find.byTooltip('Open this proposal')), findsOneWidget);
      final ink = find.ancestor(of: within(header, 'TASK-17'), matching: find.byType(InkWell));
      expect(t.widget<InkWell>(ink).mouseCursor, SystemMouseCursors.click);
      await expectTooltipsInSemantics(t);
    });

    testWidgets('many long ids do not overflow the header or a row', (t) async {
      final long = [for (var i = 0; i < 6; i++) 'Proposal: a-proposal-with-a-very-long-name-that-goes-on-and-on-and-on-$i'];
      await review(t, ['Task: TASK-17\n${long.join('\n')}'], width: 700);
      expect(find.descendant(of: header, matching: find.text('Commits…')), findsOneWidget);
      await t.tap(find.descendant(of: header, matching: find.text('Commits…')));
      await t.pump();
      expect(chips(t, header), hasLength(7));
      expect(t.takeException(), isNull);
    });

    testWidgets('the Commits label switches between one line and every name', (t) async {
      final long = [for (var i = 0; i < 6; i++) 'Proposal: a-proposal-with-a-very-long-name-that-goes-on-and-on-and-on-$i'];
      await review(t, ['Task: TASK-17\n${long.join('\n')}'], width: 700);
      final oneLine = t.getSize(header).height;
      expect(find.descendant(of: header, matching: find.byType(Wrap)), findsNothing);

      await t.tap(find.descendant(of: header, matching: find.text('Commits…')));
      await t.pump();
      expect(find.descendant(of: header, matching: find.text('Commits')), findsOneWidget);
      expect(find.descendant(of: header, matching: find.byType(Wrap)), findsOneWidget);
      expect(t.getSize(header).height, greaterThan(oneLine), reason: 'every name shows');

      await t.tap(find.descendant(of: header, matching: find.text('Commits')));
      await t.pump();
      expect(t.getSize(header).height, oneLine, reason: 'back to one line');
    });

    testWidgets('names that fit stay beside the label without an ellipsis', (t) async {
      await review(t, [_both]);
      expect(find.descendant(of: header, matching: find.text('Commits')), findsOneWidget);
      expect(find.descendant(of: header, matching: find.text('Commits…')), findsNothing);
      expect(chips(t, header), ['TASK-17', 'invoice-schema']);
      expect(t.getSize(header).height, lessThan(40), reason: 'one line');
    });

    testWidgets('the ids are looked up again only for other commits or planning', (t) async {
      final (pr, ws, _) = await review(t, [_both]);
      final marks = ReviewMarks(pr, ws);
      addTearDown(marks.dispose);
      var notices = 0;
      marks.addListener(() => notices++);
      final all = marks.all;
      pr.toggleCommits(); // a notice of the state, the same commits
      await ws.load();
      await pr.refresh();
      expect(identical(marks.all, all), isTrue);
      expect(notices, 0);
    });
  });

  group('the Pull request button', () {
    Future<(Workspace, GlobalKey<TasksViewState>, List<(String?, String)>)> tasks(
      WidgetTester t,
      Map<String, List<String>> messages,
    ) async {
      session(messages);
      final ws = Workspace(s);
      addTearDown(s.dispose);
      addTearDown(ws.dispose);
      await settle(t);
      final key = GlobalKey<TasksViewState>(), reviews = <(String?, String)>[];
      await show(t, TasksView(key: key, ws: ws, onReview: (task, b) => reviews.add((task?.id, b))));
      return (ws, key, reviews);
    }

    final button = find.byType(PullRequestButton);

    testWidgets('one branch names the task: its review; the proposal too, with no task', (t) async {
      final (_, key, reviews) = await tasks(t, {'fix': [_both]});
      key.currentState!.openTask('TASK-17');
      await settle(t);
      await t.tap(button);
      key.currentState!.openChangeDir('openspec/changes/invoice-schema');
      await settle(t);
      await t.tap(button);
      expect(reviews, [('TASK-17', 'fix'), (null, 'fix')]);
      await expectTooltipsInSemantics(t);
    });

    testWidgets('two branches: a menu, nothing is opened before the pick', (t) async {
      final (ws, key, reviews) = await tasks(t, {'fix': [_both], 'wip/invoices': [_both]});
      key.currentState!.openTask('TASK-17');
      await settle(t);
      expect(ws.branchFor(ws.task('TASK-17')!), isNull);
      await t.tap(button);
      await settle(t);
      expect(reviews, isEmpty);
      await t.tap(find.text('wip/invoices').last);
      await settle(t);
      expect(reviews, [('TASK-17', 'wip/invoices')]);
    });

    testWidgets('a hand link without marks has the button on that branch; unlinked, it goes', (t) async {
      final (ws, key, reviews) = await tasks(t, {'wip/invoices': ['no marks']});
      final task = ws.task('TASK-17')!;
      key.currentState!.openTask('TASK-17');
      await settle(t);
      expect(button, findsNothing);
      await ws.linkBranch(task, 'wip/invoices');
      await settle(t);
      expect(find.text('Review'), findsOneWidget, reason: 'the old button stays');
      await t.tap(button);
      expect(reviews, [('TASK-17', 'wip/invoices')]);
      await ws.linkBranch(task, null);
      await settle(t);
      expect(button, findsNothing);
    });

    testWidgets('a proposal: its own branch, then its task\'s; without marks, its task\'s; a hand link wins', (t) async {
      final (ws, _, _) = await tasks(t, {
        'own': ['Proposal: print-totals'],
        'the-task': ['Task: TASK-18'],
      });
      final change = ws.allChanges.singleWhere((c) => c.id == 'print-totals');
      expect(ws.changeReviewBranches(change), ['own', 'the-task']);
      await ws.linkBranch(ws.task('TASK-18')!, 'the-task');
      expect(ws.changeReviewBranches(change), ['the-task']);

      final (ws2, _, _) = await tasks(t, {'the-task': ['Task: TASK-18']});
      expect(ws2.changeReviewBranches(ws2.allChanges.singleWhere((c) => c.id == 'print-totals')), ['the-task']);
    });
  });

  testWidgets('in the app: review -> task, back, review -> proposal -> its review, back', (t) async {
    session({'fix': [_both]}).conn = Conn.connected;
    await t.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await settle(t);
    Mode mode() => t.widget<ModeRail>(find.byType(ModeRail)).mode;
    Object? selected() => t.state<TasksViewState>(find.byType(TasksView, skipOffstage: false)).selected;
    Future<void> back() async {
      await t.tapAt(const Offset(700, 850), buttons: kBackMouseButton);
      await settle(t);
    }

    await t.tap(within(header, 'TASK-17'));
    await settle(t);
    expect((mode(), selected()), (Mode.tasks, 'TASK-17'));
    await back();
    expect(mode(), Mode.pullRequest);

    await t.tap(within(header, 'invoice-schema'));
    await settle(t);
    expect((mode(), selected()), (Mode.tasks, const ChangeKey('openspec/changes/invoice-schema')));
    await t.tap(find.byType(PullRequestButton));
    await settle(t);
    expect(mode(), Mode.pullRequest);
    expect(find.text('Done reviewing'), findsNothing, reason: 'a proposal without a task has no banner');
    await back();
    expect((mode(), selected()), (Mode.tasks, const ChangeKey('openspec/changes/invoice-schema')));

    await t.pumpWidget(const SizedBox());
    s.dispose();
    await t.pump(const Duration(seconds: 1));
  });
}
