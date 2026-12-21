import 'dart:typed_data';

/// What a chunk of the three-way comparison is.
enum ChunkKind {
  /// All three agree.
  stable,

  /// Only ours changed it.
  ours,

  /// Only theirs changed it.
  theirs,

  /// Both changed it the same way.
  same,

  /// Both changed it differently: a conflict.
  conflict,
}

/// A suggestion for a conflict from a tier past the safe one: a structural merge (Mergiraf) or an
/// agent. [source] names it ("mergiraf", "agent"), [reason] says in a line why.
class ConflictSuggestion {
  const ConflictSuggestion({required this.lines, required this.source, this.reason = ''});

  final List<String> lines;
  final String source, reason;
}

/// One aligned piece of the three files.
class MergeChunk {
  MergeChunk(this.kind, this.base, this.ours, this.theirs);

  final ChunkKind kind;
  final List<String> base, ours, theirs;

  /// From tier 2 or 3, when one proposed something.
  ConflictSuggestion? suggestion;

  /// What tier 1 takes without asking; null for a conflict (and for stable, which is base).
  List<String>? get safe => switch (kind) {
    ChunkKind.stable => base,
    ChunkKind.ours || ChunkKind.same => ours,
    ChunkKind.theirs => theirs,
    ChunkKind.conflict => null,
  };
}

/// Split [text] into lines without their line ends (a final line end adds no empty line).
List<String> splitLines(String text) {
  if (text.isEmpty) return const [];
  final lines = text.split('\n').map((l) => l.endsWith('\r') ? l.substring(0, l.length - 1) : l).toList();
  if (lines.last.isEmpty) lines.removeLast();
  return lines;
}

