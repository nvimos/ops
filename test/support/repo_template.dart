import 'dart:io';

import 'temp_dirs.dart';

/// Fixture repositories are built once per test file (each file is its own test process) and copied
/// for every use: copying takes a fraction of the git processes that building takes.
///
/// A copy has the template's commits, so two copies share hashes and commit times, and a commit may
/// be minutes old when a test gets it. No test may depend on either.
final _templates = <String, List<Directory>>{};

/// Fresh copies of the folders that [build] fills, one per entry of [prefixes] (the copy's temp
/// folder prefix). [build] runs on the first call for [key] only. Paths of the template folders in
/// a copy's git files (remote URLs) point at the matching copy. Templates and copies go through
/// [keepForCleanup].
Future<List<Directory>> copiesOf(String key, List<String> prefixes, Future<void> Function(List<Directory>) build) async {
  var template = _templates[key];
  if (template == null || !template.first.existsSync()) {
    template = [for (final _ in prefixes) await _temp('nvimos_template_')];
    await build(template);
    _templates[key] = template;
  }
  final copies = [for (final p in prefixes) await _temp(p)];
  for (var i = 0; i < copies.length; i++) {
    _copyTree(template[i], copies[i]);
  }
  for (final copy in copies) {
    _repoint(copy, template, copies);
    await _refreshIndex(copy);
  }
  return copies;
}

/// Add [settings] (`section.key`) to the config of the repository in [dir], without a `git config`
/// process each. A later value wins over an earlier one, as with `git config`.
void writeConfig(Directory dir, Map<String, String> settings) {
  final text = StringBuffer();
  for (final e in settings.entries) {
    final dot = e.key.indexOf('.');
    text.write('[${e.key.substring(0, dot)}]\n\t${e.key.substring(dot + 1)} = ${e.value}\n');
  }
  File('${dir.path}/.git/config').writeAsStringSync('$text', mode: FileMode.append, flush: true);
}

/// Who the test repositories commit as, and what keeps them the same on every machine: no fsmonitor
/// daemon per repository, and files come back from git as the test wrote them (the GitHub Windows
/// runner sets core.autocrlf=true system-wide).
const testRepoConfig = {
  'user.name': 'Testies Cohones',
  'user.email': 'testies@example.com',
  'core.fsmonitor': 'false',
  'core.autocrlf': 'false',
};

Future<Directory> _temp(String prefix) async => keepForCleanup(await Directory.systemTemp.createTemp(prefix));

void _copyTree(Directory from, Directory to) {
  for (final e in from.listSync(followLinks: false)) {
    // a lock belongs to a git still at work (background maintenance) and may be gone before the copy
    if (e.path.endsWith('.lock')) continue;
    final target = '${to.path}${e.path.substring(from.path.length)}';
    if (e is Directory) {
      _copyTree(e, Directory(target)..createSync());
    } else if (e is File) {
      e.copySync(target);
    } else {
      throw StateError('a template repository holds no links: ${e.path}');
    }
  }
}

/// Remote URLs and FETCH_HEAD name other folders by their full path.
void _repoint(Directory copy, List<Directory> template, List<Directory> copies) {
  // git writes a Windows path as it is, with forward slashes, or escaped in a config value
  List<String> forms(Directory d) => [d.path.replaceAll(r'\', r'\\'), d.path, d.path.replaceAll(r'\', '/')];
  for (final name in ['.git/config', '.git/FETCH_HEAD', 'config']) {
    final file = File('${copy.path}/$name');
    if (!file.existsSync()) continue;
    var text = file.readAsStringSync();
    if (!text.contains('nvimos_template_')) continue;
    for (var i = 0; i < template.length; i++) {
      final from = forms(template[i]), to = forms(copies[i]);
      for (var f = 0; f < from.length; f++) {
        text = text.replaceAll(from[f], to[f]);
      }
    }
    if (text.contains('nvimos_template_')) throw StateError('a template path is left in ${file.path}:\n$text');
    file.writeAsStringSync(text);
  }
}

/// The index remembers each file's times and identity, which a copy does not keep: without this the
/// first `git status` of a test would rewrite the index, which a fresh repository never does.
Future<void> _refreshIndex(Directory copy) async {
  if (!File('${copy.path}/.git/index').existsSync()) return;
  final r = await Process.run('git', ['-c', 'core.fsmonitor=false', 'update-index', '-q', '--refresh'],
      workingDirectory: copy.path);
  if (r.exitCode != 0) throw StateError('git update-index --refresh: ${r.stderr}');
}
