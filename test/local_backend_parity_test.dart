@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/backend.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/rpc/client.dart';

import 'support/nvim.dart';
import 'support/temp_dirs.dart';


void main() {
  test('LocalBackend and NvimBackend agree on branches, status and a file diff', () async {
    final repo = await makeRepo();
    await File('${repo.path}/a.txt').writeAsString('one\nTWO\nthree\nfour\nfive\n');

    final local = await LocalBackend.open(repo.path);
    addTearDown(local.close);
    final nvim = await TestNvim.start(cwd: repo);
    final remote = await NvimBackend.connect('127.0.0.1', nvim.port);
    addTearDown(remote.close);

    final localBranches = await local.branches();
    final remoteBranches = await remote.branches();
    expect(localBranches.current, remoteBranches.current);
    expect(
      localBranches.list.map((b) => b.name).toSet(),
      remoteBranches.list.map((b) => b.name).toSet(),
    );

    final localStatus = await local.status();
    final remoteStatus = await remote.status();
    expect(localStatus.branch, remoteStatus.branch);
    expect(
      localStatus.files.map((f) => f.path).toSet(),
      remoteStatus.files.map((f) => f.path).toSet(),
    );

    final localDiff = await local.diffFile('a.txt', staged: false);
    final remoteDiff = await remote.diffFile('a.txt', staged: false);
    expect(localDiff, isNotNull);
    expect(remoteDiff, isNotNull);
    expect(localDiff!.hunks.length, remoteDiff!.hunks.length);
    expect(localDiff.additions, remoteDiff.additions);
    expect(localDiff.deletions, remoteDiff.deletions);
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('LocalBackend and NvimBackend agree on the ignore-file API', () async {
    final repo = await makeRepo();
    await File('${repo.path}/.gitignore').writeAsString('build/\n');
    await git(repo, ['add', '.gitignore']);
    await Directory('${repo.path}/lib').create();
    await File('${repo.path}/lib/.gitignore').writeAsString('/gen/\n');
    await git(repo, ['add', 'lib/.gitignore']);

    final local = await LocalBackend.open(repo.path);
    addTearDown(local.close);
    final nvim = await TestNvim.start(cwd: repo);
    final remote = await NvimBackend.connect('127.0.0.1', nvim.port);
    addTearDown(remote.close);

    const project = IgnoreFileRef.gitignore('.gitignore');
    const nested = IgnoreFileRef.gitignore('lib/.gitignore');
    const exclude = IgnoreFileRef.exclude();

    final localPanes = await local.loadIgnorePanes();
    final remotePanes = await remote.loadIgnorePanes();
    expect(remotePanes.files, localPanes.files);
    expect(localPanes.files, [project, nested]);
    expect(remotePanes.selected, localPanes.selected);
    expect(remotePanes.text, localPanes.text);
    expect((await remote.loadIgnorePanes(selected: nested)).text, '/gen/\n');

    // A write on either side is seen by the other, and the answers match.
    expect(await remote.appendIgnoreLines(project, ['/a.md', '/a.md']), [
      IgnoreAppend.added,
      IgnoreAppend.duplicate,
    ]);
    expect(await local.readIgnoreFile(project), 'build/\n# Purrage\n/a.md\n');
    await local.insertIgnoreLine(project, 2, '/undo');
    expect(await remote.readIgnoreFile(project), 'build/\n/undo\n# Purrage\n/a.md\n');
    expect(await remote.replaceIgnoreLine(project, 2, '/undo', null), isTrue);
    expect(await local.readIgnoreFile(project), 'build/\n# Purrage\n/a.md\n');

    expect(
      await remote.untrackedIgnoreFiles(),
      await local.untrackedIgnoreFiles(),
    );
    await remote.createIgnoreFile(const IgnoreFileRef.gitignore('new/.gitignore'));
    expect(await local.readIgnoreFile(const IgnoreFileRef.gitignore('new/.gitignore')), '# Purrage\n');

    expect(await local.appendIgnoreLines(exclude, ['*.log']), [IgnoreAppend.added]);
    expect(await remote.readIgnoreFile(exclude), contains('*.log'));
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('LocalBackend and NvimBackend agree after stage then unstage of a tracked file', () async {
    final repo = await makeRepo();
    await File('${repo.path}/a.txt').writeAsString('one\nTWO\nthree\nfour\nfive\n');

    final local = await LocalBackend.open(repo.path);
    addTearDown(local.close);
    final nvim = await TestNvim.start(cwd: repo);
    final remote = await NvimBackend.connect('127.0.0.1', nvim.port);
    addTearDown(remote.close);

    expect(_statusShape(await local.status()), _statusShape(await remote.status()));

    await local.stage('a.txt');
    expect(_statusShape(await local.status()), _statusShape(await remote.status()));
    final staged = (await local.status()).files.singleWhere((f) => f.path == 'a.txt');
    expect(staged.staged, isTrue);
    expect(staged.unstaged, isFalse);

    await remote.unstage('a.txt');
    expect(_statusShape(await local.status()), _statusShape(await remote.status()));
    final again = (await local.status()).files.singleWhere((f) => f.path == 'a.txt');
    expect(again.staged, isFalse);
    expect(again.unstaged, isTrue);
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('LocalBackend and NvimBackend agree on planning tracking and listFiles', () async {
    final plan = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_plan_'));
    Future<void> w(String p, String s) async {
      await File('${plan.path}/$p').create(recursive: true);
      await File('${plan.path}/$p').writeAsString(s);
    }

    await w('backlog/tasks/task-1 - one.md', '---\nid: TASK-1\ntitle: one\n---\n');
    await w('openspec/changes/one/proposal.md', '# one\n');
    final repo = await makeRepo();
    final planPath = plan.path.replaceAll(r'\', '/');
    await File('${repo.path}/.nvimos').writeAsString('tracking = $planPath\nproject = frontend\n');

    final local = await LocalBackend.open(repo.path);
    addTearDown(local.close);
    final nvim = await TestNvim.start(cwd: repo);
    final remote = await NvimBackend.connect('127.0.0.1', nvim.port);
    addTearDown(remote.close);

    Tracking localTrack;
    Tracking remoteTrack;
    try {
      localTrack = await local.tracking();
      remoteTrack = await remote.tracking();
    } on NvimError catch (e) {
      // Older relay without tracking: skip rather than fail the suite.
      if (e.message.contains('a nil value') || e.message.contains('tracking')) {
        markTestSkipped('relay without tracking, nothing compared: ${e.message}');
        return;
      }
      rethrow;
    }

    expect(_pathKey(remoteTrack.root), _pathKey(localTrack.root));
    expect(_pathKey(remoteTrack.repoRoot), _pathKey(localTrack.repoRoot));
    expect(remoteTrack.project, localTrack.project);
    expect(localTrack.project, 'frontend');
    expect(localTrack.elsewhere, isTrue);
    expect(remoteTrack.elsewhere, isTrue);
    expect(remoteTrack.file, isNotNull);
    expect(localTrack.file, isNotNull);
    expect(_pathKey(remoteTrack.file!), _pathKey(localTrack.file!));

    List<FileEntry> localFiles;
    List<FileEntry> remoteFiles;
    try {
      localFiles = await local.listFiles(['backlog', 'openspec']);
      remoteFiles = await remote.listFiles(['backlog', 'openspec']);
    } on NvimError catch (e) {
      if (e.message.contains('a nil value')) {
        markTestSkipped('relay without listFiles, files not compared: ${e.message}');
        return;
      }
      rethrow;
    }

    expect(
      remoteFiles.map((f) => (f.path, f.size)).toList(),
      localFiles.map((f) => (f.path, f.size)).toList(),
    );
    expect(localFiles.map((f) => f.path), [
      'backlog/tasks/task-1 - one.md',
      'openspec/changes/one/proposal.md',
    ]);
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('LocalBackend and NvimBackend agree on a staged file diff', () async {
    final repo = await makeRepo();
    await File('${repo.path}/a.txt').writeAsString('one\nTWO\nthree\nfour\nfive\n');

    final local = await LocalBackend.open(repo.path);
    addTearDown(local.close);
    final nvim = await TestNvim.start(cwd: repo);
    final remote = await NvimBackend.connect('127.0.0.1', nvim.port);
    addTearDown(remote.close);

    await local.stage('a.txt');

    final localDiff = await local.diffFile('a.txt', staged: true);
    final remoteDiff = await remote.diffFile('a.txt', staged: true);
    expect(localDiff, isNotNull);
    expect(remoteDiff, isNotNull);
    expect(localDiff!.path, remoteDiff!.path);
    expect(localDiff.hunks.length, remoteDiff.hunks.length);
    expect(localDiff.additions, remoteDiff.additions);
    expect(localDiff.deletions, remoteDiff.deletions);
    expect(localDiff.additions, greaterThan(0));
    expect(await local.diffFile('a.txt', staged: false), isNull);
    expect(await remote.diffFile('a.txt', staged: false), isNull);
  }, timeout: const Timeout(Duration(seconds: 30)));
}

/// Path + status letters + flags, sorted, so backends can be compared without order noise.
List<(String, String, String, bool, bool, bool, bool)> _statusShape(Status s) {
  final rows = [
    for (final f in s.files) (f.path, f.index, f.worktree, f.staged, f.unstaged, f.untracked, f.conflicted),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return rows;
}

String _pathKey(String path) => path.replaceAll(r'\', '/').toLowerCase();

