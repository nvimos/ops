// Shared filter-query matcher used by every mode's text filter.
//
// The query is trimmed and lowercased here; callers pass lowercased text (every call site does).
// Supports plain substrings, regular expressions, brace ranges (`TASK-{407..413}`), glob
// wildcards (`*`, `?`), boolean composition (`OR`, `AND`, `NOT`, parentheses) and literal
// paths (a leading `/` that does not close a regex, a drive path, two or more backslashes).
// See doc/implementation/task-mode-input-filter.md for the full syntax.

/// Compile [q] (trimmed and lowercased here) into a matcher for lowercased texts; every call
/// site passes lowercased text. The query is compiled eagerly, so a failure falls back to a
/// substring test on the whole query instead of throwing on the first match.
bool Function(String) compileQueryMatcher(String q) {
  final trimmed = q.trim().toLowerCase();
  if (trimmed.isEmpty) return (_) => true;
  try {
    final parser = _QueryParser(trimmed);
    final node = parser.parse();
    node.compile();
    return (text) => node.matches(text);
  } catch (_) {
    return (text) => text.contains(trimmed);
  }
}

abstract class _QueryNode {
  bool matches(String text);

  /// Compile every atom now, so [compileQueryMatcher] can fall back on a failure instead of
  /// throwing on the first [matches].
  void compile() {}
}

class _Or extends _QueryNode {
  _Or(this.children);
  final List<_QueryNode> children;
  @override
  bool matches(String text) => children.any((c) => c.matches(text));
  @override
  void compile() {
    for (final c in children) { c.compile(); }
  }
}

class _And extends _QueryNode {
  _And(this.children);
  final List<_QueryNode> children;
  @override
  bool matches(String text) => children.every((c) => c.matches(text));
  @override
  void compile() {
    for (final c in children) { c.compile(); }
  }
}

class _Not extends _QueryNode {
  _Not(this.child);
  final _QueryNode child;
  @override
  bool matches(String text) => !child.matches(text);
  @override
  void compile() => child.compile();
}

class _Atom extends _QueryNode {
  _Atom(this.raw);

  final String raw;
  RegExp? _re;
  String? _literal;
  bool _compiled = false;

  @override
  bool matches(String text) {
    if (!_compiled) _compile();
    if (_re != null) return _re!.hasMatch(text);
    return text.contains(_literal ?? '');
  }

  @override
  void compile() => _compile();

  void _compile() {
    _compiled = true;
    var pattern = raw.trim();
    if (pattern.isEmpty) {
      _literal = '';
      return;
    }
    // A path as written is a substring, never a pattern: '/a/b', 'c:/a/b', '//srv/share', 'a\b\c'.
    if (_isPathLiteral(pattern)) {
      _literal = pattern;
      return;
    }
    // Regex literal: /pattern/flags, the closing slash ending the atom.
    if (_isSlashRegex(pattern)) {
      final body = pattern.substring(1, _slashClose(pattern));
      try {
        _re = RegExp(body, caseSensitive: false);
        return;
      } catch (_) {}
    }
    // Brace expansion: {407..413} or {a,b}.
    pattern = _expandBraces(pattern);
    // Glob wildcards.
    if (pattern.contains('*') || pattern.contains('?')) {
      final stripped = pattern.replaceAll('*', '').replaceAll('?', '');
      final hasOtherMeta = RegExp(r'[\\\[\](){}|^$+]').hasMatch(stripped);
      // Convert only when no other regex meta is present; otherwise treat as regex.
      if (!hasOtherMeta) {
        final buf = StringBuffer();
        for (final ch in pattern.split('')) {
          if (ch == '*') {
            buf.write('.*');
          } else if (ch == '?') {
            buf.write('.');
          } else {
            buf.write(RegExp.escape(ch));
          }
        }
        try {
          _re = RegExp(buf.toString(), caseSensitive: false);
          return;
        } catch (_) {}
      }
    }
    if (_hasRegexMeta(pattern)) {
      try {
        _re = RegExp(pattern, caseSensitive: false);
        return;
      } catch (_) {}
    }
    _literal = pattern;
  }
}

String _expandBraces(String s) {
  return s.replaceAllMapped(RegExp(r'\{([^{}]*)\}'), (m) {
    final inner = m.group(1)!;
    final rm = RegExp(r'^(-?\d+)\.\.(-?\d+)$').firstMatch(inner.trim());
    if (rm != null) {
      final written = [rm.group(1)!, rm.group(2)!];
      final values = [for (final w in written) BigInt.parse(w)];
      final ascending = values[0] <= values[1];
      final lo = ascending ? values[0] : values[1];
      final hi = ascending ? values[1] : values[0];
      // Cap the span before expanding anything, so a huge range returns at once.
      if (hi - lo >= BigInt.from(10000)) return r'\d+';
      final loText = ascending ? written[0] : written[1];
      final hiText = ascending ? written[1] : written[0];
      // Zero-pad only when an endpoint is zero-padded, to that endpoint's width.
      int paddedWidth(String endpoint) {
        final digits = endpoint.startsWith('-') ? endpoint.substring(1) : endpoint;
        return digits.length > 1 && digits.startsWith('0') ? digits.length : 0;
      }

      final widths = [paddedWidth(loText), paddedWidth(hiText)];
      final width = widths[0] > widths[1] ? widths[0] : widths[1];
      final parts = <String>[];
      for (var n = lo; n <= hi; n += BigInt.one) {
        final negative = n < BigInt.zero;
        final digits = (negative ? -n : n).toString().padLeft(width, '0');
        parts.add('${negative ? '-' : ''}$digits');
      }
      return '(?:${parts.join('|')})';
    }
    if (inner.contains(',')) {
      final opts = inner.split(',').map((e) => RegExp.escape(e.trim())).join('|');
      return '(?:$opts)';
    }
    return m.group(0)!;
  });
}

