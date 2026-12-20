@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/git_command.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/local/repo.dart';
import 'package:nvimos_poc/local/system.dart';

import 'support/fake_system.dart';
import 'support/local_temp_repo.dart';

void main() {
  group('GitCommand', () {
    test('every call carries the config flags and never prompts', () async {
      final runner = FakeRunner();
      await GitCommand(runner).run(['status', '-z'], cwd: 'C:/repo');
      final call = runner.calls.single;
      expect(
        call.line,
        allOf(
          contains('-c core.fsmonitor=false'),
          contains('-c core.pager=cat'),
          contains('-c core.editor=false'),
          contains('-c sequence.editor=false'),
          endsWith(' status -z'),
        ),
      );
      expect(call.environment, containsPair('GIT_TERMINAL_PROMPT', '0'));
    });

    test('a write that finds the index locked is run again; a lock that stays is reported', () async {
      const locked = ProcessOutput(128, stderr: "fatal: Unable to create 'C:/repo/.git/index.lock': File exists.\n");
      var held = 2;
      final runner = FakeRunner((call) => call.git.first == 'add' && held-- > 0 ? locked : const ProcessOutput(0));
      int adds() => runner.calls.where((c) => c.git.first == 'add').length;
      expect((await GitCommand(runner).run(['add', '--', 'a'], cwd: 'C:/repo')).ok, isTrue);
      expect(adds(), 3);

      runner.calls.clear();
      held = 1000;
      expect((await GitCommand(runner).run(['add', '--', 'a'], cwd: 'C:/repo')).stderr, locked.stderr);
      expect(adds(), GitCommand.lockWaits.length + 1);
    });

    test('patch commands get --no-ext-diff and --no-textconv after the subcommand', () {
      final git = GitCommand(FakeRunner());
      for (final command in ['diff', 'show', 'log']) {
        final args = RunCall('git', git.build(['-c', 'core.quotepath=false', command, '--', 'show'])).git;
        expect(args, [command, '--no-ext-diff', '--no-textconv', '--', 'show']);
      }
      expect(git.build(['add', '--', 'diff']), isNot(contains('--no-textconv')));
    });

    test('the repository cannot name the editor', () async {
      final temp = await TempRepo.make();
      await temp.git(['config', 'core.editor', 'from-the-repository']);
      final answer = await GitCommand().userEditor(cwd: temp.path);
      expect(answer.stdout, isNot(contains('from-the-repository')));
    });

    test('opening, status and diffs run no program the repository names', () async {
      final temp = await TempRepo.make();
      final marker = '${temp.path}/.git/marker';
      await temp.write('a.txt', 'a\n');
      await temp.write('.gitattributes', '*.txt diff=evil\n');
      await temp.git(['add', '.']);
      await temp.git(['commit', '-qm', 'add a']);
      await temp.write('a.txt', 'b\n');
      for (final key in ['core.fsmonitor', 'core.pager', 'core.editor', 'diff.external', 'diff.evil.textconv']) {
        await temp.git(['config', key, 'echo $key >> "$marker"; cat']);
      }

      final backend = await LocalBackend.open(temp.path);
      addTearDown(backend.close);
      expect((await backend.status()).files.single.path, 'a.txt');
      expect((await backend.diffFile('a.txt', staged: false))!.hunks, isNotEmpty);
      await backend.commitInfo('HEAD');
      await backend.log('', 'HEAD');
      expect((await Repo.open(temp.path)).path, isNotEmpty);

      expect(File(marker).existsSync() ? File(marker).readAsStringSync() : '', isEmpty);
    });
  });
}
