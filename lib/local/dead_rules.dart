/// Which lines of a `.gitignore` can never have an effect, decided from the rules alone.
///
/// Git applies the last rule that matches a path, and it never looks inside an excluded folder. From
/// that, three shapes are certain without asking git:
///
/// * a negation inside a folder an exclusion covers, in the same file (before or after it) or in a
///   file above: git does not look inside the folder, so nothing below it can be re-included
/// * a negation that re-includes nothing, because no rule above it excludes its path: a Flip left
///   such a line behind
/// * a line that repeats an earlier one, when no rule in between could give the repeat a different
///   outcome
///
/// Anything that cannot be told for certain is left alone: a pattern with a character class, a
/// negation that reaches wider than its literal leading folders, a duplicate with a negation between
/// the two. A wrongly struck line is worse than a missing mark.
library;

/// One ignore file the check reads: the repo-relative folder it sits in (`''` at the root) and its
/// lines, as written.
class IgnoreRuleFile {
  const IgnoreRuleFile({required this.dir, required this.lines});

  final String dir;
  final List<String> lines;
}

/// The dead-rule check over one ignore file.
class DeadRules {
  /// For every line of [lines] (the file in folder [dir]) the reason it can never have an effect, or
  /// null; the result has one entry per line. [above] holds the files that govern [dir], in the
  /// order git reads them: the `.git/info/exclude` first, then the `.gitignore` files from the root
  /// down to the one just above the file.
  static List<String?> analyse({
    required String dir,
    required List<String> lines,
    List<IgnoreRuleFile> above = const [],
  }) {
    final file = <_Rule>[];
    for (var i = 0; i < lines.length; i++) {
      final rule = _Rule.parse(lines[i], i + 1, dir);
      if (rule != null) file.add(rule);
    }
    final outer = <_Rule>[];
    for (final source in above) {
      for (var i = 0; i < source.lines.length; i++) {
        final rule = _Rule.parse(source.lines[i], i + 1, source.dir);
        if (rule != null) outer.add(rule);
      }
    }
    final dead = List<String?>.filled(lines.length, null);
    for (final rule in file) {
      final reason = _reason(rule, file, outer);
      if (reason != null) dead[rule.line - 1] = reason;
    }
    return dead;
  }

  static String? _reason(_Rule rule, List<_Rule> file, List<_Rule> outer) {
    if (rule.negation) {
      final folder = _excludedFolder(rule, file, outer);
      if (folder != null) return 'git never looks inside $folder, so this cannot re-include anything';
      final above = [...outer, for (final other in file) if (other.line < rule.line) other];
      if (_nothingExcludes(rule, above)) return 'nothing above excludes this';
    }
    return _repeated(rule, file);
  }

  /// The nearest folder a match of [rule] lies in that stays excluded, written the way the file
  /// names it (`build/`), or null. A folder is excluded when the last rule that matches it, in the
  /// order git reads them, is an exclusion: a negation of the folder itself brings it back.
  static String? _excludedFolder(_Rule rule, List<_Rule> file, List<_Rule> outer) {
    for (final folder in rule.folders) {
      final path = _join(rule.dir, folder);
      _Rule? last;
      for (final other in [...outer, ...file]) {
        if (other.pattern == null) continue;
        final target = _under(path, other.dir);
        if (target != null && other.matchesFolder(target)) last = other;
      }
      if (last != null && !last.negation) return '$folder/';
    }
    return null;
  }

  /// True when no rule in [above] can exclude the path [rule] names, or anything between it and the
  /// top: then the negation re-includes nothing. False when it cannot be told.
  static bool _nothingExcludes(_Rule rule, List<_Rule> above) {
    final exclusions = [for (final other in above) if (!other.negation) other];
    if (exclusions.isEmpty) return true;
    final literal = rule.literal;
    if (literal == null) return false;
    final path = _join(rule.dir, literal);
    for (final other in exclusions) {
      if (other.pattern == null) return false; // a shape this check does not read: no proof
      final target = _under(path, other.dir);
      if (target == null) continue;
      if (other.matchesFile(target)) return false;
      for (final folder in _foldersOf(target, self: rule.dirOnly)) {
        if (other.matchesFolder(folder)) return false;
      }
    }
    return true;
  }

  /// The reason a line that repeats an earlier one is dead, when no rule in between changes what it
  /// does. A repeat of a negation is only dead with nothing at all in between: an exclusion between
  /// the two gives the second one something to re-include. An exclusion repeated with only other
  /// exclusions in between excludes the same paths either way.
  static String? _repeated(_Rule rule, List<_Rule> file) {
    _Rule? first;
    for (final other in file) {
      if (other.line >= rule.line) break;
      if (other.text == rule.text) first = other;
    }
    if (first == null) return null;
    final between = [for (final other in file) if (other.line > first.line && other.line < rule.line) other];
    if (between.isEmpty) return 'the same rule is on line ${first.line}';
    if (!rule.negation && between.every((other) => !other.negation)) return 'the same rule is on line ${first.line}';
    return null;
  }

