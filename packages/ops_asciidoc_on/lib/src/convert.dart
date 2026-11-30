/// AsciiDoc to HTML for the preview pane: the common subset of the language, and nothing more.
///
/// Sections, paragraphs, nested unordered and ordered lists, tables, source and literal blocks,
/// example, quote and sidebar blocks, the five admonitions (as a paragraph or as a block),
/// pictures, and the inline marks (*bold*, _italic_, `mono`), plus the links the preview follows:
/// `link:`, `xref:` and `<<target,text>>` become an `href`, a web address stands as itself, and a
/// target in the same file does nothing. `include::` is not followed: it reads another file.
///
/// Everything else is left out on purpose: attribute lists beyond an id, roles, footnotes, index
/// entries, conditional directives. A line this does not know is a paragraph, as AsciiDoc reads it.
library;

/// [source] as an HTML fragment, ready for the preview's HTML renderer.
String asciidocToHtml(String source) =>
    _AsciiDoc(source.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n')).html();

/// Block delimiters this converter knows, by the line that opens and closes them.
const _delimiters = {'----', '....', '====', '____', '****', '++++', '|===', '--'};

const _admonitions = {'NOTE', 'TIP', 'IMPORTANT', 'WARNING', 'CAUTION'};

final _headingLine = RegExp(r'^(={1,6})\s+(\S.*)$');
final _admonitionLine = RegExp(r'^(NOTE|TIP|IMPORTANT|WARNING|CAUTION):\s+(.*)$');
final _blockImage = RegExp(r'^image::([^\[]+)\[([^\]]*)\]$');
final _listItem = RegExp(r'^(\*+|\.+|\d+\.)\s+(.*)$');
final _attributeEntry = RegExp(r'^:[^\s:][^:]*:(\s|$)');
final _anchorLine = RegExp(r'^\[\[([^\]\[,]+)(?:,[^\]]*)?\]\]$');
final _url = RegExp(r'https?://[^\s\[\]<>"]+');
final _mailto = RegExp(r'mailto:[^\s\[\]<>"]+');
final _digits = RegExp(r'\d');
final _space = RegExp(r'\s');

class _AsciiDoc {
  _AsciiDoc(this._lines);

  final List<String> _lines;
  final _html = StringBuffer();
  var _at = 0;
  _Attrs? _pending;
  String? _anchor;

  String html() {
    while (_at < _lines.length) {
      _block();
    }
    return _html.toString();
  }

  void _block() {
    final text = _lines[_at].trimRight();
    if (text.trim().isEmpty) {
      _at++;
      _pending = null;
      _anchor = null;
      return;
    }
    if (text.startsWith('//') || _attributeEntry.hasMatch(text)) {
      _at++;
      return;
    }
    if (_attribute(text)) {
      _at++;
      return;
    }
    final anchor = _anchorLine.firstMatch(text);
    if (anchor != null) {
      _anchor = anchor.group(1)!.trim();
      _at++;
      return;
    }

    final attrs = _pending;
    final id = _anchor ?? attrs?.id;
    _pending = null;
    _anchor = null;

    final heading = _headingLine.firstMatch(text);
    if (heading != null) {
      _element('h${heading.group(1)!.length}', _inline(heading.group(2)!.trim()), id: id);
      _at++;
      return;
    }
    if (text == "'''" || text == '<<<') {
      _html.write('<hr>');
      _at++;
      return;
    }
    final admonition = _admonitionLine.firstMatch(text);
    if (admonition != null) {
      _admonition(admonition.group(1)!, '<p>${_inline(admonition.group(2)!.trim())}</p>');
      _at++;
      return;
    }
    if (_delimiters.contains(text)) {
      _delimited(text, attrs);
      return;
    }
    final image = _blockImage.firstMatch(text);
    if (image != null) {
      _html.write('<p><img src="${_attr(image.group(1)!.trim())}" alt="${_attr(image.group(2)!.trim())}"></p>');
      _at++;
      return;
    }
    if (text.startsWith('include::')) {
      _html.write('<p><em>${_escape(text)} is not followed by the preview</em></p>');
      _at++;
      return;
    }
    if (_listItem.hasMatch(text)) {
      _list();
      return;
    }
    _paragraph();
  }

  /// `[source,python]` and the like: the attributes of the block that follows.
  bool _attribute(String text) {
    if (!text.startsWith('[') || text.startsWith('[[') || !text.endsWith(']')) return false;
    _pending = _Attrs.parse(text.substring(1, text.length - 1));
    return true;
  }

  bool _startsBlock(String text) {
    final trimmed = text.trimRight();
    if (trimmed.trim().isEmpty || trimmed.startsWith('//') || _attributeEntry.hasMatch(trimmed)) return true;
    if (trimmed.startsWith('[') || trimmed.startsWith('image::') || trimmed.startsWith('include::')) return true;
    if (_delimiters.contains(trimmed) || trimmed == "'''" || trimmed == '<<<') return true;
    return _headingLine.hasMatch(trimmed) || _admonitionLine.hasMatch(trimmed) || _listItem.hasMatch(trimmed);
  }

  void _paragraph() {
    final lines = <String>[];
    while (_at < _lines.length) {
      final text = _lines[_at].trimRight();
      if (text.trim().isEmpty) break;
      if (lines.isNotEmpty && _startsBlock(text)) break;
      lines.add(text);
      _at++;
    }
    final out = StringBuffer();
    for (var i = 0; i < lines.length; i++) {
      final hard = lines[i].endsWith(' +');
      out.write(_inline(hard ? lines[i].substring(0, lines[i].length - 2) : lines[i]));
      if (i < lines.length - 1) out.write(hard ? '<br>' : ' ');
    }
    _html.write('<p>$out</p>');
  }

  void _list() {
    final roots = <_Item>[];
    final open = <(_Item, int)>[];
    while (_at < _lines.length) {
      final match = _listItem.firstMatch(_lines[_at].trimRight());
      if (match == null) break;
      final marker = match.group(1)!;
      final ordered = !marker.startsWith('*');
      final level = ordered && _digits.hasMatch(marker) ? 1 : marker.length;
      while (open.isNotEmpty && open.last.$2 >= level) {
        open.removeLast();
      }
      final item = _Item(ordered, match.group(2)!.trim());
      (open.isEmpty ? roots : open.last.$1.children).add(item);
      open.add((item, level));
      _at++;
    }
    _html.write(_items(roots));
  }

  String _items(List<_Item> items) {
    final out = StringBuffer();
    var index = 0;
    while (index < items.length) {
      final tag = items[index].ordered ? 'ol' : 'ul';
      out.write('<$tag>');
      while (index < items.length && (items[index].ordered ? 'ol' : 'ul') == tag) {
        final item = items[index++];
        out.write('<li>${_inline(item.text)}');
        if (item.children.isNotEmpty) out.write(_items(item.children));
        out.write('</li>');
      }
      out.write('</$tag>');
    }
    return out.toString();
  }

  void _delimited(String delimiter, _Attrs? attrs) {
    _at++;
    final start = _at;
    while (_at < _lines.length && _lines[_at].trimRight() != delimiter) {
      _at++;
    }
    final body = _lines.sublist(start, _at);
    if (_at < _lines.length) _at++;
    switch (delimiter) {
      case '----':
      case '....':
      case '++++':
        final lang = delimiter == '----' ? attrs?.lang : null;
        final css = lang == null ? '' : ' class="language-${_attr(lang)}"';
        _html.write('<pre><code$css>${_escape(body.join('\n'))}</code></pre>');
      case '____':
        _html.write('<blockquote>${_AsciiDoc(body).html()}</blockquote>');
      case '====':
        final kind = attrs?.admonition;
        if (kind == null) {
          _html.write('<div class="example">${_AsciiDoc(body).html()}</div>');
        } else {
          _admonition(kind, _AsciiDoc(body).html());
        }
      case '****':
        _html.write('<div class="sidebar">${_AsciiDoc(body).html()}</div>');
      case '|===':
        _table(body, attrs?.header ?? false);
      default:
        _html.write('<div>${_AsciiDoc(body).html()}</div>');
    }
  }

  void _table(List<String> body, bool header) {
    final rows = <List<String>>[];
    for (final line in body) {
      final text = line.trim();
      if (text.isEmpty || text.startsWith('//')) continue;
      if (text.startsWith('|')) {
        final cells = text.split('|').skip(1).map((cell) => cell.trim()).toList();
        if (cells.isNotEmpty && cells.last.isEmpty) cells.removeLast();
        if (cells.isNotEmpty) rows.add(cells);
      } else if (rows.isNotEmpty && rows.last.isNotEmpty) {
        rows.last[rows.last.length - 1] = '${rows.last.last} $text'.trim();
      }
    }
    final out = StringBuffer('<table>');
    var index = 0;
    if (header && rows.isNotEmpty) {
      out.write('<thead><tr>${[for (final cell in rows.first) '<th>${_inline(cell)}</th>'].join()}</tr></thead>');
      index = 1;
    }
    out.write('<tbody>');
    for (; index < rows.length; index++) {
      out.write('<tr>${[for (final cell in rows[index]) '<td>${_inline(cell)}</td>'].join()}</tr>');
    }
    _html.write('$out</tbody></table>');
  }

  String _inline(String text) {
    final out = StringBuffer();
    var at = 0;
    while (at < text.length) {
      final span = _span(text, at, '`', 'code') ?? _span(text, at, '**', 'strong') ?? _span(text, at, '*', 'strong');
      final marked = span ?? _span(text, at, '__', 'em') ?? _span(text, at, '_', 'em');
      if (marked != null) {
        out.write(marked.$1);
        at = marked.$2;
        continue;
      }
      final link = _link(text, at);
      if (link != null) {
        out.write(link.$1);
        at = link.$2;
        continue;
      }
      out.write(_escape(text[at]));
      at++;
    }
    return out.toString();
  }

  /// A marked span (`*bold*`, `_italic_`, `` `mono` ``) at [at]: its HTML and the index after it.
  (String, int)? _span(String text, int at, String mark, String tag) {
    if (!text.startsWith(mark, at)) return null;
    final end = text.indexOf(mark, at + mark.length);
    if (end < 0 || end == at + mark.length) return null;
    final inner = text.substring(at + mark.length, end);
    if (inner.trim().isEmpty) return null;
    final html = tag == 'code' ? _escape(inner) : _inline(inner);
    return ('<$tag>$html</$tag>', end + mark.length);
  }

  (String, int)? _link(String text, int at) {
    final macro = _macro(text, at, 'link') ?? _macro(text, at, 'xref') ?? _macro(text, at, 'image');
    if (macro != null) return macro;
    if (text.startsWith('<<', at)) return _crossReference(text, at);
    for (final pattern in [_url, _mailto]) {
      final match = pattern.matchAsPrefix(text, at);
      if (match == null) continue;
      var href = match.group(0)!;
      var tail = '';
      final punctuation = RegExp(r'[.,;:!?]+$').firstMatch(href);
      if (punctuation != null) {
        tail = punctuation.group(0)!;
        href = href.substring(0, href.length - tail.length);
      }
      if (at + href.length < text.length && text[at + href.length] == '[') {
        final close = text.indexOf(']', at + href.length + 1);
        if (close > 0) {
          final label = text.substring(at + href.length + 1, close).trim();
          final html = label.isEmpty ? _escape(href) : _inline(label);
          return ('<a href="${_attr(href)}">$html</a>', close + 1);
        }
      }
      return ('<a href="${_attr(href)}">${_escape(href)}</a>${_escape(tail)}', match.end);
    }
    return null;
  }

  (String, int)? _macro(String text, int at, String name) {
    if (!text.startsWith('$name:', at)) return null;
    final open = text.indexOf('[', at + name.length + 1);
    if (open < 0) return null;
    if (_space.hasMatch(text.substring(at + name.length + 1, open))) return null;
    final close = text.indexOf(']', open);
    if (close < 0) return null;
    final target = text.substring(at + name.length + 1, open).trim();
    final label = text.substring(open + 1, close).trim();
    final end = close + 1;
    if (name == 'image') return ('<img src="${_attr(target)}" alt="${_attr(label)}">', end);
    if (_sameFile(target)) return (_inline(_same(target, label)), end);
    return ('<a href="${_attr(target)}">${_inline(_same(target, label))}</a>', end);
  }

  (String, int)? _crossReference(String text, int at) {
    final close = text.indexOf('>>', at + 2);
    if (close < 0) return null;
    final body = text.substring(at + 2, close);
    final comma = body.indexOf(',');
    final target = (comma < 0 ? body : body.substring(0, comma)).trim();
    if (target.isEmpty) return null;
    final label = comma < 0 ? '' : body.substring(comma + 1).trim();
    final end = close + 2;
    if (_sameFile(target)) return (_inline(_same(target, label)), end);
    return ('<a href="${_attr(target)}">${_inline(_same(target, label))}</a>', end);
  }

  /// The words of a link: [label] when it has one, else the target without its `#`.
  static String _same(String target, String label) => label.isNotEmpty ? label : target.split('#').first;

  /// A target in the same document: `#id` or a bare id, which has nothing to open.
  static bool _sameFile(String target) {
    if (target.startsWith('#')) return true;
    final path = target.split('#').first;
    return path.isEmpty || !path.contains(RegExp(r'[./]'));
  }

  void _admonition(String kind, String body) =>
      _html.write('<div class="admonition"><p><strong>${_label(kind)}:</strong></p>$body</div>');

  static String _label(String kind) => kind[0] + kind.substring(1).toLowerCase();

  void _element(String tag, String inner, {String? id}) {
    final attribute = id == null || id.isEmpty ? '' : ' id="${_attr(id)}"';
    _html.write('<$tag$attribute>$inner</$tag>');
  }
}

/// One list item and the items under it.
class _Item {
  _Item(this.ordered, this.text);

  final bool ordered;
  final String text;
  final children = <_Item>[];
}

/// A block attribute list, the few parts the converter reads.
class _Attrs {
  const _Attrs({this.id, this.lang, this.admonition, this.header = false});

  final String? id;
  final String? lang;
  final String? admonition;
  final bool header;

  /// [body] as in `[source,python]` or `[cols=1,1,options="header"]`; null when it says nothing this
  /// reads.
  static _Attrs? parse(String body) {
    final parts = [
      for (final part in body.split(',')) if (part.trim().replaceAll('"', '').isNotEmpty) part.trim().replaceAll('"', ''),
    ];
    if (parts.isEmpty) return null;
    var first = 0;
    String? lang;
    if (const {'source', 'listing', 'literal'}.contains(parts[0])) {
      lang = parts.length > 1 ? parts[1] : null;
      first = lang == null ? 1 : 2;
    } else if (const {'quote', 'verse', 'example'}.contains(parts[0])) {
      first = 1;
    }
    String? id;
    String? admonition;
    var header = false;
    for (var i = first; i < parts.length; i++) {
      final part = parts[i];
      if (part.startsWith('#')) {
        id ??= part.substring(1);
      } else if (part.startsWith('id=')) {
        id ??= part.substring(3);
      } else if (part.contains('header')) {
        header = true;
      } else if (_admonitions.contains(part)) {
        admonition = part;
      }
    }
    if (id == null && lang == null && admonition == null && !header) return null;
    return _Attrs(id: id, lang: lang, admonition: admonition, header: header);
  }
}

String _escape(String text) => text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
String _attr(String text) => _escape(text).replaceAll('"', '&quot;');
