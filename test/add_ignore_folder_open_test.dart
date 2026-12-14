// TASK-160 Verify box 4, partial: folder-row wiring in Add and Ignore only.
// The system opener and the editor are stand-ins that record; no real process opens.
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/local/editors.dart';
import 'package:nvimos_poc/state/add_ignore.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/add_ignore_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'add_ignore_view_test.dart' show file;
import 'local_editor_open_test.dart' show editorsWith;
import 'support/fake_system.dart';

class _FixedEditorsSession extends Session {
  _FixedEditorsSession(this._editors);

  final Editors _editors;

  @override
  Editors get editors => _editors;
}

void main() {
  late FakeRunner runner;
  late FakeLauncher launcher;
  late _FixedEditorsSession session;
  late AddIgnoreState state;

  setUp(() {
    runner = FakeRunner();
    launcher = FakeLauncher();
    session = _FixedEditorsSession(editorsWith('nvim-qt {file}', runner: runner, shell: launcher));
    session.repo = RepoInfo({'cwd': 'C:/repo', 'root': 'C:/repo', 'head': 'main'});
    session.store.status = Status({
      'branch': 'main',
      'files': [file('src/gen/', index: '?', worktree: '?', kind: 'untracked')],
    });
    state = AddIgnoreState(session);
  });

  tearDown(() {
    state.dispose();
    session.dispose();
  });

  Future<void> mount(WidgetTester t) async {
    await t.binding.setSurfaceSize(const Size(900, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      SessionScope(
        session: session,
        child: MaterialApp(theme: buildTheme(), home: Scaffold(body: AddIgnoreView(state: state))),
      ),
    );
    await t.pump();
  }

  Future<void> openFolderRow(WidgetTester t) async {
    final row = find.text('gen/');
    expect(row, findsOneWidget);
    await t.tapAt(t.getCenter(row), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
  }

  testWidgets(
    'Add and Ignore: a folder row opens in the system opener, or the editor when Settings says so (partial: folder-row wiring only)',
    (t) async {
      await mount(t);

      await openFolderRow(t);
      expect(launcher.calls, [('folder', 'C:/repo/src/gen', const <String>[], null)]);
      expect(runner.calls, isEmpty);

      session.prefs.setText(Settings.folderOpenerKey, 'editor');
      await openFolderRow(t);
      expect(runner.calls, hasLength(1));
      expect(runner.calls.single.exe, 'nvim-qt');
      expect(runner.calls.single.args, ['C:/repo/src/gen']);
      expect(runner.calls.single.detached, isTrue);
      expect(launcher.calls, hasLength(1), reason: 'the folder went to the editor, not the system opener');
    },
  );
}
