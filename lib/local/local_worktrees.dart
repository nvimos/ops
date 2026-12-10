import '../backend/repo_backend.dart';
import 'git_repo.dart';
import 'repo.dart';

/// The calls of [RepoBackend] about linked worktrees, for the local backend (git itself).
mixin LocalWorktreeCalls implements RepoBackend {
  String get root;
  Repo get repo;

  Future<String> _worktreeGit(List<String> args) async {
    final r = await repo.git.run(args, cwd: root);
    if (r.exitCode != 0) {
      throw GitException('git ${args.first} failed (exit ${r.exitCode}):\n${r.stderr}', detail: 'command: git ${args.join(' ')}\ncwd: $root');
    }
    return r.stdout;
  }

  @override
  Future<Map<String, String>> worktrees() async {
    final main = _sameFolder(root);
    final out = <String, String>{};
    String? path;
    for (final line in (await _worktreeGit(['worktree', 'list', '--porcelain'])).split('\n')) {
      final l = line.trimRight();
      if (l.startsWith('worktree ')) path = l.substring(9);
      if (l.startsWith('branch refs/heads/') && path != null && _sameFolder(path) != main) out[l.substring(18)] = path;
    }
    return out;
  }

  Future<String> _linked(String path) async {
    for (final w in (await worktrees()).values) {
      if (_sameFolder(w) == _sameFolder(path)) return w;
    }
    throw GitException('$path is not a linked worktree of this repository');
  }

  @override
  Future<List<String>> worktreeChanges(String path) async {
    final folder = await _linked(path);
    final out = await _worktreeGit(['-C', folder, 'status', '--porcelain', '--untracked-files=all']);
    return [for (final l in out.split('\n')) if (l.trim().isNotEmpty) l.trimRight()];
  }

  @override
  Future<void> detachWorktree(String path) async {
    await _worktreeGit(['-C', await _linked(path), 'checkout', '--detach']);
  }

  /// A folder as git and this app spell it differ (slashes, case on Windows): compared alike.
  static String _sameFolder(String p) => p.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '').toLowerCase();
}
