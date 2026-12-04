import 'package:flutter/gestures.dart' show PointerDeviceKind, PointerScrollEvent, kMiddleMouseButton, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/local/project_hints.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/repos.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/dirs_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'local_browser_test.dart' show BlockingLister, dir;
import 'support/tooltip_semantics.dart';

/// A state over fixed hints and a crawl in memory; picking is recorded, not run.
class FixedRepos extends ReposState {
  FixedRepos(super.session, {required super.browser, required super.hints, required this.fixed});

  final List<ProjectHint> fixed;
  final picked = <String>[];

  @override
  Future<String?> pick(String dir) async {
    picked.add(dir);
    return null;
  }
}

void main() {
  late Session session;
  late FixedRepos state;
  late Prefs prefs;

  setUp(() {
    prefs = Prefs.memory()..rememberProject('C:/gone');
    session = Session(prefs: prefs);
    final fake = BlockingLister({
      'C:/fake': [dir('C:/fake/a'), dir('C:/fake/b')],
    }, repos: {'C:/fake/a', 'C:/fake/b'});
    state = FixedRepos(session, browser: fake.browser('C:/fake'), hints: ProjectHints(prefs: prefs), fixed: const []);
  });

  tearDown(() {
    state.dispose();
    session.dispose();
  });

  Future<void> mount(WidgetTester t) async {
    await t.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      SessionScope(
        session: session,
        child: MaterialApp(theme: buildTheme(), home: Scaffold(body: DirsView(state: state))),
      ),
    );
    // the hints and the walk run on the real event loop: give them real turns
    for (var i = 0; i < 20 && state.entries.length < 3; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
    }
  }

  testWidgets('a middle click, then the wheel steps the cursor a row a notch and keeps it in view (TASK-240)', (t) async {
    final names = [for (var i = 0; i < 60; i++) 'r${i.toString().padLeft(2, '0')}'];
    final many = BlockingLister({
      'C:/many': [for (final n in names) dir('C:/many/$n')],
    }, repos: {for (final n in names) 'C:/many/$n'});
    state.dispose();
    state = FixedRepos(session, browser: many.browser('C:/many'), hints: ProjectHints(prefs: prefs), fixed: const []);
    await t.binding.setSurfaceSize(const Size(1000, 400));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(SessionScope(
      session: session,
      child: MaterialApp(theme: buildTheme(), home: Scaffold(body: DirsView(state: state))),
    ));
    for (var i = 0; i < 40 && state.entries.length < 60; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
    }
    expect(state.entries.length, greaterThanOrEqualTo(60));
    final list = find.descendant(of: find.byType(DirsView), matching: find.byType(Scrollable)).last;
    ScrollPosition p() => t.state<ScrollableState>(list).position;
    final at = t.getCenter(list);
    final start = state.cursor;
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: at);
    addTearDown(mouse.removePointer);

    // The plain wheel scrolls the list; the cursor stays.
    await t.sendEventToBinding(PointerScrollEvent(position: at, scrollDelta: const Offset(0, 60)));
    await t.pump();
    expect((state.cursor, p().pixels > 0), (start, true));
    await t.sendEventToBinding(PointerScrollEvent(position: at, scrollDelta: const Offset(0, -500)));
    await t.pump();

    // A middle click: each notch steps one row, the list does not scroll by itself.
    final middle = await t.createGesture(kind: PointerDeviceKind.mouse, buttons: kMiddleMouseButton);
    await middle.down(at);
    await middle.up();
    await t.pump();
    for (var i = 0; i < 3; i++) {
      await t.sendEventToBinding(PointerScrollEvent(position: at, scrollDelta: const Offset(0, 120)));
      await t.pump();
    }
    expect((state.cursor, p().pixels), (start + 3, 0.0));
    await t.sendEventToBinding(PointerScrollEvent(position: at, scrollDelta: const Offset(0, -120)));
    await t.pump();
    expect(state.cursor, start + 2);

    // Stepping past the bottom edge brings the cursor's row into view.
    for (var i = 0; i < 30; i++) {
      await t.sendEventToBinding(PointerScrollEvent(position: at, scrollDelta: const Offset(0, 120)));
      await t.pump();
    }
    await t.pump();
    expect(state.cursor, start + 32);
    final row = t.getRect(find.byWidgetPredicate((w) => w is DirRow && w.selected));
    final view = t.getRect(list);
    expect(row.top >= view.top - .5 && row.bottom <= view.bottom + .5, isTrue, reason: 'row $row in view $view');

    // Shift + the wheel: Settings' wheel step.
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    await t.sendEventToBinding(PointerScrollEvent(position: at, scrollDelta: const Offset(0, -120)));
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    expect(state.cursor, start + 32 - session.wheelStep);

    // The next middle click: the wheel scrolls again.
    await middle.down(at);
    await middle.up();
    await t.pump();
    final cursor = state.cursor, before = p().pixels;
    await t.sendEventToBinding(PointerScrollEvent(position: at, scrollDelta: const Offset(0, 60)));
    await t.pump();
    expect((state.cursor, p().pixels > before), (cursor, true));
  });

  testWidgets('the crawl results show, the crawl folder is named, a click picks', (t) async {
    await mount(t);
    expect(find.text('Repos'), findsOneWidget);
    expect(find.text('C:/fake'), findsOneWidget, reason: 'where the crawl walks from');
    // Each path is two columns: the folder 'C:/fake/' (the same on both rows) and the base name.
    expect(find.text('C:/fake/'), findsNWidgets(2));
    expect(find.text('a'), findsOneWidget);
    expect(find.text('b'), findsOneWidget);
    expect(t.widget<Text>(find.text('b')).style!.color, C.folder, reason: 'a directory name takes the folder amber');
    await expectTooltipsInSemantics(t);

    await t.tap(find.text('b'));
    await t.pump();
    expect(state.picked, ['C:/fake/b']);
  });

  testWidgets('a stale hint is greyed, cannot be picked, and Remove takes it away', (t) async {
    await mount(t);
    // The path is two columns: the folder 'C:/' and the base name 'gone'.
    expect(find.text('gone'), findsOneWidget);
    expect(find.text('no longer a repository'), findsOneWidget);
    expect(t.widget<Text>(find.text('gone')).style!.color, C.faint);

    await t.tap(find.text('gone'));
    await t.pump();
    expect(state.picked, isEmpty);

    // Remove lives in the row's menu now.
    await t.tapAt(t.getCenter(find.text('gone')), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text('Remove'));
    await t.pumpAndSettle();
    expect(find.text('gone'), findsNothing);
    expect(prefs.recentProjects(), isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('no Neovim switch in a local session', (t) async {
    session.kind = BackendKind.local;
    await mount(t);
    expect(find.text('New Neovim per directory'), findsNothing);
  });
}