  /// The folders above [path]: every prefix that ends at a separator, and [path] itself when [self].
  static List<String> _foldersOf(String path, {required bool self}) {
    final parts = path.split('/');
    return [
      for (var i = 1; i < parts.length; i++) parts.take(i).join('/'),
      if (self) path,
    ];
  }
}

/// One line of an ignore file, read the way git reads it.
class _Rule {
  _Rule({
    required this.text,
    required this.line,
    required this.dir,
    required this.negation,
    required this.dirOnly,
    required this.body,
    required this.anchored,
  }) : pattern = _compile(body);

  /// The line as written, without the trailing spaces git drops.
  final String text;

  /// Its number in its own file, 1-based.
  final int line;

  /// The folder of its file, repo-relative.
  final String dir;

  final bool negation;

  /// A trailing slash: the pattern names folders only.
  final bool dirOnly;

  /// The pattern without a leading or trailing slash.
  final String body;

  /// Names a path under [dir] (it holds a slash), not a name at any depth.
  final bool anchored;

  /// Null for a shape this check does not read (a character class).
  final RegExp? pattern;

  /// The one path this line names under [dir], when it names exactly one; null otherwise.
  String? get literal => anchored && pattern != null && !_wildcard(body) ? body : null;

  /// The folders a match of this line lies in, relative to [dir], outermost first: every leading
  /// folder of the pattern while it stays literal. A folder the pattern names itself is not one of
  /// them: a negation of a folder brings that folder back, so it is not dead.
  List<String> get folders {
    if (!anchored) return const [];
    final parts = body.split('/');
    final out = <String>[];
    for (var i = 0; i < parts.length - 1; i++) {
      if (_wildcard(parts[i])) break;
      out.add(parts.take(i + 1).join('/'));
    }
    return out;
  }

  /// A file path (relative to [dir]) this line covers.
  bool matchesFile(String path) => !dirOnly && _hit(path);

  /// A folder path (relative to [dir]) this line covers.
  bool matchesFolder(String folder) => _hit(folder);

  bool _hit(String path) {
    final re = pattern;
    if (re == null) return false;
    if (anchored) return re.hasMatch(path);
    final name = path.contains('/') ? path.substring(path.lastIndexOf('/') + 1) : path;
    return re.hasMatch(name);
  }

  static _Rule? parse(String line, int number, String dir) {
    var text = _dropTrailingSpaces(line);
    if (text.isEmpty || text.startsWith('#')) return null;
    var negation = false;
    if (text.startsWith('!')) {
      negation = true;
      text = text.substring(1);
    }
    var dirOnly = false;
    while (text.endsWith('/')) {
      dirOnly = true;
      text = text.substring(0, text.length - 1);
    }
    if (text.isEmpty) return null;
    final anchored = text.contains('/');
    final body = anchored && text.startsWith('/') ? text.substring(1) : text;
    if (body.isEmpty) return null;
    return _Rule(text: line, line: number, dir: dir, negation: negation, dirOnly: dirOnly, body: body, anchored: anchored);
  }

  /// Trailing spaces mean nothing to git unless a backslash keeps them, so `a ` is `a` but `a\ ` is a
  /// name that ends with a space.
  static String _dropTrailingSpaces(String line) {
    var end = line.length;
    while (end > 0 && line[end - 1] == ' ') {
      var slashes = 0;
      for (var i = end - 2; i >= 0 && line[i] == '\\'; i--) {
        slashes++;
      }
      if (slashes.isOdd) break;
      end--;
    }
    return line.substring(0, end);
  }

  /// The pattern as an anchored regular expression; `**` keeps git's meaning. Null for a character
  /// class, which this check does not read.
  static RegExp? _compile(String body) {
    final out = StringBuffer('^');
    for (var i = 0; i < body.length; i++) {
      final char = body[i];
      if (char == '\\' && i + 1 < body.length) {
        i++;
        out.write(RegExp.escape(body[i]));
        continue;
      }
      if (char == '*') {
        if (i + 1 < body.length && body[i + 1] == '*') {
          i++;
          if (i + 1 < body.length && body[i + 1] == '/') {
            i++;
            out.write(r'(?:[^/]+/)*');
          } else {
            out.write('.*');
          }
          continue;
        }
        out.write(r'[^/]*');
        continue;
      }
      if (char == '?') {
        out.write(r'[^/]');
        continue;
      }
      if (char == '[') return null;
      out.write(RegExp.escape(char));
    }
    out.write(r'$');
    return RegExp(out.toString());
  }

  static bool _wildcard(String text) {
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (char == '\\') {
        i++;
        continue;
      }
      if (char == '*' || char == '?' || char == '[') return true;
    }
    return false;
  }
}

/// [path] under [dir], repo-relative.
String _join(String dir, String path) => dir.isEmpty ? path : '$dir/$path';

/// [path], repo-relative, as it reads from [dir]; null when it is not below [dir].
String? _under(String path, String dir) {
  if (dir.isEmpty) return path;
  final prefix = '$dir/';
  return path.startsWith(prefix) ? path.substring(prefix.length) : null;
}
