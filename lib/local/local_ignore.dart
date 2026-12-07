import 'dart:io';

import '../backend/models.dart';
import 'paths.dart';
import 'repo.dart';

/// Ignore-pane reads and edits for [LocalBackend].
class LocalIgnore {
  LocalIgnore(this.root, this.repo);

  final String root;
  final Repo repo;

  /// The absolute file a repo-relative ref names; the exclude target is resolved by git, so a
  /// worktree or submodule lands on the right `.git/info/exclude`.
  Future<String> pathOf(IgnoreFileRef file) async =>
      file.exclude ? repo.localExcludePath() : pathIn(root, file.path);

  Future<IgnoreSnapshot> loadPanes({IgnoreFileRef? selected}) async {
    const project = IgnoreFileRef.gitignore('.gitignore');
    final tracked = await repo.trackedGitignoreFiles();
    final projectExists = await File(pathIn(root, project.path)).exists();

    final others = <IgnoreFileRef>[
      for (final path in tracked)
        if (path != project.path) IgnoreFileRef.gitignore(path),
    ];
    if (selected != null &&
        !selected.exclude &&
        selected.path != project.path &&
        !others.contains(selected)) {
      others.add(selected);
    }
    others.sort((a, b) => a.path.compareTo(b.path));
    final files = <IgnoreFileRef>[if (projectExists) project, ...others];
    if (selected != null && !files.contains(selected)) files.add(selected);

    final chosen = selected ?? files.firstOrNull;
    final text = chosen == null ? null : await readFile(chosen);
    return IgnoreSnapshot(files: files, selected: chosen, text: text);
  }

  Future<List<IgnoreFileRef>> untrackedFiles() async {
    const project = IgnoreFileRef.gitignore('.gitignore');
    final paths = await repo.untrackedGitignoreFiles();
    return [
      for (final path in paths)
        if (path != project.path) IgnoreFileRef.gitignore(path),
    ];
  }

  Future<String> readFile(IgnoreFileRef file) async =>
      repo.readTextFile(await pathOf(file));

  Future<List<IgnoreAppend>> appendLines(IgnoreFileRef file, List<String> patterns) async =>
      repo.appendIgnoreLines(await pathOf(file), patterns);

  Future<bool> replaceLine(
    IgnoreFileRef file,
    int number,
    String expected,
    String? replacement,
  ) async => repo.replaceIgnoreLine(await pathOf(file), number, expected, replacement);

  Future<void> insertLine(IgnoreFileRef file, int number, String text) async =>
      repo.insertIgnoreLine(await pathOf(file), number, text);

  Future<void> createFile(IgnoreFileRef file) async =>
      repo.createIgnoreFile(await pathOf(file));
}
