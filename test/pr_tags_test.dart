@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/pr.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/theme.dart';
import 'package:nvimos_poc/ui/view_bar.dart';

import 'session_test.dart' show until;
import 'support/nvim.dart';
import 'support/tooltip_semantics.dart';

/// A repository with a `feature` branch and the tags `v1`, then `v2`.
Future<Directory> _tagged() async {
  final repo = await makeRepo();
  await git(repo, ['tag', 'v1']);
  await git(repo, ['checkout', '-q', '-b', 'feature']);
  await File('${repo.path}/a.txt').writeAsString('one\nTWO\n');
  await git(repo, ['commit', '-q', '-am', 'feature edit']);
  // An annotated tag a day later, so the order by date is certain.
  final later = DateTime.now().add(const Duration(days: 1)).toUtc().toIso8601String();
  final made = await Process.run('git', ['-c', 'user.name=t', '-c', 'user.email=t@example.com', 'tag', '-a', 'v2', '-m', 'two'],
      workingDirectory: repo.path, environment: {'GIT_COMMITTER_DATE': later});
  expect(made.exitCode, 0, reason: '${made.stderr}');
  return repo;
}

Future<void> _lists(PrState pr) async {
  await until(() => !pr.loading && pr.diff != null);
  expect(pr.showTags, isFalse);
  expect([...pr.baseNames, ...pr.headNames], isNot(contains('v1')));
  final picked = [pr.base, pr.head];

  await pr.toggleTags();
  expect(pr.tags, ['v2', 'v1']);
  expect(pr.baseNames, [...pr.branchNames.where((n) => n != pr.head), 'v2', 'v1']);
  expect([pr.base, pr.head], picked, reason: 'tags never change the picks');

  pr.pick(base: 'v1', head: 'feature');
  await until(() => !pr.loading && pr.commits.length == 1);
  expect(pr.headNames, isNot(contains('v1')));

  await pr.toggleTags();
  expect(pr.tags, isEmpty);
  expect(pr.baseNames, isNot(contains('v2')));
  expect(pr.base, 'v1', reason: 'the pick stays');
}

void main() {
  test('local: the toggle adds the tags to both lists, newest first, and takes them out', () async {
    final repo = await _tagged();
    final s = Session(prefs: Prefs.memory());
    addTearDown(s.dispose);
    addTearDown(s.disconnect);
    await s.openFolder(repo.path);
    final pr = PrState(s);
    addTearDown(pr.dispose);
    await _lists(pr);
  });

  test('Neovim: the same through the relay', () async {
    final nvim = await TestNvim.start(cwd: await _tagged());
    await nvim.connect().then((r) => r.close()); // waits until it listens
    final s = Session(port: nvim.port, prefs: Prefs.memory());
    addTearDown(s.dispose);
    await s.connect();
    final pr = PrState(s);
    addTearDown(pr.dispose);
    await _lists(pr);
  });

  testWidgets('the view bar has a Tags button only where it is wired', (t) async {
    var taps = 0;
    Widget bar(VoidCallback? onTags) => MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: ViewBar(layout: DiffLayout.unified, mergeOpen: false, onLayout: (_) {}, onTags: onTags)),
    );
    await t.pumpWidget(bar(null));
    expect(find.text('Tags'), findsNothing);

    await t.pumpWidget(bar(() => taps++));
    await t.tap(find.text('Tags'));
    expect(taps, 1);
    await expectTooltipsInSemantics(t);
  });
}
