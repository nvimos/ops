// TASK-160 Verify box 2, partial: mouse button wiring of the Tasks editor button only.
// The editor is a stand-in for nvim-qt that records the start; no real process opens.
import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/external_editor.dart';
import 'package:nvimos_poc/local/paths.dart';
import 'package:nvimos_poc/ui/tasks/detail_parts.dart';

import 'deadlines_view_test.dart' show close, navItem, open, taskFile;
import 'local_editor_open_test.dart' show editorsWith;
import 'support/fake_system.dart';

void main() {
  testWidgets(
    'Tasks: Open in editor button starts the configured editor at the task file (partial: button wiring only)',
    (t) async {
      const task = 'backlog/tasks/task-1 - one.md';
      final o = await open(t, {task: taskFile(1, 'one')});
      final runner = FakeRunner();
      final root = o.session.repo!.root!;
      o.session.editor = ExternalEditor(
        editorsWith('nvim-qt -- +{line} {file}', runner: runner),
        root: root,
      );
      await t.tap(navItem('All tasks'));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('one').first);
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));

      expect(find.byType(OpenInNeovimButton), findsOneWidget);
      expect(find.byTooltip('Open the file in the editor (o)'), findsOneWidget);
      await t.tap(find.byType(OpenInNeovimButton));
      await t.pump(const Duration(milliseconds: 300));

      expect(runner.calls, hasLength(1));
      expect(runner.calls.single.exe, 'nvim-qt');
      expect(runner.calls.single.args, ['--', '+1', pathIn(root, task)]);
      expect(runner.calls.single.detached, isTrue);
      await close(t, o);
    },
  );
}
