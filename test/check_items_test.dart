// A checklist item is more than its first line (TASK-141): wrapped text, bullets, numbered steps,
// nested checks and fenced code belong to it; a tick still edits one line.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/tasks/edits.dart';
import 'package:nvimos_poc/tasks/markdown.dart';
import 'package:nvimos_poc/tasks/parse.dart';
import 'package:nvimos_poc/ui/tasks/detail_parts.dart';
import 'package:nvimos_poc/ui/tasks/rich.dart';
import 'package:nvimos_poc/ui/theme.dart';

const _file = '''
---
id: TASK-1
title: t
status: To Do
---

## Acceptance Criteria

- [ ] #1 a checkbox whose text wraps onto indented lines
  shows all of its text
- [ ] #2 second

## Verify

- [ ] topic
  1. step one
     wrapped under the step
  2. step two
  - a bullet
  - [ ] nested box
        deeper wrap of the nested box
    - [x] nested twice

  A paragraph after a blank line.

  ```sh
  git status
    --porcelain
  ```
- [ ] fenced, with a line the item could not hold otherwise
  ```
- [ ] not a check
  ```
- [ ] last
Not part of it.

## Notes

2026 was a year, and this line wraps onto
2027. which is not a list.
''';

final _lines = _file.split('\n');

List<Check> _checks(String section) {
  final t = parseTask('backlog/tasks/task-1 - t.md', _lines);
  return section == 'Verify' ? t.verify : t.acceptance;
}

void main() {
  test('a wrapped item has all of its text', () {
    final a = _checks('Acceptance Criteria');
    expect(a.map((c) => c.text), [
      '#1 a checkbox whose text wraps onto indented lines shows all of its text',
      '#2 second',
    ]);
    expect(a.first.body, isEmpty);
  });

  test('steps, bullets, nested checks, paragraphs and code stand under their item, in order', () {
    final v = _checks('Verify');
    expect(v.map((c) => (c.text, c.nested)), [
      ('topic', false),
      ('nested box deeper wrap of the nested box', true),
      ('nested twice', true),
      ('fenced, with a line the item could not hold otherwise', false),
      ('last', false),
    ]);
    final body = v.first.body;
    expect(body.map((b) => b.runtimeType), [Bullet, Bullet, Bullet, CheckBlock, Para, CodeBlock]);
    expect(body.take(3).cast<Bullet>().map((b) => (b.number, b.text, b.indent)), [
      ('1.', 'step one wrapped under the step', 0),
      ('2.', 'step two', 0),
      (null, 'a bullet', 0),
    ]);
    expect((body[3] as CheckBlock).check.body.single, isA<CheckBlock>());
    expect((body[4] as Para).text, 'A paragraph after a blank line.');
    expect((body[5] as CodeBlock).lines, ['git status', '  --porcelain']);
    expect((v[3].body.single as CodeBlock).lines, ['- [ ] not a check']);
    expect(v.last.body, isEmpty);
  });

  test('a wrapped line that begins with a year stays text', () {
    final t = parseTask('backlog/tasks/task-1 - t.md', _lines);
    final s = t.section('Notes')!;
    expect(blocksIn(_lines, s.start + 1, s.end).single, isA<Para>());
  });

  test('a tick on a topic or a nested check changes that line only', () {
    for (final c in _checks('Verify')) {
      final after = applyEdits(_lines, [toggleCheckEdit(_lines, c, cycle: true)]);
      final changed = [for (var i = 0; i < _lines.length; i++) if (_lines[i] != after[i]) i];
      expect(changed, [c.line], reason: c.text);
      expect(after.length, _lines.length);
    }
    final nested = _checks('Verify')[1];
    expect(applyEdits(_lines, [toggleCheckEdit(_lines, nested)])[nested.line], '  - [x] nested box');
  });

  testWidgets('the section shows every item once, and a click ticks the row it is on', (t) async {
    final got = <(String, bool)>[];
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ChecksSection(
              title: 'Verify',
              checks: _checks('Verify'),
              onCheck: (c, cycle) => got.add((c.text, cycle)),
              owner: 'x',
            ),
          ),
        ),
      ),
    );
    expect(find.byType(CheckRow), findsNWidgets(5));
    for (final text in ['step one wrapped under the step', 'step two', '2.', 'nested twice']) {
      expect(find.textContaining(text, findRichText: true), findsOneWidget, reason: text);
    }
    await t.tap(find.textContaining('nested box', findRichText: true));
    await t.tap(find.textContaining('nested twice', findRichText: true));
    await t.tap(find.textContaining('topic', findRichText: true));
    await t.tap(find.textContaining('step two', findRichText: true), warnIfMissed: false);
    expect(got.map((g) => g.$1), ['nested box deeper wrap of the nested box', 'nested twice', 'topic']);
  });
}
