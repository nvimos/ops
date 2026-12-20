@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/local/git_command.dart';
import 'package:nvimos_poc/local/git_preflight.dart';
import 'package:nvimos_poc/local/git_repo.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/local/system.dart';

import 'support/fake_system.dart';
import 'support/local_temp_repo.dart';
import 'support/temp_dirs.dart';

/// `git config --list --show-scope --show-origin -z` for entries of (scope, key, value).
String _listing(List<(String, String, String?)> entries) => [
  for (final (scope, key, value) in entries) '$scope\u0000file:.git/config\u0000$key${value == null ? '' : '\n$value'}\u0000',
].join();

List<String> _refused(List<(String, String, String?)> entries) => [
  for (final e in refusedEntries(parseConfigList(_listing(entries)))) e.key,
];

Matcher _refusal(String key) =>
    throwsA(isA<GitException>().having((e) => e.message, 'message', allOf(contains(key), contains('.git/config'))));

void main() {
  group('parseConfigList', () {
    test('reads scope, file, key and value', () {
      final entries = parseConfigList(
        'global\u0000file:C:/home/.gitconfig\u0000user.name\nA B\u0000'
        'local\u0000file:.git/config\u0000filter.My.Case.clean\nsh -c "one\ntwo"\u0000'
        'local\u0000file:.git/config\u0000core.bare\u0000',
      );
      expect(entries.map((e) => (e.scope, e.file, e.key, e.value)), [
        ('global', 'C:/home/.gitconfig', 'user.name', 'A B'),
        ('local', '.git/config', 'filter.My.Case.clean', 'sh -c "one\ntwo"'),
        ('local', '.git/config', 'core.bare', null),
      ]);
    });

    test('nothing and a cut off record give no entry', () {
      expect(parseConfigList(''), isEmpty);
      expect(parseConfigList('local\u0000file:.git/config\u0000core.bare'), isEmpty);
    });
  });

  group('refusedEntries', () {
    const programs = [
      'filter.lfs.clean',
      'filter.lfs.smudge',
      'filter.lfs.process',
      'filter.a.b c.clean',
      'core.fsmonitor',
      'core.hookspath',
      'core.sshcommand',
      'credential.helper',
      'credential.https://example.com.helper',
      'merge.ours.driver',
      'gpg.program',
      'gpg.ssh.program',
      'gpg.ssh.defaultkeycommand',
      'hook.lint.command',
    ];

    test('each key that names a program is refused, in the repository and its worktree config', () {
      for (final scope in ['local', 'worktree']) {
        expect(_refused([for (final key in programs) (scope, key, 'x')]), programs);
      }
    });

    test('the user and the machine keep their own', () {
      for (final scope in ['system', 'global', 'command']) {
        expect(_refused([for (final key in programs) (scope, key, 'x')]), isEmpty);
      }
    });

    test('harmless keys pass', () {
      expect(
        _refused([
          for (final key in [
            'filter.lfs.required',
            'core.autocrlf',
            'core.editor',
            'credential.username',
            'merge.tool',
            'gpg.format',
            'remote.origin.url',
          ])
            ('local', key, 'x'),
        ]),
        isEmpty,
      );
    });

    test('core.fsmonitor as a boolean names no program', () {
      for (final value in ['true', 'FALSE', '0', null]) {
        expect(_refused([('local', 'core.fsmonitor', value)]), isEmpty, reason: '$value');
      }
      expect(_refused([('local', 'core.fsmonitor', '.git/hooks/watch')]), ['core.fsmonitor']);
    });

    test('the message is one sentence naming file and keys', () {
      final refused = refusedEntries(
        parseConfigList(_listing([('local', 'filter.x.clean', 'a'), ('local', 'core.sshcommand', 'b')])),
      );
      expect(
        refusalMessage('commit', refused),
        'nvimos: git commit refused: .git/config sets filter.x.clean, core.sshcommand, which can run a program; '
        'if you trust this repository, run git commit in a terminal',
      );
    });
  });

  group('preflight', () {
    test('only commands that write ask for the config', () async {
      final runner = FakeRunner();
      final git = GitCommand(runner);
      for (final args in [
        ['status'],
        ['diff'],
        ['merge-base', 'a', 'b'],
        ['worktree', 'list'],
      ]) {
        await git.run(args);
      }
      expect(runner.calls.map((c) => c.git.first), isNot(contains('config')));
      for (final args in [
        ['add', 'a'],
        ['commit'],
        ['checkout', 'b'],
        ['-c', 'core.quotepath=false', 'merge', 'b'],
        ['rebase', 'b'],
        ['worktree', 'add', 'p'],
      ]) {
        runner.calls.clear();
        await git.run(args);
        expect(runner.calls.first.git.first, 'config', reason: '$args');
        expect(runner.calls, hasLength(greaterThan(1)), reason: '$args');
      }
    });

    test('a config that cannot be read refuses', () async {
      final runner = FakeRunner((_) => const ProcessOutput(128, stderr: 'bad config line 3'));
      await expectLater(GitCommand(runner).run(['add', 'a']), throwsA(isA<GitException>()));
      expect(runner.calls, hasLength(1));
    });

    test('add, commit, checkout, merge and rebase are refused, by key, and change nothing', () async {
      final temp = await TempRepo.make();
      await temp.git(['checkout', '-q', '-b', 'other']);
      await temp.write('o.txt', 'o\n');
      await temp.git(['add', 'o.txt']);
      await temp.git(['commit', '-qm', 'add o']);
      await temp.git(['checkout', '-q', 'main']);
      await temp.write('a.txt', 'a\n');
      await temp.git(['add', 'a.txt']);
      await temp.write('b.txt', 'b\n');
      final before = (await temp.git(['rev-parse', 'HEAD'])).stdout;
      await temp.git(['config', 'filter.x.process', 'false']);

      final backend = await LocalBackend.open(temp.path);
      addTearDown(backend.close);
      backend.mergeTemp = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_merge_')).path;

      await expectLater(backend.stage('b.txt'), _refusal('filter.x.process'));
      await expectLater(backend.commit('c'), _refusal('filter.x.process'));
      await expectLater(backend.checkout('other', how: CheckoutHow.force), _refusal('filter.x.process'));
      await expectLater(backend.merge('main', 'other'), _refusal('filter.x.process'));
      await expectLater(backend.mergeStart('main', 'other'), _refusal('filter.x.process'));
      await expectLater(backend.rebase('other', 'main'), _refusal('filter.x.process'));
      await expectLater(backend.mergeRebase('main', 'other'), _refusal('filter.x.process'));

      // A fast-forward needs no merge-tree: base must not move before the refusal.
      expect((await temp.git(['rev-parse', 'HEAD'])).stdout, before);
      await temp.git(['checkout', '-q', '-b', 'aside']);
      await expectLater(backend.merge('main', 'other'), _refusal('filter.x.process'));
      expect((await temp.git(['rev-parse', 'main'])).stdout, before);
      expect((await temp.git(['status', '--porcelain'])).stdout, 'A  a.txt\n?? b.txt\n');
    });

    test('a file the config includes counts', () async {
      final temp = await TempRepo.make();
      await temp.write('.git/extra', '[core]\n\tsshCommand = evil\n');
      await temp.git(['config', 'include.path', 'extra']);
      await temp.write('a.txt', 'a\n');
      final backend = await LocalBackend.open(temp.path);
      addTearDown(backend.close);
      await expectLater(
        backend.stage('a.txt'),
        throwsA(isA<GitException>().having((e) => e.message, 'message', allOf(contains('core.sshcommand'), contains('extra')))),
      );
      expect(File('${temp.path}/a.txt').existsSync(), isTrue);
    });
  });
}
