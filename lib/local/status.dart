/// The `git status --porcelain=v1 -z` model.
///
/// One call feeds everything the app shows: each entry becomes one or two
/// rows, because a file can be staged and changed at the same time.
library;

/// Where a row sits in the list.
enum Section { conflicts, staged, changed, untracked }

/// One line of the list: a path, the section it belongs to, and the two
/// porcelain columns it came from.
class StatusRow {
  StatusRow({
    required this.section,
    required this.path,
    required this.code,
    this.origPath,
  });

  final Section section;

  /// Path relative to the repository root, as git prints it (forward slashes).
  final String path;

  /// The previous path of a rename or copy, when git reported one.
  final String? origPath;

  /// The two porcelain columns, for the row's side only (`M `, ` M`, `??`, `UU`).
  final String code;

  @override
  String toString() => '${section.name} ${code.trim()} $path';
}

/// Codes that mean a merge conflict, whatever side they are on.
const _conflictCodes = {'DD', 'AU', 'UD', 'UA', 'DU', 'AA', 'UU'};

/// Parses the NUL-separated output of
/// `git status --porcelain=v1 -z --untracked-files=all --find-renames`.
///
/// Ignored entries (`!!`) are dropped: the app never lists them.
List<StatusRow> parseStatusZ(String raw) {
  final rows = <StatusRow>[];
  if (raw.isEmpty) return rows;
  final tokens = raw.split('\u0000');
  for (var i = 0; i < tokens.length; i++) {
    final record = tokens[i];
    if (record.length < 4) continue; // "XY p" is the shortest real record
    final x = record[0];
    final y = record[1];
    final code = '$x$y';
    final path = record.substring(3);

    String? origPath;
    if (x == 'R' || x == 'C' || y == 'R' || y == 'C') {
      // -z puts the rename source in the next token, after the new path.
      if (i + 1 < tokens.length) {
        origPath = tokens[++i];
      }
    }

    if (code == '!!') continue;

    if (code == '??') {
      rows.add(StatusRow(section: Section.untracked, path: path, code: code));
      continue;
    }

    if (_conflictCodes.contains(code)) {
      rows.add(StatusRow(
        section: Section.conflicts,
        path: path,
        code: code,
        origPath: origPath,
      ));
      continue;
    }

    if (x != ' ' && x != '?') {
      rows.add(StatusRow(
        section: Section.staged,
        path: path,
        code: code,
        origPath: x == 'R' || x == 'C' ? origPath : null,
      ));
    }
    if (y != ' ' && y != '?') {
      rows.add(StatusRow(
        section: Section.changed,
        path: path,
        code: code,
        origPath: y == 'R' || y == 'C' ? origPath : null,
      ));
    }
  }
  return rows;
}
