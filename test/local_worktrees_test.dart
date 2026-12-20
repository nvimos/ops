@Tags(['integration'])
library;

// Linked worktrees in the local backend (lib/local/local_worktrees.dart), with real git: which
// branches are checked out in one, what is uncommitted there, and detaching it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/state/history_lanes.dart';

import 'support/local_temp_repo.dart';
import 'support/temp_dirs.dart';

void main() {
  late TempRepo temp;
  late LocalBackend backend;
  late String wt;

  setUp(() async {
    temp = await TempRepo.make();
    backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);
    final outer = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_wt_'));
    wt = '${outer.path.replaceAll(r'\', '/')}/feat';
    await temp.git(['worktree', 'add', '-q', '-b', 'feat', wt]);
  });

  test('a branch in a linked worktree is listed with its folder; the main checkout is not', () async {
    final found = await backend.worktrees();
    String norm(String p) => p.replaceAll(r'\', '/').toLowerCase();
    // the main checkout first, then the linked one with its branch and a short hash
    expect(found.map((w) => (w.branch, w.isMain)), [('main', true), ('feat', false)]);
    expect(norm(found.first.path), norm(temp.path));
    expect(norm(found.last.path), norm(wt));
    expect(found.every((w) => w.head.length == 7), isTrue);
  });

  test('a detached worktree is listed without a branch', () async {
    await temp.git(['-C', wt, 'checkout', '-q', '--detach']);
    final found = (await backend.worktrees()).last;
    expect((found.branch, found.isMain), (null, false));
  });

  test('worktreeChanges lists staged, unstaged and untracked files of that worktree only', () async {
    expect(await backend.worktreeChanges(wt), isEmpty);
    File('$wt/new.txt').writeAsStringSync('x\n');
    File('$wt/.gitignore').writeAsStringSync('build/\nmore\n');
    final lines = await backend.worktreeChanges(wt);
    expect(lines.map((l) => l.substring(3)), unorderedEquals(['new.txt', '.gitignore']));
    expect(await Directory(temp.path).list().map((e) => e.path).where((p) => p.endsWith('new.txt')).isEmpty, isTrue);
  });

  test('detaching frees the branch and keeps the files and the changes', () async {
    File('$wt/work.txt').writeAsStringSync('mine\n');
    await backend.detachWorktree(wt);
    expect((await backend.worktrees()).where((w) => w.branch == 'feat'), isEmpty);
    expect((await temp.git(['-C', wt, 'rev-parse', '--abbrev-ref', 'HEAD'])).stdout.toString().trim(), 'HEAD');
    expect(File('$wt/work.txt').readAsStringSync(), 'mine\n');
    // the branch can now be checked out in the main checkout
    await temp.git(['checkout', '-q', 'feat']);
  });

  test('only a linked worktree of this repository can be asked about or detached', () async {
    await expectLater(backend.detachWorktree(temp.path), throwsA(anything));
    await expectLater(backend.worktreeChanges('${temp.path}/nowhere'), throwsA(anything));
  });

  test('worktreeWork leaves out what a pub get writes', () {
    expect(
      worktreeWork([
        ' M pubspec.lock',
        '?? windows/flutter/generated_plugin_registrant.cc',
        '?? .flutter_tool_state',
        ' M lib/a.dart',
        '?? notes.md',
      ]),
      ['lib/a.dart', 'notes.md'],
    );
  });
}
