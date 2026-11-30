// A small reader for the Markdown the planning files use: YAML front matter, `#`/`##`/`###`
// headings, checklists, bullets, fenced code. Every piece keeps its line number, so edits can
// target exact lines.

/// A checklist item `- [ ] text` / `- [x] text` whose topic line is [line] (0-based): that line
/// holds the mark, so an edit goes by it however many lines the item has.
class Check {
  Check(this.line, this.done, this.text, this.indent, {String? mark, this.body = const [], this.nested = false})
    : mark = mark ?? (done ? 'x' : ' ');
  final int line;

  /// Ticked with x. The other marks (`.`, `~`, `n`) are not done.
  final bool done;

  /// The character in the brackets: ' ' open, x done, . in progress, ~ partly done, n will not do.
  final String mark;

  /// The topic: the text of the item's first line and of the lines wrapped under it, as one paragraph.
  final String text;
  final int indent;

  /// What stands under the topic, in order: paragraphs, bullets, numbered steps, nested checks, code.
  final List<Block> body;

  /// Part of another item's [body], and shown there.
  final bool nested;
}

/// A `## Title` section: [start] is the heading line, body lines are (start, end).
class Section {
  Section(this.level, this.title, this.start, this.end);
  final int level;
  final String title;
  final int start;
  int end;
}

/// YAML front matter: a small subset (scalars, quoted strings, inline and block lists).
class FrontMatter {
  FrontMatter(this.values, this.keyLines, this.end);
  final Map<String, Object?> values;

  /// Line of each top-level key.
  final Map<String, int> keyLines;

  /// Line of the closing `---`, or -1 without front matter.
  final int end;

  String str(String key) => values[key] is String ? values[key] as String : (values[key]?.toString() ?? '');
  List<String> list(String key) =>
      values[key] is List ? (values[key] as List).map((e) => '$e').toList() : (str(key).isEmpty ? [] : [str(key)]);
}

final _checkRe = RegExp(r'^(\s*)[-*+] \[([ xX.~n])\] (.*)$');
final _bulletRe = RegExp(r'^(\s*)[-*+] (.*)$');
final _numberRe = RegExp(r'^(\s*)(\d{1,9}[.)]) (.*)$');
final _headingRe = RegExp(r'^(#{1,6})\s+(.*)$');

/// What ends a wrapped paragraph without a blank line. A numbered list does so only when it starts
/// at 1 (as in CommonMark), so a wrapped line that begins with "2026. " stays text.
final _blockStartRe = RegExp(r'^([-*+] |1[.)] |```|#{1,6}\s)');

/// The check on this one line, without what is wrapped or nested under it (see [blocksIn]).
Check? parseCheck(String line, int i) {
  final m = _checkRe.firstMatch(line);
  if (m == null) return null;
  final mark = m.group(2)!;
  return Check(i, mark == 'x' || mark == 'X', m.group(3)!.trim(), m.group(1)!.length, mark: mark);
}

String _unquote(String v) {
  v = v.trim();
  if (v.length >= 2 && v.startsWith("'") && v.endsWith("'")) return v.substring(1, v.length - 1).replaceAll("''", "'");
  if (v.length >= 2 && v.startsWith('"') && v.endsWith('"')) return v.substring(1, v.length - 1).replaceAll(r'\"', '"');
  return v;
}

