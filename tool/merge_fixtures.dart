// Throwaway repositories with merge conflicts made on purpose, for trying the merge view
// (OpenSpec change ops-merge-view-trials, TASK-310). Each fixture is a repository with `main` and a
// `feature` branch that conflict in one known way, plus `expected/<file>`: the right result, written
// by hand, outside the repository.
//
//   dart run tool/merge_fixtures.dart <folder> [name ...]
//
// <folder> must be under %TEMP% (or the system temp folder); it is emptied first. Without names, all
// fixtures. The repositories set core.fsmonitor=false, so no git daemon outlives them.
import 'dart:io';

class Fixture {
  const Fixture(this.name, this.what, this.base, this.ours, this.theirs, this.expected, {this.needs = ''});

  final String name;
  final String what;

  /// What the right result needs beyond the view's buttons ('' = the buttons reach it): a
  /// structural merge (Mergiraf) or a hand edit.
  final String needs;

  /// file path -> text; a missing path on one side means the file is deleted there.
  final Map<String, String> base;
  final Map<String, String> ours;
  final Map<String, String> theirs;

  /// The right merge, per file; a missing path means the file is gone after the merge.
  final Map<String, String> expected;
}

String lines(List<String> l) => '${l.join('\n')}\n';

final fixtures = <Fixture>[
  Fixture('same-line', 'both sides change the same line',
      {'probe.dart': lines(['const a = 1;', 'const version = 3;', 'const b = 2;'])},
      {'probe.dart': lines(['const a = 1;', 'const version = 4;', 'const b = 2;'])},
      {'probe.dart': lines(['const a = 1;', 'const version = 5;', 'const b = 2;'])},
      {'probe.dart': lines(['const a = 1;', 'const version = 5;', 'const b = 2;'])}),
  Fixture('both-add', 'both sides add a getter at the same spot; both stay',
      {'model.dart': lines(['class M {', '  int a = 0;', '}'])},
      {'model.dart': lines(['class M {', '  int a = 0;', '  int get twice => a * 2;', '}'])},
      {'model.dart': lines(['class M {', '  int a = 0;', '  bool get zero => a == 0;', '}'])},
      {'model.dart': lines(['class M {', '  int a = 0;', '  int get twice => a * 2;', '  bool get zero => a == 0;', '}'])}),
  Fixture('change-delete', 'ours changes a line theirs deletes; the change wins',
      {'notes.md': lines(['# Notes', 'keep me', 'old line', 'end'])},
      {'notes.md': lines(['# Notes', 'keep me', 'new line', 'end'])},
      {'notes.md': lines(['# Notes', 'keep me', 'end'])},
      {'notes.md': lines(['# Notes', 'keep me', 'new line', 'end'])}),
  Fixture('adjacent', 'ours changes b and d, theirs d: diff3 makes one region of b..d',
      {'list.txt': lines(['a', 'b', 'd', 'e'])},
      {'list.txt': lines(['a', 'B', 'd1', 'e'])},
      {'list.txt': lines(['a', 'b', 'd2', 'e'])},
      {'list.txt': lines(['a', 'B', 'd1', 'd2', 'e'])}),
  Fixture('apart', 'a safe change and a conflict kept apart by an unchanged line',
      {'list.txt': lines(['a', 'b', 'c', 'd', 'e'])},
      {'list.txt': lines(['a', 'B', 'c', 'd1', 'e'])},
      {'list.txt': lines(['a', 'b', 'c', 'd2', 'e'])},
      {'list.txt': lines(['a', 'B', 'c', 'd1', 'd2', 'e'])}),
  Fixture('delete-edit', 'theirs deletes a file ours edits; the edit is kept',
      {'gone.txt': lines(['one', 'two'])},
      {'gone.txt': lines(['one', 'two', 'three'])},
      {},
      {'gone.txt': lines(['one', 'two', 'three'])}),
  // The right result keeps both changes: ours' line endings and theirs' B (Mergiraf's answer; the
  // first version of this fixture expected LF, which drops ours' change).
  Fixture('crlf', 'the same text, CRLF on one side, a real change on the other',
      {'win.txt': 'a\nb\nc\n'},
      {'win.txt': 'a\r\nb\r\nc\r\n'},
      {'win.txt': 'a\nB\nc\n'},
      {'win.txt': 'a\r\nB\r\nc\r\n'}),
  Fixture('yaml', 'neighbouring YAML keys: ours changes width and adds font, theirs changes theme',
      {'config.yaml': lines(['name: ops', 'width: 80', 'theme: dark'])},
      {'config.yaml': lines(['name: ops', 'width: 100', 'theme: dark', 'font: mono'])},
      {'config.yaml': lines(['name: ops', 'width: 80', 'theme: light'])},
      {'config.yaml': lines(['name: ops', 'width: 100', 'theme: light', 'font: mono'])}),
  Fixture('json', 'both add a key at the end of a JSON object (the comma)',
      {'data.json': lines(['{', '  "a": 1', '}'])},
      {'data.json': lines(['{', '  "a": 1,', '  "b": 2', '}'])},
      {'data.json': lines(['{', '  "a": 1,', '  "c": 3', '}'])},
      {'data.json': lines(['{', '  "a": 1,', '  "b": 2,', '  "c": 3', '}'])},
      needs: 'the comma after "b": 2: Mergiraf or a hand edit'),
  Fixture('far-apart', 'a long file with two conflicts 300 lines apart',
      {'long.txt': lines([for (var i = 0; i < 400; i++) 'line $i'])},
      {'long.txt': lines([for (var i = 0; i < 400; i++) i == 50 ? 'ours 50' : i == 350 ? 'ours 350' : 'line $i'])},
      {'long.txt': lines([for (var i = 0; i < 400; i++) i == 50 ? 'theirs 50' : i == 350 ? 'theirs 350' : 'line $i'])},
      {'long.txt': lines([for (var i = 0; i < 400; i++) i == 50 ? 'theirs 50' : i == 350 ? 'ours 350' : 'line $i'])}),
  Fixture('several-files', 'three files: one conflict, one safe on each side',
      {'a.txt': lines(['x']), 'b.txt': lines(['y']), 'c.txt': lines(['z'])},
      {'a.txt': lines(['x ours']), 'b.txt': lines(['y ours']), 'c.txt': lines(['z'])},
      {'a.txt': lines(['x theirs']), 'b.txt': lines(['y']), 'c.txt': lines(['z theirs'])},
      {'a.txt': lines(['x ours', 'x theirs']), 'b.txt': lines(['y ours']), 'c.txt': lines(['z theirs'])}),
  // Round 2: cases Vibe (Mistral) proposed as likely to break a merge view, 2026-12-10.
  Fixture('repeated-lines', 'the same line five times: ours deletes the third, theirs the fourth',
      {'rep.txt': lines(['head', 'x', 'x', 'x', 'x', 'x', 'tail'])},
      {'rep.txt': lines(['head', 'x', 'x', 'x', 'x', 'tail'])},
      {'rep.txt': lines(['head', 'x', 'x', 'x', 'x', 'tail'])},
      {'rep.txt': lines(['head', 'x', 'x', 'x', 'x', 'tail'])}),
  Fixture('delete-vs-insert', 'ours deletes a line, theirs inserts two before it',
      {'ins.txt': lines(['a', 'n', 'z'])},
      {'ins.txt': lines(['a', 'z'])},
      {'ins.txt': lines(['a', 'new1', 'new2', 'n', 'z'])},
      {'ins.txt': lines(['a', 'new1', 'new2', 'z'])}),
  Fixture('add-add', 'both add the same new file with different text (no base)',
      {'keep.txt': lines(['k'])},
      {'keep.txt': lines(['k']), 'new.txt': lines(['ours new'])},
      {'keep.txt': lines(['k']), 'new.txt': lines(['theirs new'])},
      {'keep.txt': lines(['k']), 'new.txt': lines(['ours new', 'theirs new'])}),
  Fixture('literal-markers', 'the file holds conflict markers as text (a test fixture); both edit near them',
      {'fixture.txt': lines(['before', '<<<<<<< HEAD', 'sample', '>>>>>>> other', 'after'])},
      {'fixture.txt': lines(['before ours', '<<<<<<< HEAD', 'sample', '>>>>>>> other', 'after'])},
      {'fixture.txt': lines(['before theirs', '<<<<<<< HEAD', 'sample', '>>>>>>> other', 'after'])},
      {'fixture.txt': lines(['before ours', 'before theirs', '<<<<<<< HEAD', 'sample', '>>>>>>> other', 'after'])}),
  Fixture('eof-both', 'ours drops the final newline and adds y, theirs appends z',
      {'eof.txt': 'x\n'},
      {'eof.txt': 'x\ny'},
      {'eof.txt': 'x\nz\n'},
      {'eof.txt': 'x\ny\nz'}),
  Fixture('split-line', 'ours splits a condition over two lines, theirs renames b to c',
      {'cond.dart': lines(['if (a && b) {', '  go();', '}'])},
      {'cond.dart': lines(['if (a', '    && b) {', '  go();', '}'])},
      {'cond.dart': lines(['if (a && c) {', '  go();', '}'])},
      {'cond.dart': lines(['if (a', '    && c) {', '  go();', '}'])},
      needs: 'a semantic merge: Mergiraf or a hand edit'),
  Fixture('no-final-newline','theirs drops the final newline and changes the last line',
      {'end.txt': 'a\nb\n'},
      {'end.txt': 'a1\nb\n'},
      {'end.txt': 'a\nb2'},
      {'end.txt': 'a1\nb2'}),
];

