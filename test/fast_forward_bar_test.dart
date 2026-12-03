import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/ui/fast_forward_bar.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/tooltip_semantics.dart';

void main() {
  testWidgets('says how far behind, emits both buttons, pointer cursor and tooltips', (t) async {
    var forwards = 0, closes = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: FastForwardBar(
            branch: 'main',
            upstream: 'origin/main',
            behind: 3,
            onFastForward: () => forwards++,
            onClose: () => closes++,
          ),
        ),
      ),
    );
    expect(find.text('main is 3 behind origin/main'), findsOneWidget);

    for (final target in [find.text('Fast-forward'), find.byIcon(Icons.close)]) {
      final regions = t.widgetList<MouseRegion>(find.ancestor(of: target, matching: find.byType(MouseRegion)));
      expect(
        regions.any((r) {
          final c = r.cursor;
          return c == SystemMouseCursors.click || (c is WidgetStateMouseCursor && c.resolve({}) == SystemMouseCursors.click);
        }),
        isTrue,
        reason: 'the pointing hand over ${target.describeMatch(Plurality.one)}',
      );
    }

    await t.tap(find.text('Fast-forward'));
    await t.tap(find.byIcon(Icons.close));
    expect((forwards, closes), (1, 1));

    await expectTooltipsInSemantics(t);
  });
}
