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

// Four small made-up projects, so a fixture is recognised at a glance (the user, 2026-12-10): a todo
// app (todo.dart, todo.txt, pubspec), a bakery's website (html, _config.yml, hours), a backup script
// (backup.sh, cleanup.sh) and a CI setup (ci.yml). main is "ours", feature is "theirs".
final fixtures = <Fixture>[
  Fixture('same-line', 'todo app: both bump the version on the same line',
      {'pubspec.yaml': lines(['name: todo', 'version: 1.3.0', 'sdk: ^3.5.0'])},
      {'pubspec.yaml': lines(['name: todo', 'version: 1.4.0', 'sdk: ^3.5.0'])},
      {'pubspec.yaml': lines(['name: todo', 'version: 1.5.0', 'sdk: ^3.5.0'])},
      {'pubspec.yaml': lines(['name: todo', 'version: 1.5.0', 'sdk: ^3.5.0'])}),
  Fixture('both-add', 'todo app: both add a method at the same spot; both stay',
      {'todo.dart': lines(['class Todo {', '  bool done = false;', '}'])},
      {'todo.dart': lines(['class Todo {', '  bool done = false;', '  void toggle() => done = !done;', '}'])},
      {'todo.dart': lines(['class Todo {', '  bool done = false;', '  bool get open => !done;', '}'])},
      {'todo.dart': lines(['class Todo {', '  bool done = false;', '  void toggle() => done = !done;', '  bool get open => !done;', '}'])}),
  Fixture('change-delete', 'bakery site: main changes the phone, feature drops it; the change wins',
      {'README.md': lines(['# Bakery', 'Open Mon-Fri', 'Call 555-0100', 'Thanks!'])},
      {'README.md': lines(['# Bakery', 'Open Mon-Fri', 'Call 555-0199', 'Thanks!'])},
      {'README.md': lines(['# Bakery', 'Open Mon-Fri', 'Thanks!'])},
      {'README.md': lines(['# Bakery', 'Open Mon-Fri', 'Call 555-0199', 'Thanks!'])}),
  Fixture('adjacent', 'backup script: main changes the source and the target, feature the target: one region',
      {'backup.sh': lines(['set -e', 'src=~/docs', 'rsync -a \$src /mnt/old', 'echo done'])},
      {'backup.sh': lines(['set -e', 'src=~/work', 'rsync -a \$src /mnt/nas', 'echo done'])},
      {'backup.sh': lines(['set -e', 'src=~/docs', 'rsync -a \$src /mnt/usb', 'echo done'])},
      {'backup.sh': lines(['set -e', 'src=~/work', 'rsync -a \$src /mnt/nas', 'rsync -a \$src /mnt/usb', 'echo done'])}),
  Fixture('apart', 'CI: a safe runner bump and a conflict on the test step, one line apart',
      {'ci.yml': lines(['on: push', 'runs-on: ubuntu-22.04', 'steps:', '  - run: make test', '  - run: make deploy'])},
      {'ci.yml': lines(['on: push', 'runs-on: ubuntu-24.04', 'steps:', '  - run: make test-all', '  - run: make deploy'])},
      {'ci.yml': lines(['on: push', 'runs-on: ubuntu-22.04', 'steps:', '  - run: make test -j4', '  - run: make deploy'])},
      {'ci.yml': lines(['on: push', 'runs-on: ubuntu-24.04', 'steps:', '  - run: make test-all', '  - run: make test -j4', '  - run: make deploy'])}),
  Fixture('delete-edit', 'backup script: feature deletes cleanup.sh, main adds a line to it; the edit is kept',
      {'cleanup.sh': lines(['rm -rf build', 'rm -rf .cache'])},
      {'cleanup.sh': lines(['rm -rf build', 'rm -rf .cache', 'rm -rf out'])},
      {},
      {'cleanup.sh': lines(['rm -rf build', 'rm -rf .cache', 'rm -rf out'])}),
  // The right result keeps both changes: ours' line endings and theirs' Saturday (Mergiraf's answer;
  // the first version of this fixture expected LF, which drops ours' change).
  Fixture('crlf', 'bakery site: main turns the hours to CRLF, feature changes Saturday',
      {'hours.txt': 'Mon-Fri 8-16\nSat 10-14\nSun closed\n'},
      {'hours.txt': 'Mon-Fri 8-16\r\nSat 10-14\r\nSun closed\r\n'},
      {'hours.txt': 'Mon-Fri 8-16\nSat 9-15\nSun closed\n'},
      {'hours.txt': 'Mon-Fri 8-16\r\nSat 9-15\r\nSun closed\r\n'}),
  Fixture('yaml', 'bakery site: main changes paginate and adds lang, feature changes the theme',
      {'_config.yml': lines(['title: Bakery', 'paginate: 10', 'theme: minima'])},
      {'_config.yml': lines(['title: Bakery', 'paginate: 20', 'theme: minima', 'lang: en'])},
      {'_config.yml': lines(['title: Bakery', 'paginate: 10', 'theme: cayman'])},
      {'_config.yml': lines(['title: Bakery', 'paginate: 20', 'theme: cayman', 'lang: en'])}),
  Fixture('json', 'bakery site: both add a key at the end of package.json (the comma)',
      {'package.json': lines(['{', '  "name": "bakery"', '}'])},
      {'package.json': lines(['{', '  "name": "bakery",', '  "version": "1.0.0"', '}'])},
      {'package.json': lines(['{', '  "name": "bakery",', '  "private": true', '}'])},
      {'package.json': lines(['{', '  "name": "bakery",', '  "version": "1.0.0",', '  "private": true', '}'])},
      needs: 'the comma after "version": Mergiraf or a hand edit'),
  Fixture('far-apart', 'todo app: a 400-item list, both tick chores 50 and 350',
      {'todo.txt': lines([for (var i = 0; i < 400; i++) '- [ ] chore $i'])},
      {'todo.txt': lines([for (var i = 0; i < 400; i++) i == 50 || i == 350 ? '- [x] chore $i (main)' : '- [ ] chore $i'])},
      {'todo.txt': lines([for (var i = 0; i < 400; i++) i == 50 || i == 350 ? '- [x] chore $i (feature)' : '- [ ] chore $i'])},
      {'todo.txt': lines([for (var i = 0; i < 400; i++) i == 50 ? '- [x] chore 50 (feature)' : i == 350 ? '- [x] chore 350 (main)' : '- [ ] chore $i'])}),
  Fixture('several-files', 'bakery site: three pages, a conflict on the title, one safe change each side',
      {'index.html': lines(['<h1>Bakery</h1>']), 'about.html': lines(['<p>Since 1999</p>']), 'contact.html': lines(['<p>Call us</p>'])},
      {'index.html': lines(['<h1>Bakery Ola</h1>']), 'about.html': lines(['<p>Since 1998</p>']), 'contact.html': lines(['<p>Call us</p>'])},
      {'index.html': lines(['<h1>The Bakery</h1>']), 'about.html': lines(['<p>Since 1999</p>']), 'contact.html': lines(['<p>Mail us</p>'])},
      {'index.html': lines(['<h1>Bakery Ola</h1>', '<h1>The Bakery</h1>']), 'about.html': lines(['<p>Since 1998</p>']), 'contact.html': lines(['<p>Mail us</p>'])}),
  // Round 2: cases Vibe (Mistral) proposed as likely to break a merge view, 2026-12-10.
  Fixture('repeated-lines', 'backup script: five retries, main drops the third, feature the fourth',
      {'retry.sh': lines(['ping nas', 'sleep 5', 'sleep 5', 'sleep 5', 'sleep 5', 'sleep 5', 'mount /mnt/nas'])},
      {'retry.sh': lines(['ping nas', 'sleep 5', 'sleep 5', 'sleep 5', 'sleep 5', 'mount /mnt/nas'])},
      {'retry.sh': lines(['ping nas', 'sleep 5', 'sleep 5', 'sleep 5', 'sleep 5', 'mount /mnt/nas'])},
      {'retry.sh': lines(['ping nas', 'sleep 5', 'sleep 5', 'sleep 5', 'sleep 5', 'mount /mnt/nas'])}),
  Fixture('delete-vs-insert', 'todo app: main deletes "call bank", feature adds two items before it',
      {'todo.txt': lines(['buy milk', 'call bank', 'pay rent'])},
      {'todo.txt': lines(['buy milk', 'pay rent'])},
      {'todo.txt': lines(['buy milk', 'walk dog', 'water plants', 'call bank', 'pay rent'])},
      {'todo.txt': lines(['buy milk', 'walk dog', 'water plants', 'pay rent'])}),
  Fixture('add-add', 'todo app: both add a LICENSE with a different licence (no base)',
      {'README.md': lines(['# Todo'])},
      {'README.md': lines(['# Todo']), 'LICENSE': lines(['MIT'])},
      {'README.md': lines(['# Todo']), 'LICENSE': lines(['Apache-2.0'])},
      {'README.md': lines(['# Todo']), 'LICENSE': lines(['MIT', 'Apache-2.0'])}),
  Fixture('literal-markers', 'CI: a test sample holds conflict markers as text; both edit its heading',
      {'sample.txt': lines(['# parser sample', '<<<<<<< HEAD', 'mine', '>>>>>>> other', 'end'])},
      {'sample.txt': lines(['# parser sample, short', '<<<<<<< HEAD', 'mine', '>>>>>>> other', 'end'])},
      {'sample.txt': lines(['# parser sample (git 2.45)', '<<<<<<< HEAD', 'mine', '>>>>>>> other', 'end'])},
      {'sample.txt': lines(['# parser sample, short', '# parser sample (git 2.45)', '<<<<<<< HEAD', 'mine', '>>>>>>> other', 'end'])}),
  Fixture('eof-both', 'todo app: main adds eggs without a final newline, feature adds bread',
      {'shopping.txt': 'milk\n'},
      {'shopping.txt': 'milk\neggs'},
      {'shopping.txt': 'milk\nbread\n'},
      {'shopping.txt': 'milk\neggs\nbread'}),
  Fixture('split-line', 'CI: main splits the deploy condition, feature renames tested to approved',
      {'deploy.dart': lines(['if (ready && tested) {', '  deploy();', '}'])},
      {'deploy.dart': lines(['if (ready', '    && tested) {', '  deploy();', '}'])},
      {'deploy.dart': lines(['if (ready && approved) {', '  deploy();', '}'])},
      {'deploy.dart': lines(['if (ready', '    && approved) {', '  deploy();', '}'])},
      needs: 'a semantic merge: Mergiraf or a hand edit'),
  Fixture('no-final-newline', 'backup script: main renames build, feature drops the final newline and changes .env',
      {'.gitignore': 'build/\n.env\n'},
      {'.gitignore': 'out/\n.env\n'},
      {'.gitignore': 'build/\n.env.local'},
      {'.gitignore': 'out/\n.env.local'}),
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
  // The user's global config must not fail the fixture commits (a signing key, a hook).
  await git(dir, ['config', 'commit.gpgsign', 'false']);
  await git(dir, ['config', 'tag.gpgsign', 'false']);
  await git(dir, ['config', 'core.hooksPath', '$dir/.git/hooks-disabled']);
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
  final temp = Directory.systemTemp.absolute.path.replaceAll('\\', '/').toLowerCase().replaceAll(RegExp(r'/+$'), '');
  // A folder *under* temp, never temp itself: the run deletes root first, and root == TEMP
  // would empty the whole temp folder.
  if (!root.toLowerCase().startsWith('$temp/')) {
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
