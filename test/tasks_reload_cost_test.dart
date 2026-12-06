import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/tasks/workspace.dart';
import 'package:nvimos_poc/ui/tasks/rows.dart';
import 'package:nvimos_poc/ui/tasks/tasks_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'session_test.dart' show until;
import 'support/snappy.dart';
import 'support/temp_dirs.dart';

/// What a planning reload costs while the user works in the Tasks mode (TASK-266): the churn
/// script ticks a checkbox in one planning file every 200-800 ms, the watcher names that file, and
/// `Workspace.loadPaths` reads it again. A reload of one file costs in proportion to one file: the
/// rows of the other tasks keep their widgets (the whole list was rebuilt, 900 widgets, 250-500 ms
/// in the debug test).
void main() {
  testWidgets('a reload of one planning file rebuilds the rows of what changed only', (t) async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_appdata_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    final fixture = SnappyFixture.load();
    final (repo, s, ws) = (await t.runAsync(() async {
      final repo = await fixture.unpack();
      final s = Session();
      await s.openFolder(repo.path);
      final ws = Workspace(s);
      await until(() => ws.loaded && !ws.loading, timeout: const Duration(seconds: 30));
      return (repo, s, ws);
    }))!;
    addTearDown(s.dispose);
    final key = GlobalKey<TasksViewState>();
    await t.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      SessionScope(
        session: s,
        child: MaterialApp(theme: buildTheme(), home: Scaffold(body: TasksView(key: key, ws: ws))),
      ),
    );
    await t.pump();
    final b = key.currentState!.browser;
    b.showStatus('open');
    await t.pump();
    b.move(1);
    await t.pump();

    final withBoxes = ws.tasks.where((x) => x.acceptance.isNotEmpty || x.verify.isNotEmpty).toList();
    expect(withBoxes.length, greaterThan(20));

    /// Tick or untick the first box of a task's file on disk, as the churn does.
    String toggle(int n) {
      final rel = withBoxes[n % withBoxes.length].path;
      final f = File('${repo.path}/$rel');
      final lines = f.readAsLinesSync();
      final i = lines.indexWhere((l) => l.startsWith('- [ ]') || l.startsWith('- [x]'));
      lines[i] = lines[i].startsWith('- [ ]') ? lines[i].replaceFirst('- [ ]', '- [x]') : lines[i].replaceFirst('- [x]', '- [ ]');
      f.writeAsStringSync('${lines.join('\n')}\n');
      return rel;
    }

    for (var n = 0; n < 4; n++) {
      final rel = toggle(n * 7);
      var rows = 0;
      debugOnRebuildDirtyWidget = (e, _) {
        if (e.widget is TaskRow) rows++;
      };
      await t.runAsync(() => ws.loadPaths({rel}));
      await t.pump();
      debugOnRebuildDirtyWidget = null;
      await t.pump(const Duration(milliseconds: 300));
      expect(rows, lessThanOrEqualTo(1), reason: 'one file changed: at most its row is built again');
    }
  });
}
