@Tags(['integration'])
library;

// OpenSpec change `ops-ask-before-losing-work`, cases 5 and 6: moving the checkout never writes over
// an ignored file unasked; and case 7's question keeps the keys on Cancel. Real git and real files,
// driven through the views and questions as in the app.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/state/add_ignore.dart';
import 'package:nvimos_poc/state/pr.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/add_ignore/untrack_question.dart';
import 'package:nvimos_poc/ui/changes_view.dart';
import 'package:nvimos_poc/ui/pr_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/local_temp_repo.dart';
import 'support/nvim.dart';
import 'support/pump_until.dart';
import 'support/remote_repo.dart';
import 'support/tooltip_semantics.dart';

/// `main` is checked out and behind `origin/main`, which tracks local.cfg and notes.txt. Here
/// local.cfg is ignored and holds `mine`.
class _Behind {
  _Behind(this.repo, this.session);

  final RemoteRepo repo;
  final Session session;

  static Future<_Behind> make() async {
    final repo = await RemoteRepo.make();
    final peer = await repo.peer();
    await repo.peerPush(peer, 'main', file: 'local.cfg');
    await repo.peerPush(peer, 'main', file: 'notes.txt');
    await git(repo.work, ['fetch', '-q', 'origin']);
    File('${repo.work.path}/.git/info/exclude').writeAsStringSync('*.cfg\n');
    final behind = _Behind(repo, await _session(repo.path));
    behind.write('local.cfg', 'mine\n');
    return behind;
  }

  File file(String name) => File('${repo.work.path}/$name');
  void write(String name, String text) => file(name).writeAsStringSync(text);
  String read(String name) => file(name).readAsStringSync();
  Future<String> head() async => (await git(repo.work, ['rev-parse', 'HEAD'])).trim();
}

Future<Session> _session(String path) async {
  final backend = await LocalBackend.open(path);
  addTearDown(backend.close);
  return Session()
    ..backend = backend
    ..repo = RepoInfo({'cwd': path, 'root': path, 'head': 'main'});
}

/// `other` tracks local.cfg and late.cfg; on `main`, checked out and clean, local.cfg is ignored.
class _Other {
  _Other(this.temp, this.session);

  final TempRepo temp;
  final Session session;

  static Future<_Other> make() async {
    final temp = await TempRepo.make();
    await temp.write('a.txt', 'a\n');
    await temp.git(['add', 'a.txt']);
    await temp.git(['commit', '-q', '-m', 'a']);
    await temp.git(['checkout', '-q', '-b', 'other']);
    await temp.write('local.cfg', 'theirs\n');
    await temp.write('late.cfg', 'theirs\n');
    await temp.git(['add', 'local.cfg', 'late.cfg']);
    await temp.git(['commit', '-q', '-m', 'other']);
    await temp.git(['checkout', '-q', 'main']);
    await temp.write('.git/info/exclude', '*.cfg\n');
    await temp.write('local.cfg', 'mine\n');
    return _Other(temp, await _session(temp.path));
  }

  File file(String name) => File('${temp.path}/$name');
  void write(String name, String text) => file(name).writeAsStringSync(text);
  String read(String name) => file(name).readAsStringSync();
  Future<String> branch() async => ((await temp.git(['branch', '--show-current'])).stdout as String).trim();

  /// A pick in the branch switcher of the Changes view.
  Future<void> pick(WidgetTester t, GlobalKey<ChangesViewState> view, String name) async {
    await pumpUntil(t, () => view.currentState!.st.status != null && view.currentState!.st.branches != null);
    t.widget<BranchSwitcher>(find.byType(BranchSwitcher)).onPick(name);
  }
}

Future<void> _show(WidgetTester t, Session s, Widget view) async {
  await t.binding.setSurfaceSize(const Size(1400, 900));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: Scaffold(body: view))));
}

Future<void> _until(WidgetTester t, Finder finder, {bool gone = false}) async {
  await pumpUntil(t, () => finder.evaluate().isEmpty == gone, timeout: const Duration(seconds: 20));
  expect(finder, gone ? findsNothing : findsOneWidget);
}

Future<void> _pause(WidgetTester t) async {
  await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await t.pump(const Duration(milliseconds: 400));
}

/// The checkout briefly removes a file while git rewrites it, so a poll treats it as not yet there.
bool _changed(File file, String from) {
  try {
    return file.readAsStringSync() != from;
  } on PathNotFoundException {
    return false;
  }
}

