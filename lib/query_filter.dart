// Shared filter-query matcher used by every mode's text filter.
//
// Supports plain substrings, regular expressions, brace ranges
// (`TASK-{407..413}`), glob wildcards (`*`, `?`) and boolean composition
// (`OR`, `AND`, `NOT`, parentheses). See
// doc/implementation/task-mode-input-filter.md for the full syntax.

bool Function(String) compileQueryMatcher(String q) {
  final trimmed = q.trim();
  if (trimmed.isEmpty) return (_) => true;
  try {
    final parser = _QueryParser(trimmed);
    final node = parser.parse();
    return (text) => node.matches(text);
  } catch (_) {
    return (text) => text.contains(trimmed);
  }
}

abstract class _QueryNode {
  bool matches(String text);
}

class _Or extends _QueryNode {
  _Or(this.children);
  final List<_QueryNode> children;
  @override
  bool matches(String text) => children.any((c) => c.matches(text));
}

class _And extends _QueryNode {
  _And(this.children);
  final List<_QueryNode> children;
  @override
  bool matches(String text) => children.every((c) => c.matches(text));
}

class _Not extends _QueryNode {
  _Not(this.child);
  final _QueryNode child;
  @override
  bool matches(String text) => !child.matches(text);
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

  void _compile() {
    _compiled = true;
    var pattern = raw.trim();
    if (pattern.isEmpty) {
      _literal = '';
      return;
    }
    // Regex literal: /pattern/
    if (pattern.startsWith('/') && pattern.length > 2) {
      final last = pattern.lastIndexOf('/');
      if (last > 0) {
        final body = pattern.substring(1, last);
        try {
          _re = RegExp(body, caseSensitive: false);
          return;
        } catch (_) {}
      }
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
      final a = int.parse(rm.group(1)!);
      final b = int.parse(rm.group(2)!);
      final lo = a <= b ? a : b;
      final hi = a <= b ? b : a;
      final width = rm.group(1)!.length > rm.group(2)!.length ? rm.group(1)!.length : rm.group(2)!.length;
      final parts = <String>[];
      for (var n = lo; n <= hi; n++) {
        parts.add(n.toString().padLeft(width, '0'));
      }
      if (parts.length > 10000) return r'\d+';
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
      final start = i;
      i++; // opening slash
      while (i < s.length && s[i] != '/') {
        if (s[i] == '\\' && i + 1 < s.length) { i += 2; } else { i++; }
      }
      if (i < s.length) i++; // closing slash
      // optional flags
      while (i < s.length && 'imsx'.contains(s[i])) { i++; }
      return s.substring(start, i).trim();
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