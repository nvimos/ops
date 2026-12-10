import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/backend/repo_backend.dart';
import 'package:nvimos_poc/state/merge_chunks.dart';
import 'package:nvimos_poc/state/merge_view.dart';

void main() {
  test('diff3 classifies one-side, same and conflicting changes', () {
    final kinds = diff3(['a', 'b', 'c', 'd', 'e'], ['a', 'B', 'c', 'd', 'e'], ['a', 'b', 'c', 'D', 'e']).map((c) => c.kind);
    expect(kinds, [ChunkKind.stable, ChunkKind.ours, ChunkKind.stable, ChunkKind.theirs, ChunkKind.stable]);
    expect(diff3(['a', 'b', 'c'], ['a', 'X', 'c'], ['a', 'Y', 'c'])[1].kind, ChunkKind.conflict);
  });

  test('both sides adding at the same place is a conflict, the same addition is not', () {
    expect(diff3(['a'], ['a', 'x'], ['a', 'y']).last.kind, ChunkKind.conflict);
    expect(diff3(['a'], ['a', 'x'], ['a', 'x']).last.kind, ChunkKind.same);
  });

  test('tier 1 takes the safe chunks, take both keeps both sides, undo reopens', () async {
    // ours changes b (safe: theirs left it) and d; theirs changes d too: one conflict. The unchanged
    // c keeps them apart (b and d side by side would be one conflict region, as in diff3).
    final backend = _Sides(const MergeSides(base: 'a\nb\nc\nd\n', ours: 'a\nB\nc\nd1\n', theirs: 'a\nb\nc\nd2\n', result: '<<<<<<< x\n'));
    final state = MergeViewState((action) async {
      await action(backend);
      return null;
    }, path: 'p', file: 'f', saveDelay: const Duration(days: 1));
    await state.load();
    expect(state.openCount, 1);
    expect(state.text, startsWith('a\nB\nc\n'));
    expect(state.text, contains('<<<<<<< ours'));
    state.takeBoth(state.results.indexWhere((r) => r.open));
    expect(state.openCount, 0);
    expect(state.text, 'a\nB\nc\nd1\nd2\n');
    state.undo();
    expect(state.openCount, 1);
    await state.save();
    expect(backend.written, contains('<<<<<<< ours'));
    state.dispose();
  });
}

/// Answers mergeSides and records mergeWrite.
class _Sides implements RepoBackend {
  _Sides(this.sides);

  final MergeSides sides;
  String? written;

  @override
  Future<MergeSides> mergeSides(String path, String file) async => sides;

  @override
  Future<void> mergeWrite(String path, String file, String text) async => written = text;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
