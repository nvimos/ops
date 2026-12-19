part of 'browser.dart';

// Query matcher for the Tasks mode filter: plain substrings, regex, glob wildcards,
// brace ranges (`TASK-{407..413}`) and boolean `OR` / `AND` / `NOT` with parentheses.
//
// Kept in its own file so browser.dart stays readable.

bool Function(String) compileTaskQueryMatcher(String q) {
  final trimmed = q.trim();
  if (trimmed.isEmpty) return (_) => true;
  try {
    final parser = _TaskQueryParser(trimmed);
    final node = parser.parse();
    return (text) => node.matches(text);
  } catch (_) {
    return (text) => text.contains(trimmed);
  }
}

// Re-export under the name browser.dart calls.
bool Function(String) _compileQueryMatcher(String q) => compileTaskQueryMatcher(q);

abstract class _TaskQueryNode {
  bool matches(String text);
}

class _TqOr extends _TaskQueryNode {
  _TqOr(this.children);
  final List<_TaskQueryNode> children;
  @override
  bool matches(String text) => children.any((c) => c.matches(text));
}

class _TqAnd extends _TaskQueryNode {
  _TqAnd(this.children);
  final List<_TaskQueryNode> children;
  @override
  bool matches(String text) => children.every((c) => c.matches(text));
}

class _TqNot extends _TaskQueryNode {
  _TqNot(this.child);
  final _TaskQueryNode child;
  @override
  bool matches(String text) => !child.matches(text);
}

class _TqAtom extends _TaskQueryNode {
  _TqAtom(this.raw);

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
    pattern = _expandTaskBraces(pattern);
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
    if (_hasTaskRegexMeta(pattern)) {
      try {
        _re = RegExp(pattern, caseSensitive: false);
        return;
      } catch (_) {}
    }
    _literal = pattern;
  }
}

String _expandTaskBraces(String s) {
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

bool _hasTaskRegexMeta(String s) {
  return RegExp(r'[\\\[\](){}|^$+*?]').hasMatch(s);
}

class _TaskQueryParser {
  _TaskQueryParser(this.s);
  final String s;
  int i = 0;

  _TaskQueryNode parse() {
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

  _TaskQueryNode _or() {
    var node = _and();
    while (true) {
      if (!_matchKeyword('or')) break;
      _consumeKeyword('or');
      final rhs = _and();
      node = _TqOr([node, rhs]);
    }
    return node;
  }

  _TaskQueryNode _and() {
    var node = _not();
    while (true) {
      _skipSpaces();
      if (i >= s.length || s[i] == ')') break;
      if (_matchKeyword('or')) break;
      if (_matchKeyword('and')) _consumeKeyword('and');
      // implicit AND: only if another primary follows
      _skipSpaces();
      if (i >= s.length || s[i] == ')') break;
      if (_matchKeyword('or')) break;
      final rhs = _not();
      node = _TqAnd([node, rhs]);
    }
    return node;
  }

  _TaskQueryNode _not() {
    if (_matchKeyword('not')) {
      _consumeKeyword('not');
      return _TqNot(_not());
    }
    return _primary();
  }

  _TaskQueryNode _primary() {
    _skipSpaces();
    if (i < s.length && s[i] == '(') {
      i++;
      final node = _or();
      _skipSpaces();
      if (i < s.length && s[i] == ')') i++;
      return node;
    }
    final atom = _readAtom();
    return _TqAtom(atom);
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