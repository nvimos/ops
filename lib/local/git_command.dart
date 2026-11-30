import 'dart:convert';
import 'dart:io';

import 'git_preflight.dart';
import 'git_repo.dart';
import 'system.dart';

/// Every git process of the app is built here, so no call site can forget the flags that keep a
/// repository's own configuration from running programs (see [config] and [noExecFlags]).
class GitCommand {
  GitCommand([this.runner = const SystemProcessRunner()]);

  final ProcessRunner runner;

  /// Set on every call; `-c` wins over the repository's configuration.
  static const config = [
    'core.fsmonitor=false',
    'core.pager=cat',
    'core.editor=false',
    'sequence.editor=false',
  ];

  /// Git never waits for a password on a terminal nobody sees.
  static const environment = {'GIT_TERMINAL_PROMPT': '0'};

  /// For the subcommands that print patches: no external diff program, no textconv driver.
  static const noExecFlags = ['--no-ext-diff', '--no-textconv'];

  static const _patchCommands = {'diff', 'show', 'log'};

  /// Where the subcommand is in [args], after git's own options (`-c x=y`, `--no-optional-locks`);
  /// -1 when there is none.
  static int subcommandIndex(List<String> args) {
    for (var i = 0; i < args.length; i++) {
      if (args[i] == '-c' || args[i] == '-C') {
        i++;
      } else if (!args[i].startsWith('-')) {
        return i;
      }
    }
    return -1;
  }

  /// The full argument list git is started with for [args].
  List<String> build(List<String> args) {
    final at = subcommandIndex(args);
    final patch = at >= 0 && _patchCommands.contains(args[at]);
    return [
      for (final setting in config) ...['-c', setting],
      if (patch) ...[...args.take(at + 1), ...noExecFlags, ...args.skip(at + 1)] else ...args,
    ];
  }

  /// The subcommands that write the index, the working tree or history, and with that run the
  /// filters and drivers a configuration names; `worktree add` too.
  static const _writeCommands = {
    'add', 'rm', 'commit', 'checkout', 'switch', 'restore', 'reset', 'apply', 'stash', //
    'merge', 'merge-tree', 'read-tree', 'rebase', 'cherry-pick',
  };

  static bool writes(List<String> args) {
    final at = subcommandIndex(args);
    if (at < 0) return false;
    if (args[at] == 'worktree') return at + 1 < args.length && args[at + 1] == 'add';
    return _writeCommands.contains(args[at]);
  }

  /// Run git with [args] in [cwd]; output is UTF-8. The exit code is the caller's to judge. A
  /// command that [writes] is first checked against the repository's configuration and throws a
  /// [GitException] naming the keys when one of them names a program (see [refusedEntries]).
  Future<ProcessOutput> run(List<String> args, {String? cwd, String? stdin}) async {
    if (writes(args)) {
      final command = args[subcommandIndex(args)];
      await preflight(command == 'merge-tree' ? 'merge' : command, cwd);
    }
    return _start(args, cwd: cwd, stdin: stdin);
  }

  Future<ProcessOutput> _start(List<String> args, {String? cwd, String? stdin}) =>
      runner.run('git', build(args), cwd: cwd, stdin: stdin, encoding: utf8, environment: environment);

  // Every scope with its file, included files too; `--local` alone would not follow an include.
  static const _list = ['config', '--list', '--show-scope', '--show-origin', '--includes', '-z'];

  /// Refuse [command] on the repository at [cwd] when its configuration names a program. [run] does
  /// this for each command that writes; an operation of several steps asks before its first one, so
  /// it is not left half done (an `update-ref` runs no filter and is not checked by itself).
  Future<void> preflight(String command, String? cwd) async {
    final listed = await _start(_list, cwd: cwd);
    if (!listed.ok) {
      throw GitException('nvimos: git $command refused: the git configuration cannot be read:\n${listed.stderr}');
    }
    final refused = refusedEntries(parseConfigList(listed.stdout));
    if (refused.isEmpty) return;
    throw GitException(refusalMessage(command, refused), detail: 'cwd: $cwd');
  }

  /// `git var GIT_EDITOR` as the user set it: no `core.editor` override, and `GIT_DIR` points at
  /// nothing, so a repository the app happens to run in cannot name the program.
  Future<ProcessOutput> userEditor({String? cwd}) => runner.run(
    'git',
    const ['var', 'GIT_EDITOR'],
    cwd: cwd,
    encoding: utf8,
    environment: {...environment, 'GIT_DIR': '${Directory.systemTemp.path}/nvimos-ops/no-repository'},
  );
}
