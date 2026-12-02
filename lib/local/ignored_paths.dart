import 'dart:async';

/// What git ignores in a repository's working tree, held as a set so the watcher can ask for every
/// event without a git call (TASK-250). [reload] asks git again (`git ls-files --others --ignored
/// --exclude-standard --directory`): once at the start, and when a `.gitignore` changes. Until the
/// first answer nothing counts as ignored.
class IgnoredPaths {
  IgnoredPaths(this._list);

  /// Lists the ignored paths, repo-relative with forward slashes; a whole ignored folder ends in `/`.
  final Future<List<String>> Function() _list;

  Set<String> _set = const {};
  Future<void>? _loading;
  bool _again = false;

  /// Whether [rel] is ignored: listed itself, or inside a listed folder.
  bool contains(String rel) {
    if (_set.isEmpty) return false;
    if (_set.contains(rel) || _set.contains('$rel/')) return true;
    for (var i = rel.indexOf('/'); i >= 0; i = rel.indexOf('/', i + 1)) {
      if (_set.contains(rel.substring(0, i + 1))) return true;
    }
    return false;
  }

  /// Reads the list again. A call while one runs makes one more run after it, not one per call.
  Future<void> reload() {
    if (_loading != null) {
      _again = true;
      return _loading!;
    }
    return _loading = _run();
  }

  Future<void> _run() async {
    do {
      _again = false;
      try {
        _set = (await _list()).toSet();
      } catch (_) {
        // not a repository any more, git missing: keep the last answer
      }
    } while (_again);
    _loading = null;
  }

  /// `git ls-files -z` output: NUL-separated paths.
  static List<String> parse(String out) => out.split('\u0000').where((p) => p.isNotEmpty).toList();

  /// Whether a burst of [paths] touches an ignore rule, so the list may be stale.
  static bool touchesRules(Iterable<String> paths) =>
      paths.any((p) => p == '.gitignore' || p.endsWith('/.gitignore'));
}
