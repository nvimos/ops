import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/branch_picker.dart';

/// `origin` and `m1` (with a nested `mac-run/main`), `main` tracking `origin/main`.
RemoteBranches fakeRemotes() => RemoteBranches({
  'remotes': [
    {'name': 'm1', 'url': 'ssh://m1/ts/ops.git'},
    {'name': 'origin', 'url': 'https://github.com/nvimos/ops.git'},
  ],
  'branches': [
    for (final (r, n) in [('m1', 'main'), ('m1', 'mac-run/main'), ('origin', 'main'), ('origin', 'fix-login')])
      {'remote': r, 'name': n, 'sha': 'abc', 'date': 1700000000, 'subject': 's'},
  ],
  'upstream': {'main': 'origin/main'},
  'track': {'main': '[ahead 2, behind 1]', 'old': '[gone]'},
});

List<String> shape(BranchPickerState s) => [
  for (final r in s.rows)
    switch (r) {
      HeaderRow h => '[${h.remote}${h.open ? '-' : '+'}${h.count}]',
      LocalRow l => l.name,
      RemoteRow r => r.upstreamOf == null ? r.text : '${r.text} <${r.upstreamOf}',
    },
];

void main() {
  BranchPickerState make({bool fold = false, PickMode mode = PickMode.pick}) =>
      BranchPickerState(mode: mode, fold: fold, names: ['main', 'dev', 'old'])..setRemotes(fakeRemotes());

  test('local branches first, then origin, then the other remotes alphabetically, collapsed', () {
    final s = make();
    expect(shape(s), ['main', 'dev', 'old', '[origin+2]', '[m1+2]']);
  });

  test('without remotes the list is just the local branches', () {
    final s = BranchPickerState(names: ['main', 'dev']);
    expect(shape(s), ['main', 'dev']);
  });

  test('a header stays when its remote has no branches', () {
    final s = BranchPickerState(names: ['main'])..setRemotes(RemoteBranches({
      'remotes': [{'name': 'empty', 'url': ''}],
    }));
    expect(shape(s), ['main', '[empty+0]']);
  });

  test('opening a section shows its branches, nested names whole', () {
    final s = make()..setOpen('m1', true);
    expect(shape(s), ['main', 'dev', 'old', '[origin+2]', '[m1-2]', 'm1/main', 'm1/mac-run/main']);
    s.toggle('m1');
    expect(shape(s).last, '[m1+2]');
  });

  test('local rows carry their track', () {
    final s = make();
    final main = s.rows.first as LocalRow, old = s.rows[2] as LocalRow, dev = s.rows[1] as LocalRow;
    expect((main.track!.ahead, main.track!.behind), (2, 1));
    expect(old.track!.gone, isTrue);
    expect(dev.track, isNull);
  });

  test('typing filters every section, and opens the ones with a match', () {
    final s = make()..setQuery('fix');
    expect(shape(s), ['[origin-1]', 'origin/fix-login', '[m1+0]']);
    s.setQuery('mac-run');
    expect(shape(s), ['[origin+0]', '[m1-1]', 'm1/mac-run/main']);
    s.setQuery('');
    expect(shape(s), ['main', 'dev', 'old', '[origin+2]', '[m1+2]']);
  });

  test('the filter matches the full name, so the remote can be typed', () {
    final s = make()..setQuery('origin/');
    expect(shape(s), ['[origin-2]', 'origin/main <main', 'origin/fix-login', '[m1+0]']);
  });

  test('fold on: the upstream of a local branch has no row of its own', () {
    final s = make(fold: true)..setOpen('origin', true);
    expect(shape(s), ['main', 'dev', 'old', '[origin-1]', 'origin/fix-login', '[m1+2]']);
  });

  test('fold off: it keeps its row, marked with whose upstream it is', () {
    final s = make()..setOpen('origin', true);
    expect(shape(s), ['main', 'dev', 'old', '[origin-2]', 'origin/main <main', 'origin/fix-login', '[m1+2]']);
  });

  test('the cursor moves inside the rows and the remote at the cursor follows', () {
    final s = make()..setOpen('m1', true);
    expect(s.remoteAtCursor, isNull); // on a local row
    s.moveTo(3);
    expect(s.remoteAtCursor, 'origin'); // on its header
    s.moveTo(5);
    expect(s.remoteAtCursor, 'm1'); // on one of its rows
    s.moveTo(99);
    expect(s.cursor, s.rows.length - 1);
    s.moveTo(-4);
    expect(s.cursor, 0);
  });

  test('knows: local and remote names, whatever the filter', () {
    final s = make()..setQuery('zzz');
    expect(s.knows('dev'), isTrue);
    expect(s.knows('origin/fix-login'), isTrue);
    expect(s.knows('fix-login'), isFalse);
    expect(s.remoteBranch('m1/mac-run/main')!.ref, 'refs/remotes/m1/mac-run/main');
  });

  test('tick mode ticks and unticks rows by name, headers not at all', () {
    final s = make(mode: PickMode.tick)..setOpen('origin', true);
    s.toggleTick(s.rows[0]);
    s.toggleTick(s.rows[4]); // origin/main
    s.toggleTick(s.rows[3]); // the header
    expect(s.ticked, {'main', 'origin/main'});
    s.toggleTick(s.rows[0]);
    expect(s.ticked, {'origin/main'});
  });

  test('a local branch named like a remote one ticks as heads/<name>', () {
    final s = make(mode: PickMode.tick);
    expect(s.tickKey(const LocalRow('origin/main')), 'heads/origin/main');
    expect(s.tickKey(const LocalRow('dev')), 'dev');
    expect(s.tickKey(RemoteRow(s.remoteBranch('origin/main')!)), 'origin/main');
  });

  test('rows are one list until something changes', () {
    final s = make();
    expect(identical(s.rows, s.rows), isTrue);
    final before = s.rows;
    s.moveTo(2); // a cursor move keeps the rows
    expect(identical(s.rows, before), isTrue);
    s.setOpen('m1', true);
    expect(identical(s.rows, before), isFalse);
  });
}
