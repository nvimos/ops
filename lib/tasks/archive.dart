import 'markdown.dart';
import 'model.dart';
import 'parse.dart';

/// A living spec file split into the part before the requirements, the requirement blocks, and
/// the part after the Requirements section. What stands between two requirements and is neither (a
/// `### Notes`) is kept after the block it follows.
class _SpecParts {
  _SpecParts(this.head, this.blocks, this.tail);
  final List<String> head;
  final List<(String, List<String>)> blocks; // name, lines (without trailing blank lines)
  final Map<int, List<String>> between = {}; // block index -> the other lines after it
  final List<String> tail;

  /// Take block [i] out; what stood after it moves to the block before, or to the head.
  void remove(int i) {
    blocks.removeAt(i);
    final kept = between.remove(i);
    for (var j = i + 1; j <= blocks.length; j++) {
      final moved = between.remove(j);
      if (moved != null) between[j - 1] = moved;
    }
    if (kept == null) return;
    if (i == 0) {
      head.addAll(['', ...kept]);
    } else {
      between[i - 1] = [...?between[i - 1], ...kept];
    }
  }

  List<String> join() {
    final out = [...head];
    while (out.isNotEmpty && out.last.trim().isEmpty) {
      out.removeLast();
    }
    for (var i = 0; i < blocks.length; i++) {
      out
        ..add('')
        ..addAll(blocks[i].$2);
      final other = between[i];
      if (other != null) {
        out
          ..add('')
          ..addAll(other);
      }
    }
    if (tail.isNotEmpty) {
      out.add('');
      out.addAll(tail);
    }
    return _trimBlank(out);
  }
}

List<String> _trimBlank(List<String> lines) {
  final out = [...lines];
  while (out.isNotEmpty && out.last.trim().isEmpty) {
    out.removeLast();
  }
  return out;
}

_SpecParts _split(List<String> lines) {
  final sections = parseSections(lines);
  final req = findSection(sections, (t) => t == 'requirements', level: 2);
  if (req == null) {
    return _SpecParts([..._trimBlank(lines), '', '## Requirements'], [], []);
  }
  final reqs = parseRequirements(lines, req.start + 1, req.end);
  final firstReq = reqs.isEmpty ? req.end : reqs.first.$1.start;
  final parts = _SpecParts(lines.sublist(0, firstReq), [
    for (final (r, raw) in reqs) (r.name, _trimBlank(raw)),
  ], lines.sublist(req.end));
  for (var i = 0; i < reqs.length; i++) {
    final next = i + 1 < reqs.length ? reqs[i + 1].$1.start : req.end;
    final other = _trimBlank(lines.sublist(reqs[i].$1.end, next));
    if (other.isNotEmpty) parts.between[i] = other;
  }
  return parts;
}

/// A new living spec for a capability.
List<String> newSpec(String capability, String changeId) => [
  '# $capability Specification',
  '',
  '## Purpose',
  '',
  'Created by archiving $changeId; describe the purpose.',
  '',
  '## Requirements',
];

/// Merge a change's deltas for one capability into its spec (or a new one): ADDED appends (or
/// replaces a requirement of the same name), MODIFIED replaces, REMOVED deletes. RENAMED is left
/// to the CLI.
List<String> mergeDeltas(List<String>? spec, String capability, String changeId, List<Delta> deltas) {
  final parts = _split(spec ?? newSpec(capability, changeId));
  int find(String name) => parts.blocks.indexWhere((b) => b.$1.toLowerCase() == name.toLowerCase());
  for (final d in deltas) {
    final i = find(d.requirement.name);
    switch (d.op) {
      case DeltaOp.added || DeltaOp.modified:
        final block = (d.requirement.name, _trimBlank(d.lines));
        if (i >= 0) {
          parts.blocks[i] = block;
        } else {
          parts.blocks.add(block);
        }
      case DeltaOp.removed:
        if (i >= 0) parts.remove(i);
      case DeltaOp.renamed:
        break;
    }
  }
  return parts.join();
}

/// Where an archived change goes: `openspec/changes/archive/<yyyy-mm-dd>-<id>`.
String archiveDir(Change c, DateTime date) =>
    'openspec/changes/archive/${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}-${c.id}';