FrontMatter parseFrontMatter(List<String> lines) {
  final values = <String, Object?>{};
  final keyLines = <String, int>{};
  if (lines.isEmpty || lines.first.trim() != '---') return FrontMatter(values, keyLines, -1);
  String? listKey;
  for (var i = 1; i < lines.length; i++) {
    final l = lines[i];
    if (l.trim() == '---') return FrontMatter(values, keyLines, i);
    final item = RegExp(r'^\s+-\s+(.*)$').firstMatch(l);
    if (item != null && listKey != null) {
      (values[listKey] as List).add(_unquote(item.group(1)!));
      continue;
    }
    final kv = RegExp(r'^([A-Za-z_][\w-]*):\s*(.*)$').firstMatch(l);
    if (kv == null) continue;
    final key = kv.group(1)!;
    final raw = kv.group(2)!.trim();
    keyLines[key] = i;
    listKey = null;
    if (raw.isEmpty) {
      values[key] = <String>[];
      listKey = key;
    } else if (raw.startsWith('[') && raw.endsWith(']')) {
      final inner = raw.substring(1, raw.length - 1).trim();
      values[key] = inner.isEmpty ? <String>[] : inner.split(',').map(_unquote).toList();
    } else {
      values[key] = _unquote(raw);
    }
  }
  return FrontMatter(values, keyLines, -1);
}

/// Quote a YAML scalar if it needs it (the way Backlog.md writes titles).
String yamlScalar(String v) {
  if (v.isEmpty || RegExp(r'''[:#\[\]{}&*!|>'"%@`,]|^\s|\s$|^-''').hasMatch(v)) {
    return "'${v.replaceAll("'", "''")}'";
  }
  return v;
}

/// Headings outside fenced code. Each section runs to the next heading of the same or a higher
/// level (smaller number), or the end.
List<Section> parseSections(List<String> lines, {int from = 0}) {
  final out = <Section>[];
  var fence = false;
  for (var i = from; i < lines.length; i++) {
    final l = lines[i];
    if (l.trimLeft().startsWith('```')) {
      fence = !fence;
      continue;
    }
    if (fence) continue;
    final m = RegExp(r'^(#{1,6})\s+(.*?)\s*#*\s*$').firstMatch(l);
    if (m == null) continue;
    final level = m.group(1)!.length;
    for (final s in out.reversed) {
      if (s.end == lines.length && s.level >= level) s.end = i;
    }
    out.add(Section(level, m.group(2)!, i, lines.length));
  }
  return out;
}

Section? findSection(List<Section> sections, bool Function(String title) test, {int? level}) {
  for (final s in sections) {
    if ((level == null || s.level == level) && test(s.title.toLowerCase())) return s;
  }
  return null;
}

/// Every checklist item in a section body (outside code fences) in file order, the nested ones
/// ([Check.nested]) after the item they belong to.
List<Check> checksIn(List<String> lines, Section? s) {
  if (s == null) return [];
  final out = <Check>[];
  void collect(List<Block> blocks) {
    for (final b in blocks) {
      if (b is! CheckBlock) continue;
      out.add(b.check);
      collect(b.check.body);
    }
  }

  collect(blocksIn(lines, s.start + 1, s.end));
  return out;
}

/// A block of a section body, for rendering without Markdown syntax.
sealed class Block {}

class Para extends Block {
  Para(this.text);
  final String text;
}

class Bullet extends Block {
  Bullet(this.text, this.indent, {this.number});
  final String text;
  final int indent;

  /// The marker of a numbered step (`2.`), null for a bullet.
  final String? number;
}

class CheckBlock extends Block {
  CheckBlock(this.check);
  final Check check;
}

class CodeBlock extends Block {
  CodeBlock(this.lang, this.lines);
  final String lang;
  final List<String> lines;
}

class SubHeading extends Block {
  SubHeading(this.text, this.level);
  final String text;
  final int level;
}

/// The count of leading blanks.
int _indentOf(String line) => line.length - line.trimLeft().length;

bool _fenceLine(String line) => line.trimLeft().startsWith('```');

/// [line] without up to [margin] leading blanks.
String _outdent(String line, int margin) {
  var n = 0;
  while (n < margin && n < line.length && (line[n] == ' ' || line[n] == '\t')) {
    n++;
  }
  return n == 0 ? line : line.substring(n);
}

