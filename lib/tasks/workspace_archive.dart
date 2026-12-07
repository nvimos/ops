part of 'workspace.dart';

/// Archive a change via openspec CLI or the in-app fallback.
mixin WorkspaceArchive on Workspace {
  @override
  Future<String?> archive(Change c, {DateTime? now}) async {
    final b = session.backend;
    if (b == null) return 'not connected';
    final version = await b.cli('openspec', ['--version']);
    if (version.code == 0) {
      final r = await b.cli('openspec', ['archive', c.id, '--yes']);
      await load();
      return r.code == 0 ? null : (r.stderr.isEmpty ? r.stdout : r.stderr).trim();
    }
    return _archiveWithoutCli(c, now ?? DateTime.now());
  }

  /// The fallback when `openspec` is missing. Done is never the first write: the specs are merged
  /// and the folder moved before the task or the proposal status changes. A failed spec write or a
  /// failed move puts the original spec bytes back through the same backend (a spec that did not
  /// exist is removed) and leaves the task and the change folder as they were. The proposal lives
  /// in the change folder, so its Status line is written after the move, at the archived path.
  Future<String?> _archiveWithoutCli(Change c, DateTime date) async {
    final b = session.backend;
    if (b == null) return 'not connected';

    final byCap = <String, List<Delta>>{};
    for (final d in c.deltas) {
      byCap.putIfAbsent(d.capability, () => []).add(d);
    }
    final merges = <({String path, List<String>? old, List<String> merged})>[];
    for (final e in byCap.entries) {
      final path = 'openspec/specs/${e.key}/spec.md';
      final old = _files[path];
      merges.add((path: path, old: old, merged: mergeDeltas(old, e.key, c.id, e.value)));
    }

    final dest = archiveDir(c, date);
    // An existing destination is an error, not an overwrite, and nothing is written yet.
    if (await b.pathExists(dest)) {
      return 'nvimos: move failed: $dest already exists';
    }

    // Original bytes, not the lines setLines would write back: a restore must not re-serialize.
    final snaps = <({String path, List<int>? bytes})>[];
    for (final m in merges) {
      snaps.add((path: m.path, bytes: await b.readBytes(m.path)));
    }

    Future<void> restore(int count) async {
      for (final s in snaps.take(count)) {
        if (s.bytes == null) {
          await b.deleteFile(s.path);
        } else {
          await b.writeBytes(s.path, s.bytes!);
        }
      }
    }

    for (var i = 0; i < merges.length; i++) {
      final m = merges[i];
      final old = m.old;
      final err = await session.run(
        (b) => old == null
            ? b.create(m.path, m.merged)
            : b.setLines(m.path, [LineEdit(0, old.length, m.merged, expect: old)]),
      );
      if (err != null) {
        await restore(i + 1);
        await load();
        return err;
      }
    }

    final moveErr = await session.run((b) => b.move(c.dir, dest));
    if (moveErr != null) {
      await restore(snaps.length);
      await load();
      return moveErr;
    }

    // The move has succeeded, so a failure here cannot leave a Done change in the active folder.
    final doneErr = await _markArchivedDone(c, dest);
    await load();
    return doneErr;
  }

  /// Task status, the archived proposal's Status line, and index.tsv. The proposal path is [dest],
  /// not the active folder the change was loaded from.
  Future<String?> _markArchivedDone(Change c, String dest) async {
    final t = taskFor(c);
    if (t != null && t.status != 'Done') {
      final err = await edit(t.path, [taskStatusEdit(t, 'Done')]);
      if (err != null) return err;
      final pe = await _writeProposalDone(c, dest);
      if (pe != null) return pe;
      final index = _files['index.tsv'];
      final ie = index == null ? null : indexStatusEdit(index, t.id, 'Done');
      return ie == null ? null : edit('index.tsv', [ie]);
    }
    if (c.status != 'Done') return _writeProposalDone(c, dest);
    return null;
  }

  Future<String?> _writeProposalDone(Change c, String dest) async {
    if (c.proposal == null) return null;
    final e = changeStatusEdit(c, 'Done');
    if (e == null) return null;
    final name = c.proposal!.path.split('/').last;
    return session.run((b) => b.setLines('$dest/$name', [e]));
  }
}