Future<void> git(String dir, List<String> args) async {
  final r = await Process.run('git', ['-c', 'core.fsmonitor=false', '-c', 'core.autocrlf=false', ...args],
      workingDirectory: dir);
  if (r.exitCode != 0) throw 'git ${args.join(' ')} in $dir: ${r.stderr}';
}

Future<void> put(String dir, Map<String, String> files, Map<String, String> before) async {
  for (final p in before.keys) {
    if (!files.containsKey(p)) await git(dir, ['rm', '-q', p]);
  }
  for (final e in files.entries) {
    final f = File('$dir/${e.key}');
    await f.parent.create(recursive: true);
    await f.writeAsString(e.value);
  }
  await git(dir, ['add', '-A']);
}

Future<void> build(Fixture f, String root) async {
  final dir = '$root/${f.name}';
  await Directory(dir).create(recursive: true);
  await git(dir, ['init', '-q', '-b', 'main']);
  await git(dir, ['config', 'user.name', 'Fixture']);
  await git(dir, ['config', 'user.email', 'fixture@example.invalid']);
  await git(dir, ['config', 'core.fsmonitor', 'false']);
  await git(dir, ['config', 'core.autocrlf', 'false']);
  await put(dir, f.base, const {});
  await git(dir, ['commit', '-q', '-m', 'base: ${f.what}']);
  await git(dir, ['checkout', '-q', '-b', 'feature']);
  await put(dir, f.theirs, f.base);
  await git(dir, ['commit', '-q', '-m', 'feature side']);
  await git(dir, ['checkout', '-q', 'main']);
  await put(dir, f.ours, f.base);
  await git(dir, ['commit', '-q', '-m', 'main side']);
  final exp = '$root/${f.name}.expected';
  for (final e in f.expected.entries) {
    final file = File('$exp/${e.key}');
    await file.parent.create(recursive: true);
    await file.writeAsString(e.value);
  }
  await File('$exp/WHAT.txt').writeAsString('${f.what}\nmerge feature into main\n');
}

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: dart run tool/merge_fixtures.dart <folder under temp> [name ...]');
    exit(2);
  }
  final root = Directory(args.first).absolute.path.replaceAll('\\', '/');
  final temp = Directory.systemTemp.absolute.path.replaceAll('\\', '/').toLowerCase();
  if (!root.toLowerCase().startsWith(temp)) {
    stderr.writeln('refused: $root is not under $temp');
    exit(2);
  }
  final dir = Directory(root);
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  final names = args.skip(1).toSet();
  final pick = names.isEmpty ? fixtures : fixtures.where((f) => names.contains(f.name)).toList();
  final width = pick.map((f) => f.name.length).fold(0, (a, b) => a > b ? a : b);
  for (final f in pick) {
    await build(f, root);
    stdout.writeln('${'made'.padLeft(4)} ${f.name.padRight(width)} $root/${f.name}');
  }
}
