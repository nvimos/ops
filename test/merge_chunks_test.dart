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

  // The failing inputs of DeepSeek's grade of the merge view trials (2026-12-10).
  test('combine keeps each side\'s block together, ours first, and shared starts once', () {
    MergeChunk c(List<String> b, List<String> o, List<String> t) => MergeChunk(ChunkKind.conflict, b, o, t);
    // backup script: main changes the source, adds a log line and changes the target; feature the target
    expect(combineLines(c(['src=~/docs', 'rsync /mnt/old'], ['src=~/work', 'echo start', 'rsync /mnt/nas'], ['src=~/docs', 'rsync /mnt/usb'])),
        ['src=~/work', 'echo start', 'rsync /mnt/nas', 'rsync /mnt/usb']);
    // todo app: both replace one item with two of their own
    expect(combineLines(c(['call bank'], ['pay rent', 'pay tax'], ['walk dog', 'water plants'])),
        ['pay rent', 'pay tax', 'walk dog', 'water plants']);
    // bakery site: both add a key after "name", so both add the same comma
    expect(combineLines(c(['"name": "bakery"'], ['"name": "bakery",', '"version": "1.0.0"'], ['"name": "bakery",', '"private": true'])),
        ['"name": "bakery",', '"version": "1.0.0"', '"private": true']);
    // todo app: main deletes "call bank", feature adds two items before it
    expect(combineLines(c(['call bank'], [], ['walk dog', 'water plants', 'call bank'])), ['walk dog', 'water plants']);
  });

  test('a missing side has no say in the final newline or the line ending', () {
    expect(endsWithNewline('build/\n.env', 'build/\n.env', ''), isFalse);
    expect(lineEnding('Mon-Fri 8-16\r\nSat 10-14\r\n', 'Mon-Fri 8-16\r\nSat 10-14\r\nSun closed\r\n', ''), '\r\n');
    expect(lineEnding('Sat 10-14\nSun closed\n', 'Sat 10-14\r\nSun closed\r\n', 'Sat 9-15\nSun closed\n'), '\r\n');
    expect(endsWithNewline('milk\n', 'milk\neggs', 'milk\nbread\n'), isFalse);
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
