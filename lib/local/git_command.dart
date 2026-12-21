import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'git_preflight.dart';
import 'git_repo.dart';
import 'paths.dart';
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

  /// What goes in right after a subcommand.
  static const _addedFlags = {
    'diff': noExecFlags,
    'show': noExecFlags,
    'log': noExecFlags,
    'commit': ['--no-verify'],
  };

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

  /// The folder `core.hooksPath` points at. It stays empty, so git finds no hook: not the
  /// repository's, and not the user's global ones.
  static final hooksDir = '${Directory.systemTemp.path}/nvimos-ops/no-hooks'.replaceAll(r'\', '/');

  /// The full argument list git is started with for [args]. [hooks] true leaves `core.hooksPath` as
  /// configured; only the question where the hooks are uses it.
  List<String> build(List<String> args, {bool hooks = false}) {
    final at = subcommandIndex(args);
    final added = at < 0 ? const <String>[] : _addedFlags[args[at]] ?? const <String>[];
    return [
      for (final setting in [...config, if (!hooks) 'core.hooksPath=$hooksDir']) ...['-c', setting],
      if (added.isEmpty) ...args else ...[...args.take(at + 1), ...added, ...args.skip(at + 1)],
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
    if (!writes(args)) return _start(args, cwd: cwd, stdin: stdin);
    final command = args[subcommandIndex(args)];
    await preflight(command == 'merge-tree' ? 'merge' : command, cwd);
    var result = await _start(args, cwd: cwd, stdin: stdin);
    // Another git holds the index for a moment (a `git diff` refreshing it, an editor's plugin):
    // this one gave up before changing anything, so it is run again. A lock that stays is reported.
    for (final wait in lockWaits) {
      if (result.ok || !_indexLocked.hasMatch(result.stderr)) break;
      await Future<void>.delayed(wait);
      result = await _start(args, cwd: cwd, stdin: stdin);
    }
    return result;
  }

  /// The pauses before a write that found the index locked is tried again: 1.5 s in all.
  static const lockWaits = [
    Duration(milliseconds: 50),
    Duration(milliseconds: 100),
    Duration(milliseconds: 200),
    Duration(milliseconds: 400),
    Duration(milliseconds: 800),
  ];

  static final _indexLocked = RegExp(r"Unable to create '[^\n]*index\.lock': File exists");

  Future<ProcessOutput> _start(List<String> args, {String? cwd, String? stdin}) => runner.run(
    'git',
    build(args),
    cwd: cwd,
    stdin: stdin,
    encoding: utf8,
    environment: {...environment, if (takesFileNames(args)) 'GIT_LITERAL_PATHSPECS': '1'},
  );

  /// The subcommands whose paths after `--` are the names of files. Git reads them as patterns:
  /// `report[1].txt` also means `report1.txt`, and a restore of the one took the other along.
  /// `log` (History's path field) and `ls-files` (`:(glob)`) are left with their patterns;
  /// `check-ignore` refuses the setting.
  static const _fileNameCommands = {'add', 'rm', 'restore', 'reset', 'checkout', 'stash', 'diff', 'status'};

  static bool takesFileNames(List<String> args) {
    final at = subcommandIndex(args);
    return at >= 0 && _fileNameCommands.contains(args[at]) && args.skip(at).contains('--');
  }

  // Every scope with its file, included files too; `--local` alone would not follow an include.
  static const _list = ['config', '--list', '--show-scope', '--show-origin', '--includes', '-z'];

  /// Refuse [command] on the repository at [cwd] when its configuration names a program. [run] does
  /// this for each command that writes; an operation of several steps asks before its first one, so
  /// it is not left half done (an `update-ref` runs no filter and is not checked by itself).
  Future<void> preflight(String command, String? cwd) async {
    _keepHooksDirEmpty();
    final listed = await _start(_list, cwd: cwd);
    if (!listed.ok) {
      throw GitException('nvimos: git $command refused: the git configuration cannot be read:\n${listed.stderr}');
    }
    final refused = refusedEntries(parseConfigList(listed.stdout));
    if (refused.isNotEmpty) throw GitException(refusalMessage(command, refused), detail: 'cwd: $cwd');
    if (_hookCommands.contains(command)) await _reportHooks(cwd);
  }

  /// What a fetch adds to [environment]: no credential manager window either.
  static const fetchEnvironment = {...environment, 'GCM_INTERACTIVE': 'never'};

  /// ssh never asks anything and gives up connecting after 10 s.
  static const batchSshOptions = '-o BatchMode=yes -o ConnectTimeout=10';

  /// The ssh a fetch runs: the user's own (`GIT_SSH_COMMAND`, else the last global or system
  /// `core.sshCommand`, which [entries] hold; a repository's own is refused before this) or `ssh`,
  /// with [batchSshOptions]. Passed as `GIT_SSH_COMMAND`, which beats any `core.sshCommand`. Null
  /// when only `GIT_SSH` is set: a program (plink) that may not take ssh's options (as the relay).
  static String? batchSsh(List<ConfigEntry> entries, {Map<String, String>? env}) {
    env ??= Platform.environment;
    final fromEnv = env['GIT_SSH_COMMAND']?.trim() ?? '';
    if (fromEnv.isEmpty && (env['GIT_SSH'] ?? '').isNotEmpty) return null;
    final own = entries.lastWhere((e) => e.key.toLowerCase() == 'core.sshcommand', orElse: () => const ConfigEntry('', '', '', null)).value?.trim() ?? '';
    final base = fromEnv.isNotEmpty ? fromEnv : own.isNotEmpty ? own : 'ssh';
    return '$base $batchSshOptions';
  }

  /// `git fetch --prune <remote>`, non-interactive and killed after [limit] (a [TimeoutException]).
  /// Not a [writes] command, so it is checked here: a repository whose own configuration sets what
  /// a fetch runs ([refusedFetchEntries]) throws a [GitException] naming the keys. ssh runs in batch
  /// mode, the user's own ssh command too ([batchSsh]). No hooks.
  Future<ProcessOutput> fetch(String remote, {String? cwd, Duration limit = const Duration(seconds: 30)}) async {
    final listed = await _start(_list, cwd: cwd);
    if (!listed.ok) {
      throw GitException('nvimos: git fetch refused: the git configuration cannot be read:\n${listed.stderr}');
    }
    final entries = parseConfigList(listed.stdout);
    final refused = refusedFetchEntries(entries, remote);
    if (refused.isNotEmpty) throw GitException(refusalMessage('fetch', refused), detail: 'cwd: $cwd');
    _keepHooksDirEmpty();
    final ssh = batchSsh(entries);
    return runner.run(
      'git',
      build(['fetch', '--prune', remote]),
      cwd: cwd,
      encoding: utf8,
      environment: {...fetchEnvironment, 'GIT_SSH_COMMAND': ?ssh},
      timeout: limit,
    );
  }

  void _keepHooksDirEmpty() {
    final dir = Directory(hooksDir)..createSync(recursive: true);
    if (dir.listSync().isEmpty) return;
    throw GitException('nvimos: git refused: $hooksDir must be empty, delete what is in it');
  }

  /// Told once per repository, before the first command that would have run one of its hooks:
  /// a line to show and the folder the hooks are in.
  void Function(String message, String detail)? onHooks;

  final _toldHooks = <String>{};

  static const _hookCommands = {'commit', 'checkout', 'switch', 'merge', 'rebase', 'worktree'};

  static const _hookNames = {
    'applypatch-msg', 'pre-applypatch', 'post-applypatch', 'pre-commit', 'pre-merge-commit', //
    'prepare-commit-msg', 'commit-msg', 'post-commit', 'pre-rebase', 'post-checkout', 'post-merge', //
    'pre-push', 'reference-transaction', 'post-rewrite', 'post-index-change', 'pre-auto-gc',
  };

  Future<void> _reportHooks(String? cwd) async {
    final tell = onHooks;
    if (tell == null) return;
    const where = ['rev-parse', '--git-path', 'hooks'];
    final found = await runner.run('git', build(where, hooks: true), cwd: cwd, encoding: utf8, environment: environment);
    if (!found.ok) return;
    // Relative to the working tree, unless git or a global core.hooksPath says otherwise.
    final path = found.stdout.trim();
    final dir = Directory(cwd == null || Directory(path).isAbsolute ? path : '$cwd/$path');
    if (!dir.existsSync()) return;
    final names = [
      for (final file in dir.listSync().whereType<File>())
        if (_hookNames.contains(file.uri.pathSegments.last)) file.uri.pathSegments.last,
    ]..sort();
    if (names.isEmpty || !_toldHooks.add(resolvedPathSync(dir.path).toLowerCase())) return;
    tell(
      'Ops does not run git hooks (${names.join(', ')}); to run them, commit in Neovim or a terminal',
      'hooks in ${dir.path}',
    );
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
