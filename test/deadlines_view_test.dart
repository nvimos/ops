@Tags(['integration'])
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/local/local_backend.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/browser.dart';
import 'package:nvimos_poc/tasks/workspace.dart';
import 'package:nvimos_poc/ui/tasks/deadline_row.dart';
import 'package:nvimos_poc/ui/tasks/due_label.dart';
import 'package:nvimos_poc/ui/tasks/due_menu.dart';
import 'package:nvimos_poc/ui/tasks/rows.dart';
import 'package:nvimos_poc/ui/tasks/tasks_nav.dart';
import 'package:nvimos_poc/ui/tasks/tasks_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'session_test.dart' show until;
import 'support/nvim.dart';
import 'support/temp_dirs.dart';
import 'support/tooltip_semantics.dart';

/// Deadlines in the window (OpenSpec change `ops-deadlines`): the facet, its rows, the Due menu and
/// what it writes. A real folder through the local backend; its I/O runs in `runAsync`.

final now = DateTime.now();
String inDays(int n) => fmtDate(DateTime(now.year, now.month, now.day + n));

class Opened {
  Opened(this.repo, this.session, this.ws);
  final Directory repo;
  final Session session;
  final Workspace ws;
  final view = GlobalKey<TasksViewState>();

  String read(String path) => File('${repo.path}/$path').readAsStringSync();
}

const one = 'backlog/tasks/task-1 - one.md';
const two = 'backlog/tasks/task-2 - two.md';
const three = 'backlog/tasks/task-3 - three.md';
const proposal = 'openspec/changes/later/proposal.md';

String taskFile(int n, String title, [String more = '']) =>
    '---\nid: TASK-$n\ntitle: $title\nstatus: To Do\n$more---\n\n## Description\n\n$title\n';

/// A planning folder with [files], shown in the real Tasks view.
Future<Opened> open(WidgetTester t, Map<String, String> files) async {
  final o = (await t.runAsync(() async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_appdata_')).path;
    final repo = await makeRepo();
    for (final MapEntry(key: path, value: text) in files.entries) {
      await File('${repo.path}/$path').create(recursive: true);
      await File('${repo.path}/$path').writeAsString(text);
    }
    final s = Session();
    await s.openFolder(repo.path);
    final ws = Workspace(s);
    await until(() => ws.loaded && !ws.loading, timeout: const Duration(seconds: 30));
    return Opened(repo, s, ws);
  }))!;
  await t.binding.setSurfaceSize(const Size(1400, 800));
  await t.pumpWidget(
    SessionScope(
      session: o.session,
      child: MaterialApp(theme: buildTheme(), home: Scaffold(body: TasksView(key: o.view, ws: o.ws))),
    ),
  );
  await t.pump();
  return o;
}

Future<void> close(WidgetTester t, Opened o) async {
  await t.pumpWidget(const SizedBox());
  await t.runAsync(() async {
    o.ws.dispose();
    await o.session.disconnect();
    o.session.dispose();
  });
  Prefs.baseOverride = null;
}

/// Frames and real time in turns, until [done]: a write goes to the disk.
Future<void> settle(WidgetTester t, [bool Function()? done]) async {
  for (var i = 0; i < 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    if (i >= 3 && (done == null || done())) break;
  }
  await t.pump(const Duration(milliseconds: 300));
}

Finder navItem(String label) => find.ancestor(of: find.text(label), matching: find.byType(NavItem));
int navCount(WidgetTester t, String label) => t.widget<NavItem>(navItem(label)).count;

Future<void> goDeadlines(WidgetTester t) async {
  await t.tap(navItem('Deadlines'));
  await t.pump(const Duration(milliseconds: 300));
}

