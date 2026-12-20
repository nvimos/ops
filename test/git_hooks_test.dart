@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/git_command.dart';
import 'package:nvimos_poc/local/git_repo.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';

import 'support/fake_system.dart';
import 'support/local_temp_repo.dart';
import 'support/temp_dirs.dart';

const _names = [
  'pre-commit',
  'commit-msg',
  'prepare-commit-msg',
  'post-commit',
  'pre-merge-commit',
  'post-merge',
  'pre-rebase',
  'post-checkout',
  'reference-transaction',
  'post-index-change',
];

/// A repository whose every hook appends its name to a marker file and fails.
Future<(TempRepo, File)> _hooked() async {
  final temp = await TempRepo.make();
  final marker = File('${temp.path}/.git/marker');
  for (final name in _names) {
    await temp.write('.git/hooks/$name', '#!/bin/sh\necho $name >> "${marker.path}"\nexit 1\n');
    if (!Platform.isWindows) await Process.run('chmod', ['+x', '${temp.path}/.git/hooks/$name']);
  }
  return (temp, marker);
}

void main() {
  test('commit gets --no-verify, every call an empty hooks folder', () async {
    final runner = FakeRunner();
    final git = GitCommand(runner);
    await git.run(['commit', '-q', '-F', '-'], cwd: 'C:/repo');
    final commit = runner.calls.firstWhere((c) => c.git.first == 'commit');
    expect(commit.git, ['commit', '--no-verify', '-q', '-F', '-']);
    expect(commit.line, contains('-c core.hooksPath=${GitCommand.hooksDir}'));
    expect(Directory(GitCommand.hooksDir).listSync(), isEmpty);
  });

  test('a hooks folder with something in it refuses the write', () async {
    final stray = File('${GitCommand.hooksDir}/pre-commit')..createSync(recursive: true);
    addTearDown(() => stray.deleteSync());
    final runner = FakeRunner();
    await expectLater(
      GitCommand(runner).run(['commit']),
      throwsA(isA<GitException>().having((e) => e.message, 'message', contains(GitCommand.hooksDir))),
    );
    expect(runner.calls, isEmpty);
  });

  test('stage, commit, checkout, merge and rebase run no hook, and say so once', () async {
    final (temp, marker) = await _hooked();
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);
    backend.mergeTemp = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_merge_')).path;
    final notices = <Map<String, Object?>>[];
    final sub = backend.events.where((e) => e.domain == 'notice').listen((e) => notices.add(e.data));
    addTearDown(sub.cancel);
    Future<void> commit(String file) async {
      await temp.write(file, '$file\n');
      await backend.stage(file);
      await backend.commit('add $file');
    }

    await temp.git(['-c', 'core.hooksPath=none', 'branch', 'other']);
    await commit('a.txt');
    await backend.checkout('other');
    await commit('b.txt');
    await backend.rebase('main', 'other');
    await backend.checkout('main');
    await backend.merge('main', 'other');
    await temp.write('c.txt', 'c\n');
    final started = await backend.mergeStart('main', 'other').then<Object?>((s) => s, onError: (Object e) => e);

    expect(started, isNotNull);
    expect(marker.existsSync() ? marker.readAsStringSync() : '', isEmpty);
    await pumpEventQueue();
    expect(notices, hasLength(1));
    expect(
      notices.single['message'],
      allOf(contains('does not run git hooks'), contains('pre-commit'), contains('in Neovim or a terminal')),
    );
    expect('${notices.single['detail']}', contains('hooks'));
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('a repository without hooks gets no notice, samples are not hooks', () async {
    final temp = await TempRepo.make();
    await temp.write('.git/hooks/pre-commit.sample', '#!/bin/sh\n');
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);
    final notices = <Object>[];
    final sub = backend.events.where((e) => e.domain == 'notice').listen(notices.add);
    addTearDown(sub.cancel);
    await temp.write('a.txt', 'a\n');
    await backend.stage('a.txt');
    await backend.commit('add a');
    await pumpEventQueue();
    expect(notices, isEmpty);
  });

  test('the session shows the notice, not as a failure', () async {
    final (temp, _) = await _hooked();
    Prefs.baseOverride = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_prefs_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    final session = Session();
    addTearDown(session.dispose);
    addTearDown(session.disconnect);
    await session.openFolder(temp.path);
    await temp.write('a.txt', 'a\n');
    expect(await session.run((b) => b.stage('a.txt')), isNull);
    expect(await session.run((b) => b.commit('add a')), isNull);
    await pumpEventQueue();
    expect(session.notices.current?.message, contains('does not run git hooks'));
    expect(session.notices.current?.failure, isFalse);
  });
}
