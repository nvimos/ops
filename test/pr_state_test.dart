@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/pr.dart';
import 'package:nvimos_poc/state/session.dart';

import 'session_test.dart' show until;
import 'support/nvim.dart';

void main() {
  test('the base is the checked-out branch, not main', () async {
    final repo = await makeRepo();
    await git(repo, ['checkout', '-q', '-b', 'feature']);
    await File('${repo.path}/a.txt').writeAsString('one\nTWO\nthree\nfour\nfive\n');
    await git(repo, ['commit', '-q', '-am', 'feature edit']);
    final nvim = await TestNvim.start(cwd: repo);
    await nvim.connect().then((r) => r.close());
    final s = Session(port: nvim.port);
    await s.connect();
    final pr = PrState(s);
    await until(() => !pr.loading && pr.branches != null);
    expect([pr.base, pr.head], ['feature', 'main']);
    pr.dispose();
    s.dispose();
    await nvim.stop();
  });

  test('merge puts head into base with a merge commit; canMerge needs a diff', () async {
    final repo = await makeRepo();
    await git(repo, ['checkout', '-q', '-b', 'feature']);
    await File('${repo.path}/b.txt').writeAsString('feature\\n');
    await git(repo, ['commit', '-q', '-am', 'feature work']);
    // Then main gets a commit of its own, so the histories diverge and the merge cannot fast-forward.
    await git(repo, ['checkout', '-q', 'main']);
    await File('${repo.path}/c.txt').writeAsString('main\\n');
    await git(repo, ['add', 'c.txt']);
    await git(repo, ['commit', '-q', '-m', 'main work']);
    final nvim = await TestNvim.start(cwd: repo);
    await nvim.connect().then((r) => r.close());
    final s = Session(port: nvim.port);
    await s.connect();
    final pr = PrState(s);
    await until(() => !pr.loading && pr.diff != null);
    pr.pick(base: 'main', head: 'feature');
    await until(() => !pr.loading && pr.diff != null && pr.canMerge);

    expect((await pr.merge()).error, isNull);
    expect((await git(repo, ['log', '-1', '--format=%P', 'main'])).trim().split(' '), hasLength(2));
    expect((await git(repo, ['branch', '--show-current'])).trim(), 'main'); // base stays checked out
    await until(() => !pr.loading && !pr.canMerge); // nothing left to merge, once the refreshes settle
    expect(pr.canMerge, isFalse);
    expect((await pr.merge()).error, contains('nothing that main lacks'));

    pr.dispose();
    s.dispose();
    await nvim.stop();
  });

  test('rebase puts head on top of base and says when there was nothing to do', () async {
    final repo = await makeRepo();
    await git(repo, ['checkout', '-q', '-b', 'feature']);
    await File('${repo.path}/b.txt').writeAsString('feature\n');
    await git(repo, ['add', 'b.txt']);
    await git(repo, ['commit', '-q', '-m', 'feature work']);
    await git(repo, ['checkout', '-q', 'main']);
    await File('${repo.path}/c.txt').writeAsString('main\n');
    await git(repo, ['add', 'c.txt']);
    await git(repo, ['commit', '-q', '-m', 'main work']);
    final nvim = await TestNvim.start(cwd: repo);
    await nvim.connect().then((r) => r.close());
    final s = Session(port: nvim.port);
    await s.connect();
    final pr = PrState(s);
    await until(() => !pr.loading && pr.diff != null);
    pr.pick(base: 'main', head: 'feature');
    await until(() => !pr.loading && pr.diff != null && pr.canRebase);

    final first = await pr.rebase();
    expect((first.error, first.upToDate), (null, false));
    expect((await git(repo, ['log', '-1', '--format=%s', 'HEAD~1'])).trim(), 'main work');
    expect((await git(repo, ['branch', '--show-current'])).trim(), 'feature');
    final again = await pr.rebase();
    expect((again.error, again.upToDate), (null, true)); // still feedback: "already on top"

    pr.dispose();
    s.dispose();
    await nvim.stop();
  });

  test('each picker leaves out the branch the other one has', () async {
    final repo = await makeRepo();
    await git(repo, ['branch', 'feature']);
    await git(repo, ['branch', 'other']);
    final nvim = await TestNvim.start(cwd: repo);
    await nvim.connect().then((r) => r.close());
    final s = Session(port: nvim.port);
    await s.connect();
    final pr = PrState(s);
    await until(() => !pr.loading && pr.branches != null);
    pr.pick(base: 'main', head: 'feature');
    expect(pr.baseNames, unorderedEquals(['main', 'other']));
    expect(pr.headNames, unorderedEquals(['feature', 'other']));
    pr.pick(base: 'other', head: 'main');
    expect(pr.baseNames, unorderedEquals(['other', 'feature']));
    expect(pr.headNames, unorderedEquals(['main', 'feature']));
    pr.dispose();
    s.dispose();
    await nvim.stop();
  });

  test('picks main and the newest other branch, loads commits and diff, refreshes on git hints', () async {
    final repo = await makeRepo();
    await git(repo, ['checkout', '-q', '-b', 'agent/x']);
    await File('${repo.path}/a.txt').writeAsString('one\nTWO\nthree\nfour\nfive\n');
    await git(repo, ['commit', '-q', '-am', 'agent edit']);
    await git(repo, ['checkout', '-q', 'main']);

    final nvim = await TestNvim.start(cwd: repo);
    await nvim.connect().then((r) => r.close());
    final s = Session(port: nvim.port);
    await s.connect();
    final pr = PrState(s);
    await until(() => !pr.loading && pr.diff != null);

    expect([pr.base, pr.head], ['main', 'agent/x']);
    expect(pr.commits.single.subject, 'agent edit');
    expect(pr.selected, 'a.txt');
    expect(pr.selectedFile!.additions, 1);

    // An agent commits more on its branch: the view follows without a manual refresh.
    await git(repo, ['checkout', '-q', 'agent/x']);
    await File('${repo.path}/c.txt').writeAsString('new\n');
    await git(repo, ['add', 'c.txt']);
    await git(repo, ['commit', '-q', '-m', 'agent adds c']);
    await until(() => pr.commits.length == 2 && pr.diff!.files.length == 2);

    pr.swap();
    await until(() => !pr.loading && pr.base == 'agent/x');
    expect(pr.commits, isEmpty);

    pr.dispose();
    s.dispose();
    await nvim.stop();
  });

  test('narrows to one commit and back; takes any revision; next/previous file in tree order', () async {
    final repo = await makeRepo();
    await git(repo, ['checkout', '-q', '-b', 'agent/x']);
    await File('${repo.path}/a.txt').writeAsString('one\nTWO\nthree\nfour\nfive\n');
    await git(repo, ['commit', '-q', '-am', 'edit a']);
    await Directory('${repo.path}/sub').create();
    await File('${repo.path}/sub/c.txt').writeAsString('new\n');
    await git(repo, ['add', '.']);
    await git(repo, ['commit', '-q', '-m', 'add sub/c']);
    await git(repo, ['checkout', '-q', 'main']);

    final nvim = await TestNvim.start(cwd: repo);
    await nvim.connect().then((r) => r.close());
    final s = Session(port: nvim.port);
    await s.connect();
    final pr = PrState(s);
    await until(() => !pr.loading && pr.diff != null);
    expect(pr.diff!.files.map((f) => f.path), unorderedEquals(['a.txt', 'sub/c.txt']));

    // One commit: only its file; the commit list keeps the whole range.
    final first = pr.commits.firstWhere((c) => c.subject == 'edit a');
    pr.narrow(first);
    await until(() => !pr.loading && pr.diff!.files.length == 1);
    expect(pr.diff!.files.single.path, 'a.txt');
    expect(pr.commits.length, 2);
    pr.narrow(first); // the same commit again: back to the full range
    await until(() => !pr.loading && pr.diff!.files.length == 2);
    expect(pr.narrowed, isNull);

    // Folders first in tree order: '' (a.txt) then sub/.
    pr.select('a.txt');
    pr.selectNext(1);
    expect(pr.selected, 'sub/c.txt');
    pr.selectNext(1);
    expect(pr.selected, 'sub/c.txt');
    pr.toggleAllDirs();
    expect(pr.collapsedDirs, isEmpty); // the selected file's folder stays open; the root has none
    pr.select('a.txt');
    pr.toggleAllDirs();
    expect(pr.collapsedDirs, {'sub'});

    // Keys: Tab cycles files -> commits -> diff; j/k move in the active pane; Enter on a commit
    // narrows to it; ]c moves the hunk; h folds the selected file's folder.
    expect(pr.pane, PrPane.files);
    pr.nextPane(1);
    expect(pr.pane, PrPane.commits);
    pr.moveCursor(1);
    expect(pr.commitCursor, 1);
    pr.moveCursor(5);
    expect(pr.commitCursor, 1); // clamped to the last commit
    pr.enter();
    await until(() => !pr.loading && pr.narrowed != null && pr.diff!.files.length == 1);
    pr.showAllCommits();
    await until(() => !pr.loading && pr.diff!.files.length == 2);
    pr.nextPane(1);
    expect(pr.pane, PrPane.diff);
    // After the diff come the base and head pickers (focus only; the pane stays).
    expect(pr.nextPane(1), same(pr.baseFocus));
    expect(pr.pane, PrPane.diff);
    pr.pane = PrPane.files;
    expect(pr.nextPane(-1), same(pr.headFocus));
    expect(pr.nextPane(1), isNull);
    expect(pr.pane, PrPane.commits);
    pr.pane = PrPane.files;
    pr.select('sub/c.txt');
    pr.moveHunk(1);
    expect(pr.hunk, 0);
    pr.moveHunk(1);
    expect(pr.hunk, 0); // one hunk only
    pr.foldSelected(fold: true);
    expect(pr.collapsedDirs, {'sub'});
    pr.foldSelected(fold: false);
    expect(pr.collapsedDirs, isEmpty);

    // Any revision git accepts.
    pr.pick(base: 'agent/x~1', head: 'agent/x');
    await until(() => !pr.loading && pr.base == 'agent/x~1');
    expect(pr.error, isNull);
    expect(pr.commits.single.subject, 'add sub/c');

    pr.pick(base: 'no-such-rev');
    await until(() => !pr.loading && pr.error != null);
    expect(pr.base, 'no-such-rev');

    pr.dispose();
    s.dispose();
    await nvim.stop();
  });

  test('Right goes from a list to the diff, Left back to that list', () async {
    final repo = await makeRepo();
    await git(repo, ['checkout', '-q', '-b', 'agent/x']);
    await File('${repo.path}/a.txt').writeAsString('one\nTWO\nthree\nfour\nfive\n');
    await git(repo, ['commit', '-q', '-am', 'agent edit']);
    await git(repo, ['checkout', '-q', 'main']);
    final nvim = await TestNvim.start(cwd: repo);
    await nvim.connect().then((r) => r.close());
    final s = Session(port: nvim.port);
    await s.connect();
    final pr = PrState(s);
    await until(() => !pr.loading && pr.diff != null);

    expect(pr.pane, PrPane.files);
    pr.movePane(-1); // nothing to the left of the lists
    expect(pr.pane, PrPane.files);
    pr.movePane(1); // Right from the file list: the diff
    expect(pr.pane, PrPane.diff);
    pr.movePane(1);
    expect(pr.pane, PrPane.diff);
    pr.movePane(-1); // Left: back to the list it came from
    expect(pr.pane, PrPane.files);
    pr.nextPane(1); // Tab: the commits
    expect(pr.pane, PrPane.commits);
    pr.movePane(1);
    expect(pr.pane, PrPane.diff);
    pr.movePane(-1);
    expect(pr.pane, PrPane.commits);

    pr.dispose();
    s.dispose();
    await nvim.stop();
  });

  test('Down past the last file goes to COMMITS, Up past the first commit back, Up past the first file to the picker', () async {
    final repo = await makeRepo();
    await git(repo, ['checkout', '-q', '-b', 'agent/x']);
    await File('${repo.path}/a.txt').writeAsString('one\nTWO\nthree\nfour\nfive\n');
    await git(repo, ['commit', '-q', '-am', 'agent edit']);
    await git(repo, ['checkout', '-q', 'main']);
    final nvim = await TestNvim.start(cwd: repo);
    await nvim.connect().then((r) => r.close());
    final s = Session(port: nvim.port);
    await s.connect();
    final pr = PrState(s);
    await until(() => !pr.loading && pr.diff != null && pr.selected == 'a.txt');

    expect(pr.pane, PrPane.files);
    expect(pr.diff!.files.length, 1); // a.txt is both the first and the last file
    expect(pr.moveCursor(1), isNull);
    expect(pr.pane, PrPane.commits); // not the diff
    expect(pr.moveCursor(1), isNull); // one commit: nothing below the last commit
    expect(pr.pane, PrPane.commits);
    expect(pr.moveCursor(-1), isNull);
    expect(pr.pane, PrPane.files);
    expect(pr.moveCursor(-1), pr.headFocus); // above the first file: the head picker

    pr.dispose();
    s.dispose();
    await nvim.stop();
  });
}
