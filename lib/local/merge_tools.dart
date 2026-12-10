import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;

import '../backend/models.dart';
import 'editors.dart' show startFailure;
import 'tool_finder.dart';

/// The merge view's outside tools (OpenSpec change `ops-merge-view`): Meld for one file's merge,
/// and Mergiraf for tier 2, a merge by syntax tree. Each works on copies of the file's three
/// sides, kept in the merge worktree's git dir (they go with it); the copies keep the file's name,
/// which is how the tools tell its language.
class MergeTools {
  const MergeTools(this.finder);

  final ToolFinder finder;

  static Future<Directory> _scratch(String path, String sub) async {
    final r = await Process.run('git', ['rev-parse', '--absolute-git-dir'], workingDirectory: path);
    final dir = Directory('${(r.stdout as String).trim()}/$sub');
    dir.createSync(recursive: true);
    return dir;
  }

  // Write the sides of [file] as base/ours/theirs copies under [dir]; returns their paths.
  static (String, String, String) _write(Directory dir, String file, MergeSides s) {
    final name = file.split('/').last;
    final out = <String>[];
    for (final (side, text) in [('base', s.base), ('ours', s.ours), ('theirs', s.theirs)]) {
      final f = File('${dir.path}/$side.$name')..writeAsStringSync(text);
      out.add(f.path);
    }
    return (out[0], out[1], out[2]);
  }

  /// Open [file]'s merge in Meld: ours | the base, merged by Meld | theirs, saved into the file
  /// (`meld --auto-merge --output=<file> <ours> <base> <theirs>`, as git's own mergetool setup for
  /// Meld does). The merge view trials (TASK-310, Meld 3.22) showed the older form, the file with
  /// git's markers in the middle, leaves the markers for the user to delete by hand; from the base
  /// Meld merges the changes it can itself (neighbouring YAML keys) and marks only real conflicts.
  /// Returns the error text, or null.
  Future<String?> openInMeld(String path, String file, MergeSides s) async {
    final meld = await finder.find(Tool.meld);
    if (meld == null) return 'Meld was not found; looked in ${Tool.meld.searched}';
    final (base, ours, theirs) = _write(await _scratch(path, 'ops-meld'), file, s);
    final target = '$path/$file';
    try {
      await Process.start(meld, ['--auto-merge', '--output=$target', ours, base, theirs], workingDirectory: path, mode: ProcessStartMode.detached);
      return null;
    } on ProcessException catch (e) {
      return startFailure('the merge tool', meld, e);
    }
  }

  /// Tier 2: Mergiraf's merge of [file]'s three sides, the whole file, or null when Mergiraf is
  /// not found, does not know the file type or fails (said in the debug log only).
  Future<String?> structural(String path, String file, MergeSides s) async {
    final mergiraf = await finder.find(Tool.mergiraf);
    if (mergiraf == null) return null;
    final dir = await _scratch(path, 'ops-mergiraf');
    final (base, ours, theirs) = _write(dir, file, s);
    final out = '${dir.path}/result.${file.split('/').last}';
    // `-p`: the path git would pass (%P), which names the language; exit 1 means conflicts remain
    final r = await Process.run(mergiraf, ['merge', base, ours, theirs, '-p', file, '-o', out], workingDirectory: path);
    final f = File(out);
    if ((r.exitCode != 0 && r.exitCode != 1) || !f.existsSync()) {
      debugPrint('mergiraf: $file: exit ${r.exitCode} ${r.stderr}');
      return null;
    }
    return f.readAsStringSync();
  }
}
