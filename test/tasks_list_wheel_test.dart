// TASK-240: stepping the Tasks list with the wheel goes on from the clicked row, one row lit at a
// time. The real Tasks view over a planning folder.
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, ScrollableState;
import 'package:nvimos_poc/ui/tasks/rows.dart';
import 'package:nvimos_poc/ui/widgets.dart';

import 'deadlines_view_test.dart' show close, navItem, open;

String _task(int n, String status) => '---\nid: TASK-$n\ntitle: task $n\nstatus: $status\n---\n';

final _rows = find.descendant(of: find.byType(TaskRows), matching: find.byType(HoverRow));

String _title(WidgetTester t, Finder row) =>
    t.widget<TaskRow>(find.descendant(of: row, matching: find.byType(TaskRow))).t.title;

/// The titles in the order the list shows them.
List<String> _listed(WidgetTester t) => [for (var i = 0; i < _rows.evaluate().length; i++) _title(t, _rows.at(i))];

List<String> _lit(WidgetTester t) => [
  for (var i = 0; i < _rows.evaluate().length; i++)
    if (t.widget<HoverRow>(_rows.at(i)).selected) _title(t, _rows.at(i)),
];

void main() {
  testWidgets('middle click, wheel, click a row, wheel: on from the clicked row, one row lit', (t) async {
    final o = await open(t, {
      for (var n = 1; n <= 6; n++) 'backlog/tasks/task-$n - task-$n.md': _task(n, n <= 3 ? 'In Progress' : 'To Do'),
    });
    await t.tap(navItem('All tasks'));
    await t.pump(const Duration(milliseconds: 300));
    final order = _listed(t);
    expect(order, hasLength(6));

    final at = t.getCenter(_rows.first);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    final middle = await t.createGesture(kind: PointerDeviceKind.mouse, buttons: kMiddleMouseButton);
    await mouse.addPointer(location: at);
    Future<void> wheel() async {
      await t.sendEventToBinding(PointerScrollEvent(position: at, scrollDelta: const Offset(0, 120)));
      await t.pump(const Duration(milliseconds: 300));
    }

    await middle.down(at);
    await middle.up();
    await t.pump();
    // into the lower group
    for (var i = 0; i < 4; i++) {
      await wheel();
      expect(_lit(t), hasLength(1));
    }
    expect(order.indexOf(_lit(t).single), greaterThanOrEqualTo(3));

    await t.tap(_rows.at(1));
    await t.pump(const Duration(milliseconds: 300));
    expect(_lit(t), [order[1]]);
    await wheel();
    expect(_lit(t), [order[2]]);

    // back to scrolling: the plain wheel leaves the selection where it is
    await middle.down(at);
    await middle.up();
    await t.pump();
    await wheel();
    expect(_lit(t), [order[2]]);

    // another facet and back, stepping there: never two rows lit
    await t.tap(navItem('Open tasks'));
    await t.pump(const Duration(milliseconds: 300));
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    await wheel();
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(_lit(t).length, lessThanOrEqualTo(1));
    await t.tap(navItem('All tasks'));
    await t.pump(const Duration(milliseconds: 300));
    expect(_lit(t).length, lessThanOrEqualTo(1));

    // a list longer than the window: the plain wheel scrolls it and selects nothing else
    await t.binding.setSurfaceSize(const Size(1400, 220));
    await t.pump(const Duration(milliseconds: 300));
    final selected = o.view.currentState!.selected;
    final list = t.state<ScrollableState>(find.descendant(of: find.byType(TaskRows), matching: find.byType(Scrollable)));
    final before = list.position.pixels;
    expect(list.position.maxScrollExtent, greaterThan(before));
    await t.sendEventToBinding(
      PointerScrollEvent(position: t.getCenter(find.byType(TaskRows)), scrollDelta: const Offset(0, 60)),
    );
    await t.pump(const Duration(milliseconds: 300));
    expect(list.position.pixels, greaterThan(before));
    expect(o.view.currentState!.selected, selected);

    await mouse.removePointer();
    await close(t, o);
  });
}
