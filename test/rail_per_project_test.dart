// TASK-249: a project can keep its own rail arrangement (Settings, "Track the rail arrangement for
// this project separately"); the others keep theirs or the app-wide one.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/ui/mode_rail.dart';
import 'package:nvimos_poc/ui/settings_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'settings_test.dart' show setUpSettings;
import 'support/tooltip_semantics.dart';

void main() {
  test('a tracked project keeps its own order and hidden modes; the others the app-wide ones', () {
    final prefs = Prefs.memory();
    final rail = RailState(prefs);
    addTearDown(rail.dispose);
    var notices = 0;
    rail.addListener(() => notices++);

    rail.setTracked(true);
    expect(rail.tracked, isFalse, reason: 'no project: nothing to track');

    rail.setProject('/b');
    rail.hide(Mode.log); // /b is not tracked: the app-wide arrangement
    expect(prefs.strings(RailState.hiddenKey), ['log']);

    rail.setProject('/a');
    expect(rail.hidden, {Mode.log}, reason: 'untracked: the app-wide arrangement');
    rail.setTracked(true);
    expect(rail.tracked, isTrue);
    expect(rail.hidden, {Mode.log}, reason: 'it starts as a copy of the app-wide one');
    rail.hide(Mode.tasks);
    rail.reorderVisible(1, 0);
    expect(rail.hidden, {Mode.log, Mode.tasks});
    expect(prefs.strings(RailState.hiddenKey), ['log'], reason: 'the app-wide one is untouched');
    final orderA = rail.order;
    expect(prefs.strings(RailState.orderKey), [for (final m in Mode.values) m.name]);

    rail.setProject('/b');
    expect(rail.hidden, {Mode.log});
    expect(rail.order, Mode.values);
    rail.setProject('/a');
    expect(rail.hidden, {Mode.log, Mode.tasks}, reason: 'back in /a: its own arrangement');
    expect(rail.order, orderA);

    rail.reset();
    expect(rail.hidden, isEmpty, reason: 'Reset the rail resets the one shown');
    expect(prefs.strings(RailState.hiddenKey), ['log']);

    rail.setTracked(false);
    expect(rail.tracked, isFalse);
    expect(prefs.hasProjectRail('/a'), isFalse, reason: 'unticking drops it');
    expect(rail.hidden, {Mode.log});
    expect(notices, greaterThan(0));
  });

  test("a project's arrangement gets the same repair as the app-wide one", () {
    final prefs = Prefs.memory();
    prefs.setProjectStrings('/c', RailState.orderKey, ['help', 'gone', 'help']);
    prefs.setProjectStrings('/c', RailState.hiddenKey, [for (final m in Mode.values) m.name]);
    final rail = RailState(prefs, '/c');
    addTearDown(rail.dispose);
    expect(rail.tracked, isTrue);
    expect(rail.order.first, Mode.help);
    expect(rail.order.toSet(), Mode.values.toSet(), reason: 'unknown names dropped, new modes appended');
    expect(rail.hidden, isEmpty, reason: 'every mode hidden is forgotten');
    expect(prefs.projectStrings('/c', RailState.hiddenKey), isEmpty, reason: 'written back');
    expect(prefs.strings(RailState.orderKey), isEmpty, reason: 'the app-wide arrangement is untouched');
  });

  testWidgets('Settings: the box and its text tick it; disabled without a project', (t) async {
    final m = setUpSettings();
    addTearDown(m.session.dispose);
    addTearDown(m.state.dispose);
    final rail = RailState(m.prefs);
    addTearDown(rail.dispose);
    await t.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SettingsView(state: m.state, layout: rail))));
    await t.tap(find.text('Window'));
    await t.pump();

    const label = 'Track the rail arrangement for this project separately';
    expect(find.text(label), findsOneWidget);
    await t.tap(find.text(label));
    await t.pump();
    expect(rail.tracked, isFalse, reason: 'no project: disabled');
    expect(find.byTooltip('Open a project to give it its own rail'), findsOneWidget);

    rail.setProject('/repo');
    await t.pump();
    await t.tap(find.text(label)); // the text is part of the box's tap target
    await t.pump();
    expect(rail.tracked, isTrue);
    expect(t.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    await t.tap(find.byType(Checkbox));
    await t.pump();
    expect(rail.tracked, isFalse);
    await expectTooltipsInSemantics(t);
  });

  testWidgets('_CheckLine enabled and disabled: tooltip, label tap target, pointer only when enabled', (t) async {
    final m = setUpSettings();
    addTearDown(m.session.dispose);
    addTearDown(m.state.dispose);
    final rail = RailState(m.prefs);
    addTearDown(rail.dispose);
    await t.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SettingsView(state: m.state, layout: rail))));
    await t.tap(find.text('Window'));
    await t.pump();

    const label = 'Track the rail arrangement for this project separately';
    const disabledTip = 'Open a project to give it its own rail';
    const enabledTip = 'This project keeps its own order and hidden modes; off: the one arrangement of every project';
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    Future<void> hover(Finder finder) async {
      await mouse.moveTo(t.getCenter(finder));
      await t.pump();
    }
    MouseCursor? cursor() => RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);

    // Disabled without a project: the tooltip says why, neither the box nor its label acts,
    // and neither shows the pointer.
    expect(find.byTooltip(disabledTip), findsOneWidget);
    expect(find.byTooltip(enabledTip), findsNothing);
    expect(t.widget<Checkbox>(find.byType(Checkbox)).onChanged, isNull);
    await hover(find.text(label));
    expect(cursor(), isNot(SystemMouseCursors.click));
    expect(rail.tracked, isFalse);
    await t.tap(find.text(label));
    await t.pump();
    expect(rail.tracked, isFalse);
    await hover(find.byType(Checkbox));
    expect(cursor(), isNot(SystemMouseCursors.click));
    await t.tap(find.byType(Checkbox));
    await t.pump();
    expect(rail.tracked, isFalse);

    // Enabled with a project: the tooltip says what it does, the label is part of the box's
    // tap target, and both show the pointer.
    rail.setProject('/repo');
    await t.pump();
    expect(find.byTooltip(disabledTip), findsNothing);
    expect(find.byTooltip(enabledTip), findsOneWidget);
    await hover(find.text(label));
    expect(cursor(), SystemMouseCursors.click);
    await t.tap(find.text(label));
    await t.pump();
    expect(rail.tracked, isTrue);
    await hover(find.byType(Checkbox));
    expect(cursor(), SystemMouseCursors.click);
    await t.tap(find.byType(Checkbox));
    await t.pump();
    expect(rail.tracked, isFalse);
    await t.tap(find.text(label));
    await t.pump();
    expect(rail.tracked, isTrue);
    await expectTooltipsInSemantics(t);
  });
}
