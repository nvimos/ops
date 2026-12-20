@Tags(['integration'])
library;

// OpenSpec change `ops-ask-before-losing-work`: a rebase never writes over or removes an ignored file
// unasked. Real git and real files, driven through the buttons as in the app.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/backend.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/state/merge_conflict.dart';
import 'package:nvimos_poc/state/pr.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/merge_dialogs.dart';
import 'package:nvimos_poc/ui/pr_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/local_temp_repo.dart';
import 'support/nvim.dart';
import 'support/pump_until.dart';
import 'support/temp_dirs.dart';
import 'support/tooltip_semantics.dart';

Future<void> _commit(TempRepo temp, Map<String, String> files) async {
  for (final e in files.entries) {
    await temp.write(e.key, e.value);
    await temp.git(['add', '-f', e.key]);
  }
  await temp.git(['commit', '-q', '-m', files.keys.join(' ')]);
}

/// `feature` is checked out. `main` tracks local.cfg and late.cfg; a commit of `feature` adds
/// mid.cfg and the next one removes it again. Here local.cfg and mid.cfg are ignored files of mine.
class _Repo {
  _Repo(this.temp, this.session);

  final TempRepo temp;
  final Session session;

  static Future<_Repo> make() async {
    final temp = await TempRepo.make();
    await _commit(temp, {'a.txt': 'a\n'});
    await temp.git(['checkout', '-q', '-b', 'feature']);
    await _commit(temp, {'f.txt': 'f\n'});
    await _commit(temp, {'mid.cfg': 'in between\n'});
    await temp.git(['rm', '-q', 'mid.cfg']);
    await temp.git(['commit', '-q', '-m', 'drop mid.cfg']);
    await temp.git(['checkout', '-q', 'main']);
    await _commit(temp, {'local.cfg': 'theirs\n', 'late.cfg': 'theirs\n'});
    await temp.git(['checkout', '-q', 'feature']);
    await temp.write('.git/info/exclude', '*.cfg\n');
    await temp.write('local.cfg', 'mine\n');
    await temp.write('mid.cfg', 'mine too\n');
    final backend = await LocalBackend.open(temp.path);
    backend.mergeTemp = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_merge_')).path;
    addTearDown(backend.close);
    final session = Session()
      ..backend = backend
      ..repo = RepoInfo({'cwd': temp.path, 'root': temp.path, 'head': 'feature'});
    return _Repo(temp, session);
  }

  File file(String name) => File('${temp.path}/$name');
  void write(String name, String text) => file(name).writeAsStringSync(text);
  String? read(String name) => file(name).existsSync() ? file(name).readAsStringSync() : null;
  List<String?> get mine => [read('local.cfg'), read('mid.cfg')];
  Future<String> refs() async => (await temp.git(['rev-parse', 'main', 'feature'])).stdout as String;
  Future<bool> rebased() async => (await temp.git(['rev-list', '--count', 'feature..main'])).stdout.toString().trim() == '0';
}

const _kept = ['mine\n', 'mine too\n'];

Future<_Repo> _make(WidgetTester t) async => (await t.runAsync(_Repo.make))!;

Future<void> _show(WidgetTester t, Widget body, {Session? session}) async {
  await t.binding.setSurfaceSize(const Size(1400, 900));
  addTearDown(() => t.binding.setSurfaceSize(null));
  final app = MaterialApp(theme: buildTheme(), home: Scaffold(body: body));
  await t.pumpWidget(session == null ? app : SessionScope(session: session, child: app));
}

/// The Pull request view with `main` as base and `feature` as head.
Future<void> _showPr(WidgetTester t, _Repo r) async {
  final pr = (await t.runAsync(() async => PrState(r.session)..pick(base: 'main', head: 'feature')))!;
  addTearDown(pr.dispose);
  await _show(t, PrView(state: pr), session: r.session);
  await pumpUntil(t, () => pr.canRebase && pr.diff != null, timeout: const Duration(seconds: 20));
}

Future<void> _until(WidgetTester t, Finder finder, {bool gone = false}) async {
  await pumpUntil(t, () => finder.evaluate().isEmpty == gone, timeout: const Duration(seconds: 20));
  expect(finder, gone ? findsNothing : findsOneWidget);
}

Future<void> _pause(WidgetTester t) async {
  await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await t.pump(const Duration(milliseconds: 400));
}

/// The notice of a rebase that did not run (in the app's shell: under a [SessionScope]).
Future<void> _notice(WidgetTester t, _Repo r, String text) async {
  await pumpUntil(t, () => r.session.notices.current != null, timeout: const Duration(seconds: 20));
  expect(r.session.notices.current?.detail, contains(text));
  await t.pump(const Duration(seconds: 7)); // the notice's own timer
}

/// After an action went through: let the refresh that follows it finish.
Future<void> _settle(WidgetTester t) => pumpUntil(t, () => false, timeout: const Duration(seconds: 3));

final _button = find.text('rebase');
final _question = find.text('Rebase feature onto main?');
const _long = Timeout(Duration(seconds: 90));