/// For each line of [a], the index of the line of [b] it is matched to by a longest common
/// subsequence, or null. Common ends are matched first; a middle too large for the table
/// (over [limit] cells) is left unmatched, which shows as one changed block.
List<int?> matchLines(List<String> a, List<String> b, {int limit = 4000000}) {
  final out = List<int?>.filled(a.length, null);
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    out[start] = start;
    start++;
  }
  var endA = a.length, endB = b.length;
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    out[--endA] = --endB;
  }
  final n = endA - start, m = endB - start;
  if (n == 0 || m == 0 || n * m > limit) return out;
  // lengths of the common subsequence of a[i..] and b[j..], row by row
  final table = Int32List((n + 1) * (m + 1));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      table[i * (m + 1) + j] = a[start + i] == b[start + j]
          ? table[(i + 1) * (m + 1) + j + 1] + 1
          : _max(table[(i + 1) * (m + 1) + j], table[i * (m + 1) + j + 1]);
    }
  }
  var i = 0, j = 0;
  while (i < n && j < m) {
    if (a[start + i] == b[start + j]) {
      out[start + i] = start + j;
      i++;
      j++;
    } else if (table[(i + 1) * (m + 1) + j] >= table[i * (m + 1) + j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  return out;
}

int _max(int a, int b) => a > b ? a : b;

/// The three-way comparison of [base], [ours] and [theirs] (diff3): runs where all three agree,
/// and between them the pieces each side changed, classified by [ChunkKind].
List<MergeChunk> diff3(List<String> base, List<String> ours, List<String> theirs) {
  final mo = matchLines(base, ours), mt = matchLines(base, theirs);
  final chunks = <MergeChunk>[];
  var i = 0, j = 0, k = 0;
  bool synced(int at) => mo[at] != null && mt[at] != null;
  while (i < base.length || j < ours.length || k < theirs.length) {
    final i0 = i;
    while (i < base.length && synced(i) && mo[i] == j && mt[i] == k) {
      i++;
      j++;
      k++;
    }
    if (i > i0) chunks.add(MergeChunk(ChunkKind.stable, base.sublist(i0, i), ours.sublist(j - (i - i0), j), theirs.sublist(k - (i - i0), k)));
    if (i >= base.length && j >= ours.length && k >= theirs.length) break;
    var i2 = i;
    while (i2 < base.length && !(synced(i2) && mo[i2]! >= j && mt[i2]! >= k)) {
      i2++;
    }
    final j2 = i2 < base.length ? mo[i2]! : ours.length, k2 = i2 < base.length ? mt[i2]! : theirs.length;
    if (i2 == i && j2 == j && k2 == k) break; // nothing between two synced lines: cannot happen, guards a loop
    chunks.add(_classify(base.sublist(i, i2), ours.sublist(j, j2), theirs.sublist(k, k2)));
    (i, j, k) = (i2, j2, k2);
  }
  return chunks;
}

MergeChunk _classify(List<String> b, List<String> o, List<String> t) {
  final oc = !_same(o, b), tc = !_same(t, b);
  final kind = !oc && !tc
      ? ChunkKind.stable
      : !tc
      ? ChunkKind.ours
      : !oc
      ? ChunkKind.theirs
      : _same(o, t)
      ? ChunkKind.same
      : ChunkKind.conflict;
  return MergeChunk(kind, b, o, t);
}

bool _same(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Both sides of conflict [c] combined line by line: diff3 makes one region of changes that touch
/// neighbouring lines, so "take both" also copies each side's old copy of the lines only the other
/// side changed. Here line n of the region takes the side that changed it (ours on `b -> B`, theirs on
/// `d -> d2`), the shared change when both made the same, and both, ours first, when both changed it
/// differently. Each side is lined up with the base first (lines it kept are matched, so a line
/// inserted before a kept one stays an insertion); a run of base lines a side changed takes that
/// side's lines one per base line, and the lines left over go after the run. Insertions at one spot
/// from both sides are both kept, ours first. A suggestion the user sees and can undo (found by the
/// merge view trials, TASK-310).
List<String> combineLines(MergeChunk c) {
  final b = c.base;
  final so = _sideParts(b, c.ours), st = _sideParts(b, c.theirs);
  final out = <String>[];
  void pick(List<String> base, List<String> o, List<String> t) {
    if (_same(o, t)) {
      out.addAll(o);
    } else if (_same(o, base)) {
      out.addAll(t);
    } else if (_same(t, base)) {
      out.addAll(o);
    } else {
      // both changed it: what they agree on at the start once, what they agree on at the end
      // once, then ours' middle, then theirs' middle
      var p = 0;
      while (p < o.length && p < t.length && o[p] == t[p]) {
        p++;
      }
      var s = 0;
      while (s < o.length - p && s < t.length - p && o[o.length - 1 - s] == t[t.length - 1 - s]) {
        s++;
      }
      out
        ..addAll(o)
        ..addAll(t.sublist(p, t.length - s));
    }
  }

  for (var i = 0; i <= b.length; i++) {
    pick(const [], so.before[i], st.before[i]);
    if (i < b.length) pick([b[i]], so.line[i], st.line[i]);
  }
  return out;
}

/// What one [side] made of each base line: [before] holds the lines it inserted before base line i
/// (the last entry, i == base.length, the lines at the end), [line] what it put in base line i's
/// place: the line itself when kept, its replacement, or nothing when deleted.
({List<List<String>> before, List<List<String>> line}) _sideParts(List<String> base, List<String> side) {
  final m = matchLines(base, side);
  final before = [for (var i = 0; i <= base.length; i++) <String>[]];
  final line = [for (var i = 0; i < base.length; i++) <String>[]];
  var j = 0, i = 0;
  while (i < base.length) {
    if (m[i] != null) {
      before[i].addAll(side.sublist(j, m[i]!));
      line[i].add(side[m[i]!]);
      j = m[i]! + 1;
      i++;
      continue;
    }
    // a run of base lines this side changed or deleted, up to the next one it kept
    var i2 = i;
    while (i2 < base.length && m[i2] == null) {
      i2++;
    }
    final end = i2 < base.length ? m[i2]! : side.length;
    final got = side.sublist(j, end);
    for (var k = 0; k < i2 - i && k < got.length; k++) {
      line[i + k].add(got[k]);
    }
    // lines left over belong to the run's last line, so a side's block stays together and ours
    // comes before theirs (DeepSeek's grade: before the next line they split the other side's)
    if (got.length > i2 - i) line[i2 - 1].addAll(got.sublist(i2 - i));
    j = end;
    i = i2;
  }
  before[base.length].addAll(side.sublist(j < side.length ? j : side.length));
  return (before: before, line: line);
}

/// A property both sides carry, [read] from each text: as [base] had it, unless a side
/// changed it; ours wins when both did. A side that is missing (the file deleted there, or
/// added on the other side only) has no say. With no base (added on both sides), the property
/// a text kept is the one that does not count as a change.
bool _threeWay(String base, String ours, String theirs, bool Function(String) read) {
  // added on both sides: no base value to keep, both sides chose the whole file, ours wins.
  if (base.isEmpty) return ours.isEmpty ? read(theirs) : read(ours);
  final b = read(base);
  final o = ours.isEmpty ? b : read(ours), t = theirs.isEmpty ? b : read(theirs);
  if (o != b) return o; // ours changed it: ours wins, even when theirs did too
  return t; // ours kept it: theirs, changed or not
}

/// Whether the merged file ends with a newline: as [base] did, unless a side changed that; ours
/// wins when both did (see [_threeWay]). The view joined its lines with a newline always, so a
/// file that lost its final newline on one side got it back (found by the merge view trials,
/// TASK-310). An empty text counts as ending with a newline.
bool endsWithNewline(String base, String ours, String theirs) =>
    _threeWay(base, ours, theirs, (s) => s.isEmpty || s.endsWith('\n'));

/// The merged file's line ending: the base's, unless a side changed it (ours wins when both
/// did, see [_threeWay]). The lines are split without their `\r`, so the view wrote every
/// result with `\n`, turning a Windows file's endings over (found by the merge view trials,
/// TASK-310). A text with a `\r\n` anywhere counts as CRLF.
String lineEnding(String base, String ours, String theirs) =>
    _threeWay(base, ours, theirs, (s) => s.contains('\r\n')) ? '\r\n' : '\n';

/// The lines a still open conflict leaves in the result: git's markers around both sides (and the
/// base, as zdiff3 shows it), so the file stays marked until a pick or an edit resolves it.
List<String> conflictMarkers(MergeChunk c, {String oursName = 'ours', String theirsName = 'theirs'}) => [
  '<<<<<<< $oursName',
  ...c.ours,
  '||||||| base',
  ...c.base,
  '=======',
  ...c.theirs,
  '>>>>>>> $theirsName',
];

/// Whether [lines] still hold a conflict marker at the start of a line.
bool hasMarkers(Iterable<String> lines) =>
    lines.any((l) => l.startsWith('<<<<<<<') || l.startsWith('>>>>>>>') || l == '=======' || l.startsWith('|||||||'));

/// Give each conflict of [chunks] the part of [whole] (a merged file from a structural merge)
/// that lies between its neighbours: the lines of ours outside conflicts are matched into [whole]
/// as anchors, and what sits between the anchors around a conflict is its suggestion. A conflict
/// with no clear place, or whose part still has conflict markers, gets none.
void suggestFromWhole(List<MergeChunk> chunks, List<String> whole, {required String source, String reason = ''}) {
  final ours = <String>[];
  final anchor = <bool>[];
  final starts = <int>[];
  for (final c in chunks) {
    starts.add(ours.length);
    ours.addAll(c.ours);
    anchor.addAll(List.filled(c.ours.length, c.kind != ChunkKind.conflict));
  }
  final match = matchLines(ours, whole);
  for (var k = 0; k < chunks.length; k++) {
    final c = chunks[k];
    if (c.kind != ChunkKind.conflict) continue;
    var before = -1, after = whole.length;
    for (var i = starts[k] - 1; i >= 0; i--) {
      if (anchor[i] && match[i] != null) {
        before = match[i]!;
        break;
      }
    }
    for (var i = starts[k] + c.ours.length; i < ours.length; i++) {
      if (anchor[i] && match[i] != null) {
        after = match[i]!;
        break;
      }
    }
    if (after <= before) continue;
    final lines = whole.sublist(before + 1, after);
    if (hasMarkers(lines)) continue;
    c.suggestion = ConflictSuggestion(lines: lines, source: source, reason: reason);
  }
}