/// After an action went through: let the refresh that follows it finish, or its processes' timers
/// are still pending when the test ends.
Future<void> _settle(WidgetTester t) => pumpUntil(t, () => false, timeout: const Duration(seconds: 3));

const _long = Timeout(Duration(seconds: 90));

void main() {
  testWidgets('Changes: fast-forward with a clean tree asks about the ignored file; Cancel keeps it', (t) async {
    final b = (await t.runAsync(_Behind.make))!;
    final head = await t.runAsync(b.head);
    await _show(t, b.session, const ChangesView());
    final bar = find.text('Fast-forward');
    final question = find.text('Fast-forward main?');
    await _until(t, bar);

    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.escape]) {
      await t.tap(bar);
      await _until(t, question);
      expect(find.textContaining('1 ignored file here is also in origin/main'), findsOneWidget);
      expect(find.textContaining('keeps no copy:\nlocal.cfg'), findsOneWidget);
      await expectTooltipsInSemantics(t);
      await t.sendKeyEvent(key);
      await _until(t, question, gone: true);
      await _pause(t);
      expect(b.read('local.cfg'), 'mine\n');
      expect(await t.runAsync(b.head), head);
    }

    await t.tap(bar);
    await _until(t, question);
    await t.tap(find.text('Fast-forward and overwrite'));
    await pumpUntil(t, () => _changed(b.file('local.cfg'), 'mine\n'));
    await _settle(t);
    expect(b.read('local.cfg'), isNot('mine\n'));
  }, timeout: _long);

  testWidgets('Changes: fast-forward with changes lists the untracked and the ignored file', (t) async {
    final b = (await t.runAsync(_Behind.make))!;
    final head = await t.runAsync(b.head);
    b.write('a.txt', 'changed\n');
    b.write('notes.txt', 'my notes\n');
    await _show(t, b.session, const ChangesView());
    await _until(t, find.text('Fast-forward'));
    await t.tap(find.text('Fast-forward'));
    await _until(t, find.text('Fast-forward and discard'));
    expect(find.textContaining('2 untracked files that origin/main has too'), findsOneWidget);
    expect(find.textContaining('Stash and fast-forward writes over the ignored ones too'), findsOneWidget);
    expect(find.text('ignored'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await _until(t, find.text('Fast-forward and discard'), gone: true);
    await _pause(t);
    expect([b.read('a.txt'), b.read('notes.txt'), b.read('local.cfg')], ['changed\n', 'my notes\n', 'mine\n']);
    expect(await t.runAsync(b.head), head);
  }, timeout: _long);

  testWidgets('Pull request: fast-forward asks the same; a new ignored file meanwhile stops it', (t) async {
    final b = (await t.runAsync(_Behind.make))!;
    final head = await t.runAsync(b.head);
    // a second branch: base and head on one branch would show its bar twice
    await t.runAsync(() => git(b.repo.work, ['branch', 'topic']));
    final pr = (await t.runAsync(() async => PrState(b.session)))!;
    addTearDown(pr.dispose);
    await _show(t, b.session, PrView(state: pr));
    final question = find.text('Fast-forward main?');
    await _until(t, find.text('Fast-forward'));
    await t.tap(find.text('Fast-forward'));
    await _until(t, question);
    expect(find.textContaining('keeps no copy:\nlocal.cfg'), findsOneWidget);

    File('${b.repo.work.path}/.git/info/exclude').writeAsStringSync('*.cfg\nnotes.txt\n');
    b.write('notes.txt', 'new meanwhile\n');
    await t.tap(find.text('Fast-forward and overwrite'));
    await pumpUntil(t, () => b.session.notices.current != null, timeout: const Duration(seconds: 20));
    expect(b.session.notices.current?.detail, contains('Not fast-forwarded: notes.txt appeared'));
    await t.pump(const Duration(seconds: 7)); // the notice's own timer
    expect([b.read('local.cfg'), b.read('notes.txt')], ['mine\n', 'new meanwhile\n']);
    expect(await t.runAsync(b.head), head);
  }, timeout: _long);

  testWidgets('switch with a clean tree: asked about the ignored file; Enter and Esc keep it', (t) async {
    final o = (await t.runAsync(_Other.make))!;
    final view = GlobalKey<ChangesViewState>();
    await _show(t, o.session, ChangesView(key: view));
    final question = find.text('Switch to other?');

    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.escape]) {
      await o.pick(t, view, 'other');
      await _until(t, question);
      expect(find.textContaining('keeps no copy:\nlocal.cfg'), findsOneWidget);
      await expectTooltipsInSemantics(t);
      await t.sendKeyEvent(key);
      await _until(t, question, gone: true);
      await _pause(t);
      expect([o.read('local.cfg'), await t.runAsync(o.branch)], ['mine\n', 'main']);
    }

    await o.pick(t, view, 'other');
    await _until(t, question);
    await t.tap(find.text('Switch and overwrite'));
    await pumpUntil(t, () => _changed(o.file('local.cfg'), 'mine\n'));
    await _settle(t);
    expect([o.read('local.cfg'), await t.runAsync(o.branch)], ['theirs\n', 'other']);
  }, timeout: _long);

  testWidgets('switch with nothing in the way asks nothing', (t) async {
    final o = (await t.runAsync(_Other.make))!;
    o.file('local.cfg').deleteSync();
    final view = GlobalKey<ChangesViewState>();
    await _show(t, o.session, ChangesView(key: view));
    await o.pick(t, view, 'other');
    await pumpUntil(t, () => o.file('local.cfg').existsSync(), timeout: const Duration(seconds: 20));
    await _settle(t);
    expect(find.byType(AlertDialog), findsNothing);
    expect(await t.runAsync(o.branch), 'other');
  }, timeout: _long);

  testWidgets('Stash and checkout was told about the ignored file; one appearing meanwhile stops it', (t) async {
    final o = (await t.runAsync(_Other.make))!;
    o.write('a.txt', 'changed\n');
    final view = GlobalKey<ChangesViewState>();
    await _show(t, o.session, ChangesView(key: view));
    await o.pick(t, view, 'other');
    await _until(t, find.text('Stash and checkout'));
    expect(find.textContaining('Stash and checkout writes over the ignored ones too'), findsOneWidget);
    expect(find.text('local.cfg'), findsOneWidget);

    o.write('late.cfg', 'late\n');
    await t.tap(find.text('Stash and checkout'));
    await pumpUntil(t, () => o.session.notices.current != null, timeout: const Duration(seconds: 20));
    expect(o.session.notices.current?.detail, contains('Not switched: late.cfg appeared'));
    await t.pump(const Duration(seconds: 7)); // the notice's own timer
    expect([o.read('local.cfg'), o.read('late.cfg'), o.read('a.txt')], ['mine\n', 'late\n', 'changed\n']);
    expect(await t.runAsync(o.branch), 'main');
  }, timeout: _long);

  // case 7: the question once had no button with the keys, so Enter did nothing
  testWidgets('Drop the staged version? has the keys on Cancel: Enter closes it and keeps it', (t) async {
    final temp = (await t.runAsync(TempRepo.make))!;
    final session = (await t.runAsync(() async {
      await temp.write('a.txt', 'committed\n');
      await temp.git(['add', 'a.txt']);
      await temp.git(['commit', '-q', '-m', 'a']);
      await temp.write('a.txt', 'staged\n');
      await temp.git(['add', 'a.txt']);
      await temp.write('a.txt', 'on disk\n');
      return _session(temp.path);
    }))!;
    final state = (await t.runAsync(() async => AddIgnoreState(session)))!;
    addTearDown(state.dispose);
    await _show(t, session, const SizedBox());
    await pumpUntil(t, () => state.visible.isNotEmpty);
    state.selectAll();
    final question = find.text('Drop the staged version?');

    final asked = ignoreAndUntrack(t.element(find.byType(SizedBox)), state);
    await _until(t, question);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await _until(t, question, gone: true);

    expect((await asked).error, isNull);
    expect((await t.runAsync(() => temp.git(['show', ':a.txt'])))!.stdout, 'staged\n');
    expect(File('${temp.path}/.gitignore').readAsStringSync(), 'build/\n');
    await _settle(t);
  }, timeout: _long);

  // Runs a real git checkout that finishes near the default 11 s limit; a slow CI runner timed out.
  test('a branch that is not checked out moves without a question and without touching a file', () async {
    final b = await _Behind.make();
    await git(b.repo.work, ['checkout', '-q', '-b', 'topic']);
    b.session.repo = RepoInfo({'cwd': b.repo.path, 'root': b.repo.path, 'head': 'topic'});
    final pr = PrState(b.session);
    addTearDown(pr.dispose);
    var asked = false;

    final err = await pr.fastForward('main', ask: (_) async {
      asked = true;
      return null;
    });

    expect([err, asked, b.read('local.cfg')], [null, false, 'mine\n']);
    expect((await git(b.repo.work, ['rev-parse', 'main'])).trim(), (await git(b.repo.work, ['rev-parse', 'origin/main'])).trim());
  }, timeout: const Timeout(Duration(seconds: 60)));
}