/// The line after the item whose topic is line [i]: the item takes every line indented deeper than
/// its topic, blank lines between them, and the whole of a fenced block that starts among them.
int _itemEnd(List<String> lines, int i, int to) {
  final indent = _indentOf(lines[i]);
  var end = i + 1;
  var fence = false;
  for (var j = i + 1; j < to; j++) {
    final l = lines[j];
    if (!fence) {
      if (l.trim().isEmpty) continue;
      if (_indentOf(l) <= indent) break;
    }
    if (_fenceLine(l)) fence = !fence;
    end = j + 1;
  }
  return end;
}

/// The item of [topic] (its first line, already parsed) running up to line [end]: the wrapped lines
/// join its text, the rest is its body.
Check _item(List<String> lines, Check topic, int end, bool nested) {
  var i = topic.line + 1;
  final text = [topic.text];
  while (i < end && lines[i].trim().isNotEmpty && !_blockStartRe.hasMatch(lines[i].trimLeft())) {
    text.add(lines[i++].trim());
  }
  while (i < end && lines[i].trim().isEmpty) {
    i++;
  }
  final body = i < end ? blocksIn(lines, i, end, margin: _indentOf(lines[i]), nested: true) : const <Block>[];
  return Check(topic.line, topic.done, text.join(' '), topic.indent, mark: topic.mark, body: body, nested: nested);
}

/// Body of a section (or a whole file from [from]) as blocks: paragraphs (joined lines), bullets,
/// numbered steps, checks with what belongs to them, code, sub-headings. [margin] blanks are taken
/// off every line first (the body of an item, which is [nested]); line numbers stay the file's.
///
/// A line scan, not a Markdown parser: PLAN.md (Tasks mode) says why.
List<Block> blocksIn(List<String> lines, int from, int to, {int margin = 0, bool nested = false}) {
  final out = <Block>[];
  final para = <String>[];
  void flush() {
    if (para.isNotEmpty) {
      out.add(Para(para.join(' ')));
      para.clear();
    }
  }

  for (var i = from; i < to; i++) {
    final l = _outdent(lines[i], margin);
    if (_fenceLine(l)) {
      flush();
      final lang = l.trimLeft().substring(3).trim();
      final fenceMargin = margin + _indentOf(l);
      final code = <String>[];
      i++;
      while (i < to && !_fenceLine(lines[i])) {
        code.add(_outdent(lines[i], fenceMargin));
        i++;
      }
      out.add(CodeBlock(lang, code));
      continue;
    }
    if (l.trim().isEmpty) {
      flush();
      continue;
    }
    final h = _headingRe.firstMatch(l);
    if (h != null) {
      flush();
      out.add(SubHeading(h.group(2)!.trim(), h.group(1)!.length));
      continue;
    }
    final c = parseCheck(l, i);
    if (c != null) {
      flush();
      final end = _itemEnd(lines, i, to);
      out.add(CheckBlock(_item(lines, c, end, nested)));
      i = end - 1;
      continue;
    }
    final b = _bulletRe.firstMatch(l);
    if (b != null) {
      flush();
      out.add(Bullet(b.group(2)!.trim(), b.group(1)!.length));
      continue;
    }
    final n = _numberRe.firstMatch(l);
    if (n != null && (para.isEmpty || _blockStartRe.hasMatch(l.trimLeft()))) {
      flush();
      out.add(Bullet(n.group(3)!.trim(), n.group(1)!.length, number: n.group(2)));
      continue;
    }
    // a line wrapped under the bullet or step right above it, however deep it is indented
    final above = out.isEmpty ? null : out.last;
    if (above is Bullet && para.isEmpty && _indentOf(l) > above.indent + 1 && lines[i - 1].trim().isNotEmpty) {
      out.last = Bullet('${above.text} ${l.trim()}', above.indent, number: above.number);
      continue;
    }
    if (l.startsWith('    ') && para.isEmpty) {
      out.add(CodeBlock('', [l.trim()]));
      continue;
    }
    if (above is Bullet && para.isEmpty && l.startsWith('  ')) {
      out.last = Bullet('${above.text} ${l.trim()}', above.indent, number: above.number);
      continue;
    }
    para.add(l.trim());
  }
  flush();
  return out;
}