/// The list as it reads: group headers and row titles, top to bottom.
List<String> listed(WidgetTester t) {
  final found = [
    for (final e in find.byType(GroupHeader).evaluate())
      (t.getTopLeft(find.byWidget(e.widget)).dy, '# ${(e.widget as GroupHeader).title}'),
    for (final e in find.byType(DeadlineRow).evaluate())
      (t.getTopLeft(find.byWidget(e.widget)).dy, (e.widget as DeadlineRow).d.title),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final f in found) f.$2];
}

Color? dateColor(WidgetTester t, String title) {
  final row = find.ancestor(of: find.textContaining(title, findRichText: true), matching: find.byType(DeadlineRow));
  return t.widget<Text>(find.descendant(of: find.descendant(of: row, matching: find.byType(DueLabel)), matching: find.byType(Text))).style!.color;
}

Future<void> pickDue(WidgetTester t, String choice) async {
  await t.tap(find.byType(DueMenu));
  await t.pumpAndSettle();
  await t.tap(find.text(choice));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('what is coming and what was missed, in one list', (t) async {
    final o = await open(t, {
      one: taskFile(1, 'tomorrow task', "due_date: '${inDays(1)}'\n"),
      two: taskFile(2, 'missed task', "due_date: '${inDays(-7)}'\n"),
      proposal: '# far proposal\n\nStatus: To Do\nDue: ${inDays(21)}\n\n## Why\n\nWords.\n',
      'backlog/milestones/m-0 - big.md': '---\nid: m-0\ntitle: "Big milestone"\ndue_date: "${inDays(90)}"\n---\n',
    });
    expect(find.byType(NavItem), findsWidgets);
    expect(t.getTopLeft(navItem('Deadlines')).dy, greaterThan(t.getTopLeft(navItem('Inbox')).dy));
    expect(t.getTopLeft(navItem('Deadlines')).dy, lessThan(t.getTopLeft(navItem('Open tasks')).dy));
    expect(navCount(t, 'Deadlines'), 2);
    await goDeadlines(t);
    expect(listed(t), [
      '# Overdue', 'missed task', //
      '# Next 7 days', 'tomorrow task',
      '# Next 30 days', 'far proposal',
      '# Later', 'Big milestone',
    ]);
    expect(dateColor(t, 'missed task'), dueRed);
    expect(dateColor(t, 'tomorrow task'), dueOrange);
    expect(dateColor(t, 'far proposal'), C.muted);
    expect(find.byTooltip('7 days ago', skipOffstage: false), findsNothing); // the tip has the full date too
    expect(find.byWidgetPredicate((w) => w is Tooltip && (w.message?.endsWith(', 7 days ago') ?? false)), findsOneWidget);

    // The keys move through the list and open the same detail as elsewhere. The click on the entry
    // left them in the Facets: Right goes into the list.
    o.view.currentState!.focus.requestFocus();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    for (final key in ['TASK-2', 'TASK-1']) {
      await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await t.pump(const Duration(milliseconds: 300));
      expect(o.view.currentState!.selected, key);
      expect(find.byType(DueMenu), findsOneWidget);
    }
    await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await t.pump(const Duration(milliseconds: 300));
    expect(o.view.currentState!.selected, isA<ChangeKey>());
    expect(find.byType(DueMenu), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await t.pump(const Duration(milliseconds: 300));
    expect(o.view.currentState!.selected, isA<MilestoneKey>());
    await expectTooltipsInSemantics(t);
    await close(t, o);
  });

  testWidgets('setting Done takes it out; the Due menu writes one line, and takes it out again', (t) async {
    final before = taskFile(1, 'undated task');
    final o = await open(t, {one: before, two: taskFile(2, 'late task', "due_date: '${inDays(-1)}'\n")});
    expect(navCount(t, 'Deadlines'), 1);
    await goDeadlines(t);
    await t.tap(find.textContaining('late task', findRichText: true));
    await t.pump(const Duration(milliseconds: 300));
    await t.runAsync(() => o.view.currentState!.setStatus(o.ws.task('TASK-2')!, 'Done'));
    await settle(t);
    expect(find.byType(DeadlineRow), findsNothing);
    expect(navCount(t, 'Deadlines'), 0);
    expect(find.textContaining('Nothing open has a date'), findsOneWidget);

    await t.tap(navItem('All tasks'));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.textContaining('undated task', findRichText: true).first);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('No due date'), findsOneWidget);
    await pickDue(t, 'In a week');
    final written = before.replaceFirst('status: To Do\n', "status: To Do\ndue_date: '${inDays(7)}'\n");
    await settle(t, () => o.read(one) == written);
    expect(o.read(one), written);
    expect(navCount(t, 'Deadlines'), 1);
    // The date is on the row in this list too.
    final row = find.ancestor(of: find.textContaining('undated task', findRichText: true), matching: find.byType(TaskRow));
    expect(find.descendant(of: row, matching: find.byType(DueLabel)), findsOneWidget);
    await expectTooltipsInSemantics(t);

    await pickDue(t, 'No date');
    await settle(t, () => o.read(one) == before);
    expect(o.read(one), before);

    // A typed date: a text that is no date keeps the dialog, a date is written.
    await pickDue(t, 'Pick a date…');
    await t.enterText(find.descendant(of: find.byType(DueDateDialog), matching: find.byType(TextField)), 'friday');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('Not a date: YYYY-MM-DD'), findsOneWidget);
    await t.enterText(find.descendant(of: find.byType(DueDateDialog), matching: find.byType(TextField)), '2031-02-03');
    await t.tap(find.text('Set'));
    await t.pumpAndSettle();
    await settle(t, () => o.read(one).contains('2031-02-03'));
    expect(o.read(one), contains("due_date: '2031-02-03'\n"));
    await close(t, o);
  });

  testWidgets('a watcher read during a slow write does not put the old date back', (t) async {
    final before = taskFile(1, 'slow task');
    final o = await open(t, {one: before});
    await goDeadlines(t);
    expect(find.byType(DeadlineRow), findsNothing);

    final backend = o.session.backend! as LocalBackend;
    var writing = false;
    final release = Completer<void>();
    backend.files.beforeWrite = (path) async {
      if (path != one) return;
      writing = true;
      await release.future;
    };
    late Future<String?> edit;
    await t.runAsync(() async {
      edit = o.ws.setTaskDue(o.ws.task('TASK-1')!, inDays(7));
      while (!writing) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await t.pump();
    expect(find.byType(DeadlineRow), findsOneWidget);
    expect(o.ws.task('TASK-1')!.dueRaw, inDays(7));

    // A read (a full watcher reload) runs while the write is still on its way, so it sees the old
    // text on disk.
    await t.runAsync(() => o.ws.load());
    await t.pump();
    expect(find.byType(DeadlineRow), findsOneWidget);
    expect(o.ws.task('TASK-1')!.dueRaw, inDays(7));

    await t.runAsync(() async {
      release.complete();
      await edit;
    });
    await settle(t, () => o.read(one).contains("due_date: '${inDays(7)}'"));
    expect(o.ws.task('TASK-1')!.dueRaw, inDays(7));
    expect(find.byType(DeadlineRow), findsOneWidget);
    expect(find.textContaining('slow task', findRichText: true), findsWidgets);
    await close(t, o);
  });

  testWidgets('a value that is not a date loads, is not listed, and its file is untouched', (t) async {
    final bad = taskFile(1, 'bad task', 'due_date: next friday\n');
    final o = await open(t, {one: bad});
    expect(o.ws.error, isNull);
    expect(navCount(t, 'Deadlines'), 0);
    await goDeadlines(t);
    expect(find.byType(DeadlineRow), findsNothing);
    await t.tap(navItem('All tasks'));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.textContaining('bad task', findRichText: true).first);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('not a date: next friday'), findsOneWidget);
    await settle(t);
    expect(o.read(one), bad);
    await close(t, o);
  });
}