void main() {
  testWidgets('rebase button: asks about both files; Enter and Esc keep them; the answer runs it', (t) async {
    final r = await _make(t);
    final refs = await t.runAsync(r.refs);
    await _showPr(t, r);

    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.escape]) {
      await t.tap(_button);
      await _until(t, _question);
      expect(find.textContaining('2 ignored files here are also in the commits of this rebase'), findsOneWidget);
      expect(find.textContaining('keeps no copy:\nlocal.cfg\nmid.cfg'), findsOneWidget);
      await expectTooltipsInSemantics(t);
      await t.sendKeyEvent(key);
      await _until(t, _question, gone: true);
      await _pause(t);
      expect(r.mine, _kept);
      expect(await t.runAsync(r.refs), refs);
    }

    await t.tap(_button);
    await _until(t, _question);
    await t.tap(find.text('Rebase and overwrite'));
    await _until(t, find.text('Rebased feature onto main'));
    await _settle(t);
    // local.cfg is main's now; mid.cfg went with the commit that removed it
    expect(r.mine, ['theirs\n', null]);
  }, timeout: _long);

  testWidgets('rebase button: an ignored file that appears while asked stops it', (t) async {
    final r = await _make(t);
    final refs = await t.runAsync(r.refs);
    await _showPr(t, r);
    await t.tap(_button);
    await _until(t, _question);
    r.write('late.cfg', 'late\n');
    await t.tap(find.text('Rebase and overwrite'));
    await _notice(t, r, 'Not rebased: late.cfg appeared while you were asked');
    await _pause(t);
    expect([...r.mine, r.read('late.cfg')], [..._kept, 'late\n']);
    expect(await t.runAsync(r.refs), refs);
  }, timeout: _long);

  testWidgets('a plain untracked file that main ignores is refused, not removed', (t) async {
    final r = await _make(t);
    await t.runAsync(() async {
      // main's .gitignore covers n.txt, so from the first pick on git would take it for ignored
      await r.temp.git(['checkout', '-q', 'main']);
      await _commit(r.temp, {'.gitignore': 'n.txt\n'});
      await r.temp.git(['checkout', '-q', 'feature']);
      await _commit(r.temp, {'n.txt': 'in between\n'});
      await r.temp.git(['rm', '-q', 'n.txt']);
      await r.temp.git(['commit', '-q', '-m', 'drop n.txt']);
    });
    // the checkouts above took the ignored files, as git does
    r.write('local.cfg', 'mine\n');
    r.write('mid.cfg', 'mine too\n');
    r.write('n.txt', 'my notes\n');
    final refs = await t.runAsync(r.refs);
    await _showPr(t, r);
    await t.tap(_button);
    await _notice(t, r, 'Not rebased: untracked files in the way: n.txt');
    await _pause(t);
    expect(find.byType(AlertDialog), findsNothing);
    expect([...r.mine, r.read('n.txt')], [..._kept, 'my notes\n']);
    expect(await t.runAsync(r.refs), refs);
  }, timeout: _long);

  testWidgets('rebase with nothing in the way asks nothing', (t) async {
    final r = await _make(t);
    r.file('local.cfg').deleteSync();
    r.file('mid.cfg').deleteSync();
    await _showPr(t, r);
    await t.tap(_button);
    await _until(t, find.text('Rebased feature onto main'));
    await _settle(t);
    expect(find.byType(AlertDialog), findsNothing);
    expect(await t.runAsync(r.rebased), isTrue);
  }, timeout: _long);

  testWidgets('Rebase and merge with head checked out names the files and rechecks', (t) async {
    final r = await _make(t);
    final refs = await t.runAsync(r.refs);
    final conflicts = r.session.conflicts;
    final flow = MergeFlow(
      base: 'main',
      head: 'feature',
      controller: conflicts,
      check: () async => const MergeCheck(),
      run: (_) async => const MergeResult(error: baseMovedText),
      rebase: () => conflicts.rebaseBeside('main', 'feature'),
      again: (how) => conflicts.merge('main', 'feature', how: how),
    );
    await _show(
      t,
      Builder(builder: (c) => TextButton(onPressed: () => mergeWithChoices(c, flow), child: const Text('go'))),
    );
    final question = find.text('Rebase feature onto main, then merge?');

    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.escape]) {
      await t.tap(find.text('go'));
      await _until(t, question);
      expect(find.textContaining('feature is checked out here'), findsOneWidget);
      expect(find.textContaining('keeps no copy:\nlocal.cfg\nmid.cfg'), findsOneWidget);
      await t.sendKeyEvent(key);
      await _until(t, question, gone: true);
      await _pause(t);
      expect(r.mine, _kept);
      expect(await t.runAsync(r.refs), refs);
    }

    await t.tap(find.text('go'));
    await _until(t, question);
    r.write('late.cfg', 'late\n');
    await t.tap(find.text('Rebase and merge'));
    await _until(t, find.textContaining('Not rebased: late.cfg appeared while you were asked'));
    await _pause(t);
    expect([...r.mine, r.read('late.cfg')], [..._kept, 'late\n']);
    expect(await t.runAsync(r.refs), refs);
  }, timeout: _long);

  test('the Neovim backend lists the same files, also before it switches to head; an older relay: null', () async {
    final r = await _Repo.make();
    final nvim = await TestNvim.start(cwd: r.temp.dir);
    final remote = await NvimBackend.connect('127.0.0.1', nvim.port);
    addTearDown(remote.close);
    Future<List<String>> ask() async => (await remote.rebaseOverwrites('main', 'feature'))!.toList()..sort();

    expect(await ask(), ['local.cfg', 'mid.cfg']);
    expect((await r.session.backend!.rebaseOverwrites('main', 'feature'))!.toList()..sort(), await ask());

    // from another branch the relay checks feature out first, which writes f.txt
    await r.temp.git(['checkout', '-q', '-b', 'other', 'main~1']);
    await r.temp.write('f.txt', 'mine\n');
    expect(await ask(), ['f.txt', 'local.cfg', 'mid.cfg']);
    // the local backend refuses to rebase a branch that is not checked out: nothing is lost
    expect(await r.session.backend!.rebaseOverwrites('main', 'feature'), isEmpty);

    await remote.rpc.lua("require('nvimos.git').rebase_overwrites = nil");
    expect(await remote.rebaseOverwrites('main', 'feature'), isNull);
  });
}
