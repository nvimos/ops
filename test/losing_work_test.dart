@Tags(['integration'])
library;

// OpenSpec change `ops-ask-before-losing-work`, cases 1 to 3: an open merge is not thrown away
// unasked. Real git and real files; the questions are answered as in the app, then the bytes checked.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/state/merge_conflict.dart';
import 'package:nvimos_poc/state/pr.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/conflict_view.dart';
import 'package:nvimos_poc/ui/merge_dialogs.dart';
import 'package:nvimos_poc/ui/pr_view.dart' show mergeBranches;
import 'package:nvimos_poc/ui/theme.dart';

import 'support/local_temp_repo.dart';
import 'support/pump_until.dart';
import 'support/temp_dirs.dart';
import 'support/tooltip_semantics.dart';

Future<void> _commit(TempRepo temp, Map<String, String> files) async {
  for (final e in files.entries) {
    await temp.write(e.key, e.value);
    await temp.git(['add', e.key]);
  }
  await temp.git(['commit', '-q', '-m', files.keys.join(' ')]);
}

/// main and feature both change a.txt, and the merge of feature waits in the conflict view.
class _Merge {
  _Merge(this.temp, this.session, this.path);

  final TempRepo temp;
  final Session session;
  final String path;

  ConflictController get conflicts => session.conflicts;

  static Future<_Merge> start() async {
    final temp = await TempRepo.make();
    await _commit(temp, {'a.txt': 'base\n', 'c.txt': 'c\n'});
    await temp.git(['checkout', '-q', '-b', 'feature']);
    await _commit(temp, {'a.txt': 'theirs\n'});
    await temp.git(['checkout', '-q', 'main']);
    await _commit(temp, {'a.txt': 'ours\n'});
    final backend = await LocalBackend.open(temp.path);
    backend.mergeTemp = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_merge_')).path;
    addTearDown(backend.close);
    final session = Session()..backend = backend;
    final path = (await session.conflicts.merge('main', 'feature')).conflict!.path;
    return _Merge(temp, session, path);
  }

  File file(String name) => File('$path/$name');

  Future<void> resolve() async {
    file('a.txt').writeAsStringSync('resolved by hand\n');
    expect(await conflicts.addFile('a.txt'), isNull);
  }

  Future<String> refs() async => (await temp.git(['rev-parse', 'main', 'feature'])).stdout as String;
}

Future<_Merge> _real(WidgetTester t, Future<_Merge> Function() make) async => (await t.runAsync(make))!;

Future<void> _pause(WidgetTester t) async {
  await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await t.pump(const Duration(milliseconds: 400));
}

Future<void> _finishButton(WidgetTester t, _Merge m) => t.pumpWidget(
  MaterialApp(
    theme: buildTheme(),
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => finishMerge(context, m.conflicts, m.conflicts.current!),
          child: const Text('go'),
        ),
      ),
    ),
  ),
);

/// The conflict view as the app opens it: shown only while a merge is open.
Future<void> _openView(WidgetTester t, _Merge m) => t.pumpWidget(
  MaterialApp(
    theme: buildTheme(),
    home: Scaffold(
      body: ListenableBuilder(
        listenable: m.conflicts,
        builder: (_, _) => m.conflicts.current == null ? const SizedBox() : ConflictPane(controller: m.conflicts),
      ),
    ),
  ),
);

Future<void> _until(WidgetTester t, Finder finder, {bool gone = false}) async {
  await pumpUntil(t, () => finder.evaluate().isEmpty == gone, timeout: const Duration(seconds: 20));
  expect(finder, gone ? findsNothing : findsOneWidget);
}

const _long = Timeout(Duration(seconds: 90));

