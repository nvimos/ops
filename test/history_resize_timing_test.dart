import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/history.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/timing/ui_timing.dart';
import 'package:nvimos_poc/ui/diff_view.dart';
import 'package:nvimos_poc/ui/history_view.dart';
import 'package:nvimos_poc/ui/side_pane.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'history_view_test.dart' show FakeHistoryBackend, c;
import 'support/temp_dirs.dart';

/// Every commit changes one file by [lines] lines, long enough to wrap.
class _LargeDiffBackend extends FakeHistoryBackend {
  _LargeDiffBackend({required super.commits, required super.branches});

  static const lines = 3000;

  @override
  Future<CommitInfo> commitInfo(String sha, {bool combined = false}) async {
    final m = commits.firstWhere((x) => x['sha'] == sha);
    const text = 'final value = compute(something, anotherThing, aThirdThing); // a comment that is long enough to wrap in a pane';
    return CommitInfo({
      ...m,
      'email': 'mira@example.com',
      'committer': 'Mira',
      'committer_date': m['date'],
      'message': [for (var i = 0; i < 40; i++) 'A line of the message, number $i.'].join('\n'),
      'files': [
        {
          'path': 'lib/large.dart',
          'status': 'modified',
          'additions': lines ~/ 3,
          'deletions': lines ~/ 3,
          'hunks': [
            {
              'header': '@@ -1,${lines * 2 ~/ 3} +1,${lines * 2 ~/ 3} @@',
              'old_start': 1,
              'old_count': lines * 2 ~/ 3,
              'new_start': 1,
              'new_count': lines * 2 ~/ 3,
              'lines': [
                for (var i = 0; i < lines ~/ 3; i++) ...[
                  {'kind': 'context', 'text': '$i $text', 'old': 2 * i + 1, 'new': 2 * i + 1},
                  {'kind': 'del', 'text': '$i old $text', 'old': 2 * i + 2},
                  {'kind': 'add', 'text': '$i new $text', 'new': 2 * i + 2},
                ],
              ],
            },
          ],
        },
      ],
    });
  }
}

/// What a frame of a divider drag costs, on 500 commits with 12 lanes and a 3,000 line diff. The
/// times are printed, not judged: this is a debug build on a fake clock.
void main() {
  for (final layout in [DiffLayout.unified, DiffLayout.sideBySide]) {
    for (final wrap in [false, true]) {
      testWidgets('a drag of the History divider, ${layout.name}, wrap $wrap', (t) async {
        Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_history_')).path;
        addTearDown(() => Prefs.baseOverride = null);
        final commits = [
          for (var i = 0; i < 12; i++) c('w$i', ['m400'], 'work $i on a branch of its own', ['PR-work-$i']),
          for (var i = 0; i < 488; i++) c('m$i', i == 487 ? [] : ['m${i + 1}'], 'commit $i with a subject of some length', i == 0 ? ['main'] : []),
        ];
        final branches = [
          {'name': 'main', 'sha': 'm0', 'current': true},
          for (var i = 0; i < 12; i++) {'name': 'PR-work-$i', 'sha': 'w$i'},
        ];
        final session = Session(prefs: Prefs.load())
          ..backend = _LargeDiffBackend(commits: commits, branches: branches)
          ..repo = RepoInfo({'cwd': '/repo', 'root': '/repo'});
        final state = HistoryState(session);
        addTearDown(() {
          state.dispose();
          session.dispose();
        });
        session.diffPrefs.setLayout(layout);
        if (session.diffPrefs.wrap != wrap) session.diffPrefs.toggleWrap();
        await t.binding.setSurfaceSize(const Size(1800, 1000));
        addTearDown(() => t.binding.setSurfaceSize(null));
        await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: HistoryView(state: state))));
        t.state<HistoryViewState>(find.byType(HistoryView)).focus.requestFocus();
        for (var i = 0; i < 5; i++) {
          await t.pump();
        }
        expect(find.byType(DiffView), findsOneWidget);
        final diff = t.widget(find.byType(DiffView));

        const span = 'history.resizeDetail/paint';
        UiTiming.instance.samples.remove(span);
        final g = await t.startGesture(t.getCenter(find.byType(PaneLeftEdge)), kind: PointerDeviceKind.mouse);
        for (var frame = 0; frame < 60; frame++) {
          final dx = frame < 30 ? -6.0 : 6.0;
          await g.moveBy(Offset(dx, 0));
          await g.moveBy(Offset(dx, 0));
          await t.pump(const Duration(milliseconds: 16));
        }
        await g.up();
        await t.pump(const Duration(milliseconds: 400));
        expect(t.takeException(), isNull);
        expect(identical(t.widget(find.byType(DiffView)), diff), isTrue);
        final samples = UiTiming.instance.samples[span]!;
        expect(samples, hasLength(60));
        debugPrint('MEASURE $span ${layout.name} wrap=$wrap: ${UiTiming.stats(samples)} ms');
      }, timeout: const Timeout(Duration(seconds: 60)));
    }
  }
}
