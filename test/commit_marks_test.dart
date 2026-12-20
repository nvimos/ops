@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/tasks/commit_marks.dart';
import 'package:nvimos_poc/tasks/parse.dart';
import 'package:nvimos_poc/tasks/workspace.dart';
import 'package:nvimos_poc/timing/ui_timing.dart';

import 'dart:io';

import 'session_test.dart' show until;
import 'support/local_temp_repo.dart';
import 'support/nvim.dart';
import 'support/temp_dirs.dart';
import 'workspace_test.dart' show planRepo;

final _targets = MarkTargets(
  [
    for (final id in ['TASK-17', 'TASK-18'])
      parseTask('backlog/tasks/$id.md', ['---', 'id: $id', 'title: x', 'status: To Do', '---']),
  ],
  parseChanges({
    'openspec/changes/invoice-schema/proposal.md': ['# invoices'],
  }, const {}),
);

List<String> ids(String message) => [
  for (final r in _targets.resolve(CommitMarks.parse(message))) '${r.kind.name} ${r.id}${r.target == null ? ' ?' : ''}',
];

BranchCommit commit(String sha, List<String> parents, String message, [List<String> branches = const []]) =>
    BranchCommit({'sha': sha, 'parents': parents, 'branches': branches, 'message': message});

void main() {
  group('a message', () {
    test('the hash line alone, the trailer alone, and both name the task', () {
      expect(ids('move invoices\n\n#TASK-17'), ['task TASK-17']);
      expect(ids('move invoices\n\nTask: TASK-17'), ['task TASK-17']);
      expect(
        ids('move invoices\n\nWhy.\n\n#TASK-17 #invoice-schema\n\n'
            'Task: TASK-17\nProposal: invoice-schema\nCo-Authored-By: agent <agent@example.com>\n'),
        ['task TASK-17', 'proposal invoice-schema'],
      );
    });

    test('ids match without case; the id shown is the one loaded here', () {
      expect(ids('x\n\n#task-17, #Invoice-Schema.'), ['task TASK-17', 'proposal invoice-schema']);
      expect(ids('x\r\n\r\ntask: task-17\r\n'), ['task TASK-17']);
    });

    test('a bare #17 is not TASK-17, nor is a part of an id, a word or a URL', () {
      expect(ids('fix #17\n\nFixes #17, #170, #TASK-1, #TASK-170'), isEmpty);
      expect(ids('x\n\na#TASK-17 http://host/page#TASK-17 docs/#TASK-17'), isEmpty);
      expect(ids('x\n\nTask: 17'), ['task 17 ?']);
    });

    test('a token that is no id here is nothing; an unknown trailer is kept, unresolved', () {
      expect(ids('x\n\n#NOTE-3 #todo'), isEmpty);
      expect(ids('x\n\nTask: NOTE-3'), ['task NOTE-3 ?']);
    });

    test('a trailer is trusted over the tokens of its kind', () {
      expect(ids('x\n\nUnlike #TASK-18.\n\nTask: TASK-17'), ['task TASK-17']);
      expect(ids('x\n\n#invoice-schema\n\nTask: TASK-17'), ['task TASK-17', 'proposal invoice-schema']);
    });

    test('only the last paragraph holds trailers, never the subject or prose', () {
      expect(ids('Task: TASK-17'), isEmpty);
      expect(ids('x\n\nTask: TASK-17\n\nMore text.'), isEmpty);
      expect(ids('x\n\nTask: TASK-17\nis what this is about'), isEmpty);
      expect(ids('x\n\nTask: TASK-17\nTask: TASK-18\n(cherry picked from commit abc)'), ['task TASK-17', 'task TASK-18']);
    });
  });

  test('the branches that name an id: through their own commits, stacked ones too', () {
    final commits = [
      commit('b1', ['a1'], 'b\n\nTask: TASK-18', ['PR-b']),
      commit('a1', ['a0'], 'a', ['PR-a', 'PR-same']),
      commit('a0', ['main0'], 'a0\n\n#TASK-17 #invoice-schema'),
      commit('c1', ['main0'], 'c', ['PR-c']),
    ];
    final m = BranchMarks.of(commits);
    expect(m.task('task-17'), ['PR-b', 'PR-a', 'PR-same']);
    expect(m.task('TASK-18'), ['PR-b']);
    expect(m.proposal('invoice-schema'), ['PR-b', 'PR-a', 'PR-same']);
    expect(m.task('17'), isEmpty);
    expect(BranchMarks.of(commits, previous: m).task('TASK-18'), ['PR-b']);
  });

  group('the branch of a task', () {
    late Session s;
    late Workspace ws;
    final t17 = parseTask('backlog/tasks/task-17.md', ['---', 'id: TASK-17', 'title: x', 'status: To Do', '---']);

    setUp(() {
      s = Session(port: 1);
      ws = Workspace(s)..tasks = [t17];
      ws.branches = Branches({
        'current': 'main',
        'branches': [
          for (final n in ['main', 'fix-login-timeout', 'task-17-invoices', 'wip/invoices']) {'name': n},
        ],
      });
    });
    tearDown(() {
      ws.dispose();
      s.dispose();
    });

    void mark(List<String> branches) =>
        ws.marks = BranchMarks.of([for (final b in branches) commit(b, [], 'x\n\nTask: TASK-17', [b])]);

    test('by hand, else its commits, else its name', () async {
      expect(ws.branchFor(t17), 'task-17-invoices', reason: 'no marks: the name rule');
      mark(['fix-login-timeout']);
      expect(ws.branchFor(t17), 'fix-login-timeout');
      await ws.linkBranch(t17, 'wip/invoices');
      expect(ws.branchFor(t17), 'wip/invoices', reason: 'another branch names it, the hand link wins');
      await ws.linkBranch(t17, null);
      expect(ws.branchFor(t17), 'fix-login-timeout');
    });

    test('of several marked branches: the one its name says, else none; a deleted one is ignored', () {
      mark(['fix-login-timeout', 'task-17-invoices']);
      expect(ws.branchFor(t17), 'task-17-invoices');
      mark(['fix-login-timeout', 'wip/invoices']);
      expect(ws.branchFor(t17), isNull);
      mark(['fix-login-timeout', 'deleted']);
      expect(ws.branchFor(t17), 'fix-login-timeout');
    });
  });

  test('the local backend: log has the whole message, branchMessages what the branches add to main', () async {
    final temp = await TempRepo.make();
    await temp.git(['checkout', '-q', '-b', 'fix/login']);
    await temp.git(['commit', '-q', '--allow-empty', '-m', 'one\n\nTask: TASK-17']);
    await temp.git(['checkout', '-q', '-b', 'top']);
    await temp.git(['commit', '-q', '--allow-empty', '-m', 'two']);
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);

    final log = await backend.log('main', 'fix/login');
    expect((log.single.subject, log.single.message), ('one', 'one\n\nTask: TASK-17'));
    final all = await backend.branchMessages('main');
    expect([for (final c in all) (c.message, c.branches)].toString(), '[(two, [top]), (one\n\nTask: TASK-17, [fix/login])]');
    expect(all.first.parents, [all.last.sha]);
    expect(BranchMarks.of(all).task('TASK-17'), unorderedEquals(['fix/login', 'top']));
  });

  test('a workspace reads the marks when a tip moves, and only then', () async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_appdata_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    int reads() => UiTiming.instance.samples['tasks.marks']?.length ?? 0;
    final repo = await planRepo();
    final s = Session();
    addTearDown(s.dispose);
    addTearDown(s.disconnect); // first: the watcher lets go of the folder
    await s.openFolder(repo.path);
    final ws = Workspace(s);
    addTearDown(ws.dispose);
    final start = reads();
    await until(() => ws.loaded && !ws.loading && reads() > start);
    expect(ws.branchFor(ws.task('TASK-2')!), isNull);

    await git(repo, ['checkout', '-q', '-b', 'fix-login-timeout']);
    await git(repo, ['commit', '-q', '--allow-empty', '-m', 'work\n\n#TASK-2']);
    await until(() => ws.branchFor(ws.task('TASK-2')!) == 'fix-login-timeout');
    await until(() => ws.ahead['fix-login-timeout'] == 1);

    final n = reads(), marks = ws.marks, targets = ws.markTargets;
    expect(identical(ws.markTargets, targets), isTrue, reason: 'made once per parse');
    await ws.readMarks();
    await ws.load();
    await ws.readMarks();
    expect(reads(), n, reason: 'no tip moved');
    expect(identical(ws.marks, marks), isTrue);
  });
}