bool _hasRegexMeta(String s) {
  return RegExp(r'[\\\[\](){}|^$+*?]').hasMatch(s);
}

/// The index of the unescaped `/` closing a regex literal at the start of [p], or -1.
int _slashClose(String p) {
  for (var i = 1; i < p.length; i++) {
    if (p[i] == r'\') {
      i++;
    } else if (p[i] == '/') {
      return i;
    }
  }
  return -1;
}

/// Whether [p] is a regex literal `/body/flags`: a closing slash with only flag letters after it.
bool _isSlashRegex(String p) {
  if (!p.startsWith('/')) return false;
  final close = _slashClose(p);
  if (close <= 1) return false;
  final tail = p.substring(close + 1);
  return tail.split('').every((c) => 'imsx'.contains(c));
}

/// Whether [p] reads as a path instead of a pattern: a leading `/` that does not close a regex
/// (`/a/b`), a drive path (`c:/a/b`), or two or more backslashes. Such an atom matches as a
/// literal substring, so a path filter is not hijacked by its separators; a bare regex with
/// two or more backslashes needs the `/.../` form.
bool _isPathLiteral(String p) {
  if (p.startsWith('//')) return true;
  if (p.startsWith('/') && !_isSlashRegex(p)) return true;
  if (RegExp(r'^[a-z]:[\\/]').hasMatch(p)) return true;
  return p.split(r'\').length > 2;
}

class _QueryParser {
  _QueryParser(this.s);
  final String s;
  int i = 0;

  _QueryNode parse() {
    final node = _or();
    return node;
  }

  void _skipSpaces() {
    while (i < s.length && s[i].trim().isEmpty) { i++; }
  }

  bool _isKeywordAt(int j, String kw) {
    if (j + kw.length > s.length) return false;
    if (s.substring(j, j + kw.length) != kw) return false;
    final after = j + kw.length;
    if (after < s.length) {
      final c = s[after];
      if (c.trim().isNotEmpty && c != '(' && c != ')') return false;
    }
    return true;
  }

  bool _matchKeyword(String kw) {
    _skipSpaces();
    return _isKeywordAt(i, kw);
  }

  void _consumeKeyword(String kw) {
    _skipSpaces();
    i += kw.length;
  }

  _QueryNode _or() {
    var node = _and();
    while (true) {
      if (!_matchKeyword('or')) break;
      _consumeKeyword('or');
      _skipSpaces();
      if (i >= s.length || s[i] == ')') break; // a dangling OR: the left side stands
      final rhs = _and();
      node = _Or([node, rhs]);
    }
    return node;
  }

  _QueryNode _and() {
    var node = _not();
    while (true) {
      _skipSpaces();
      if (i >= s.length || s[i] == ')') break;
      if (_matchKeyword('or')) break;
      if (_matchKeyword('and')) _consumeKeyword('and');
      _skipSpaces();
      if (i >= s.length || s[i] == ')') break;
      if (_matchKeyword('or')) break;
      final rhs = _not();
      node = _And([node, rhs]);
    }
    return node;
  }

  _QueryNode _not() {
    if (_matchKeyword('not')) {
      _consumeKeyword('not');
      _skipSpaces();
      if (i >= s.length || s[i] == ')') return _Atom(''); // a dangling NOT: no operand, matches all
      return _Not(_not());
    }
    return _primary();
  }

  _QueryNode _primary() {
    _skipSpaces();
    if (i < s.length && s[i] == '(') {
      i++;
      final node = _or();
      _skipSpaces();
      if (i < s.length && s[i] == ')') i++;
      return node;
    }
    final atom = _readAtom();
    return _Atom(atom);
  }

  String _readAtom() {
    _skipSpaces();
    if (i < s.length && s[i] == '/') {
      // A regex literal only when a closing slash ends the atom (flag letters after it alone);
      // the body may hold spaces and parentheses. '/a/b' is a path, read whole below.
      var close = -1;
      for (var j = i + 1; j < s.length; j++) {
        if (s[j] == r'\') {
          j++;
        } else if (s[j] == '/') {
          close = j;
          break;
        }
      }
      if (close > i + 1) {
        var k = close + 1;
        while (k < s.length && 'imsx'.contains(s[k])) { k++; }
        if (k >= s.length || s[k].trim().isEmpty || s[k] == '(' || s[k] == ')') {
          final start = i;
          i = k;
          return s.substring(start, i).trim();
        }
      }
    }
    final start = i;
    while (i < s.length) {
      if (s[i] == '(' || s[i] == ')') break;
      if (s[i].trim().isEmpty) {
        int j = i;
        while (j < s.length && s[j].trim().isEmpty) { j++; }
        if (j >= s.length || s[j] == '(' || s[j] == ')') break;
        if (_isKeywordAt(j, 'or') || _isKeywordAt(j, 'and') || _isKeywordAt(j, 'not')) break;
        i++;
        continue;
      }
      i++;
    }
    return s.substring(start, i).trim();
  }
}