void main() {
  testWidgets('Merge again after a restart: asked, Enter keeps it; Go on with it; Start over', (t) async {
    final m = await _real(t, () async {
      final m = await _Merge.start();
      await m.resolve();
      return m;
    });
    // the app was closed: a new session over the same folder knows nothing of the merge
    final again = Session()
      ..backend = m.session.backend
      ..repo = RepoInfo({'cwd': m.temp.path, 'root': m.temp.path, 'head': 'main'});
    final pr = (await t.runAsync(() async => PrState(again)..pick(base: 'main', head: 'feature')))!;
    addTearDown(pr.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(onPressed: () => mergeBranches(context, pr), child: const Text('go')),
          ),
        ),
      ),
    );
    final question = find.text('A merge of feature is already waiting');
    final resolved = m.file('a.txt');

    await t.tap(find.text('go'));
    await _until(t, question);
    expect(find.textContaining('Resolved: a.txt'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await _until(t, question, gone: true);
    await _pause(t);
    expect(resolved.readAsStringSync(), 'resolved by hand\n');
    expect(again.conflicts.current, isNull);

    await t.tap(find.text('go'));
    await _until(t, question);
    await t.tap(find.text('Go on with it'));
    await pumpUntil(t, () => again.conflicts.current != null);
    expect(resolved.readAsStringSync(), 'resolved by hand\n');

    await t.tap(find.text('go'));
    await _until(t, question);
    await t.tap(find.text('Start over'));
    await pumpUntil(t, () {
      try {
        // the folder is deleted and made again: it can vanish between the check and the read
        return resolved.readAsStringSync().contains('<<<<<<<');
      } on FileSystemException {
        return false;
      }
    });
    await pumpUntil(t, () => false, timeout: const Duration(seconds: 3)); // the refresh that follows
  }, timeout: _long);

  testWidgets('Rebase and merge over a resolved merge names the files; Esc and Enter keep it', (t) async {
    final m = await _real(t, () async {
      final m = await _Merge.start();
      await m.resolve();
      await _commit(m.temp, {'d.txt': 'main moved\n'});
      return m;
    });
    final before = await t.runAsync(m.refs);
    final question = find.text('Rebase feature onto main, then merge?');
    await _finishButton(t, m);

    for (final key in [LogicalKeyboardKey.escape, LogicalKeyboardKey.enter]) {
      await t.tap(find.text('go'));
      await _until(t, question);
      expect(find.textContaining('resolutions and edits in these files are lost:\na.txt'), findsOneWidget);
      await expectTooltipsInSemantics(t);
      await t.sendKeyEvent(key);
      await _until(t, question, gone: true);
      await _pause(t);
      expect(m.file('a.txt').readAsStringSync(), 'resolved by hand\n');
      expect(m.conflicts.current, isNotNull);
      expect(await t.runAsync(m.refs), before);
    }

    // another file is edited while the question is open: nothing runs, and it is named
    await t.tap(find.text('go'));
    await _until(t, question);
    m.file('c.txt').writeAsStringSync('edited meanwhile\n');
    await t.tap(find.text('Rebase and merge'));
    await _until(t, find.textContaining('Not rebased: c.txt changed'));
    expect(m.file('c.txt').readAsStringSync(), 'edited meanwhile\n');
    expect(await t.runAsync(m.refs), before);
  }, timeout: _long);

  testWidgets('conflicts gone under a worked-on merge: asked, Esc keeps it, Merge cleanly merges', (t) async {
    final m = await _real(t, () async {
      final m = await _Merge.start();
      await m.resolve();
      await _commit(m.temp, {'a.txt': 'theirs\n'}); // main takes feature's text: no conflict now
      return m;
    });
    final before = await t.runAsync(m.refs);
    final question = find.text('The conflicts are gone');

    await _openView(t, m);
    await _until(t, question);
    expect(find.textContaining('resolutions and edits in:\na.txt'), findsOneWidget);
    await expectTooltipsInSemantics(t);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await _until(t, question, gone: true);
    await _pause(t);
    expect(m.file('a.txt').readAsStringSync(), 'resolved by hand\n');
    expect(m.conflicts.current, isNotNull);
    expect(await t.runAsync(m.refs), before);

    // opened again: asked again; a file edited meanwhile stops the clean merge
    await t.pumpWidget(const SizedBox());
    await _openView(t, m);
    await _until(t, question);
    m.file('c.txt').writeAsStringSync('edited meanwhile\n');
    await t.tap(find.text('Merge cleanly'));
    await _until(t, find.textContaining('Not merged: c.txt changed'));
    expect(m.file('a.txt').readAsStringSync(), 'resolved by hand\n');
    expect(await t.runAsync(m.refs), before);

    await t.pumpWidget(const SizedBox());
    await _openView(t, m);
    await _until(t, question);
    await t.tap(find.text('Merge cleanly'));
    await pumpUntil(t, () => m.conflicts.current == null);
    expect(Directory(m.path).existsSync(), isFalse);
    expect(await t.runAsync(m.refs), isNot(before));
  }, timeout: _long);

  testWidgets('conflicts gone under an untouched merge: made plain, with a note', (t) async {
    final m = await _real(t, () async {
      final m = await _Merge.start();
      await _commit(m.temp, {'a.txt': 'theirs\n'});
      return m;
    });
    final before = await t.runAsync(m.refs);
    await _openView(t, m);
    await _until(t, find.textContaining('The conflicts are gone: feature merges into main'));
    expect(find.text('The conflicts are gone'), findsNothing);
    expect(Directory(m.path).existsSync(), isFalse);
    expect(await t.runAsync(m.refs), isNot(before));
  }, timeout: _long);

  test('what the question says when nothing was done, or when that cannot be told', () async {
    final m = await _Merge.start();
    expect(await m.conflicts.work(m.path), isEmpty);
    expect(droppedText(const [], ['a.txt']), isEmpty);
    expect(droppedText(null, ['a.txt']), allOf(contains('cannot tell'), contains('a.txt')));

    // an edit that is not added yet counts, in a conflicted file and in another
    m.file('a.txt').writeAsStringSync('half done\n');
    m.file('new.txt').writeAsStringSync('mine\n');
    expect(await m.conflicts.work(m.path), ['a.txt', 'new.txt']);
    expect(await m.conflicts.unshownWork(m.path, ['a.txt']), contains('new.txt'));
  });
}
