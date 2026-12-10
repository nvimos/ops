import '../backend/models.dart';
import '../backend/repo_backend.dart';
import 'merge_beside.dart';

/// The calls of [RepoBackend] that [LocalMerge] answers, for the local backend.
mixin LocalMergeCalls implements RepoBackend {
  LocalMerge get merges;

  @override
  Future<MergeOutcome> merge(String base, String head, {MergeHow how = MergeHow.refuse}) => merges.merge(base, head, how);

  @override
  Future<MergeCheck> mergeCheck(String base, String head, [String? path]) => merges.check(base, head, path);

  /// No editor here, so no buffer is ever unsaved: nothing to show.
  @override
  Future<void> openBufferInTab(int buf) async {}

  @override
  Future<List<String>> mergePreflight(String base, String head) => merges.preflight(base, head);

  @override
  Future<MergeStart> mergeStart(String base, String head) => merges.start(base, head);

  @override
  Future<MergeWaiting?> mergeWaiting(String base, String head) => merges.waiting(base, head);

  @override
  Future<List<String>?> mergeWork(String path) => merges.work(path);

  @override
  Future<List<String>> mergeUnmerged(String path) => merges.unmerged(path);

  @override
  Future<List<ConflictHunk>> mergeHunks(String path, String file) async => merges.hunks(path, file);

  @override
  Future<void> mergePick(String path, String file, int index, String side) async => merges.pick(path, file, index, side);

  @override
  Future<void> mergeAdd(String path, String file) => merges.add(path, file);

  @override
  Future<MergeSides> mergeSides(String path, String file) => merges.sides(path, file);

  @override
  Future<void> mergeWrite(String path, String file, String text) async => merges.write(path, file, text);

  @override
  Future<MergeOutcome> mergeFinish(String base, String head, String path, {MergeHow how = MergeHow.refuse}) =>
      merges.finish(base, head, path, how);

  @override
  Future<String> mergeCommit(String base, String head, String path) => merges.commit(base, head, path);

  @override
  Future<MergeOutcome> mergeInto(String base, String head, String path, {MergeHow how = MergeHow.refuse}) =>
      merges.into(base, head, path, how);

  @override
  Future<String> mergeRebaseCommitted(String base, String head, String path) => merges.rebaseMerge(base, head, path);

  @override
  Future<BackStep> mergeBack(String base, String head, String path, BackWay way) => merges.back(base, head, path, way);

  @override
  Future<BackStep> mergeBackContinue(String base, String head, String path) => merges.backContinue(base, head, path);

  @override
  Future<void> mergeBackAbort(String head, String path) => merges.backAbort(head, path);

  @override
  Future<void> mergeAbort(String path) => merges.abort(path);

  @override
  Future<List<String>?> checkoutOverwrites(String ref) => merges.checkoutOverwrites(ref);

  @override
  Future<List<String>?> rebaseOverwrites(String base, String head) => merges.rebaseOverwrites(base, head);
}
