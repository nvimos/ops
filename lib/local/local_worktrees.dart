import '../backend/models.dart';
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

  /// `git worktree list --porcelain`: a block per worktree (`worktree <path>`, `HEAD <sha>`,
  /// `branch refs/heads/<name>` or `detached`), the main checkout first.
  @override
  Future<List<Worktree>> worktrees() async {
    final main = _sameFolder(root);
    final out = <Worktree>[];
    String? path, head, branch;
    void flush() {
      if (path != null) {
        out.add(Worktree(path: path!, branch: branch, head: (head ?? '').length > 7 ? head!.substring(0, 7) : head ?? '', isMain: _sameFolder(path!) == main));
      }
      path = head = branch = null;
    }

    for (final line in (await _worktreeGit(['worktree', 'list', '--porcelain'])).split('\n')) {
      final l = line.trimRight();
      if (l.isEmpty) {
        flush();
      } else if (l.startsWith('worktree ')) {
        flush();
        path = l.substring(9);
      } else if (l.startsWith('HEAD ')) {
        head = l.substring(5);
      } else if (l.startsWith('branch refs/heads/')) {
        branch = l.substring(18);
      }
    }
    flush();
    out.sort((a, b) => a.isMain == b.isMain ? 0 : (a.isMain ? -1 : 1));
    return out;
  }

  Future<String> _linked(String path) async {
    for (final w in await worktrees()) {
      if (!w.isMain && _sameFolder(w.path) == _sameFolder(path)) return w.path;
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
