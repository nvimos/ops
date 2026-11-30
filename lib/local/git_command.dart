import 'dart:convert';
import 'dart:io';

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

  /// Run git with [args] in [cwd]; output is UTF-8. The exit code is the caller's to judge.
  Future<ProcessOutput> run(List<String> args, {String? cwd, String? stdin}) =>
      runner.run('git', build(args), cwd: cwd, stdin: stdin, encoding: utf8, environment: environment);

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
