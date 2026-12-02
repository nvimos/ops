import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/active_dir_header.dart';
import 'package:nvimos_poc/ui/mode_rail.dart' show Mode, ModeRail;
import 'package:nvimos_poc/ui/nvim_logo.dart';
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/status_bar.dart';
import 'package:nvimos_poc/ui/theme.dart';
import 'support/temp_dirs.dart';
import 'support/tooltip_semantics.dart';
import 'support/view_backend.dart';

Widget _app(Widget child) => MaterialApp(theme: buildTheme(), home: Scaffold(body: Center(child: child)));

void main() {
  testWidgets('the backend indicator: a desktop for local, the Neovim mark for nvim, and says which', (t) async {
    await t.pumpWidget(_app(const BackendIndicator(kind: BackendKind.local, connected: true)));
    expect(find.byIcon(Icons.desktop_windows_outlined), findsOneWidget);
    expect(find.byTooltip('Backend is local'), findsOneWidget);

    await t.pumpWidget(_app(const BackendIndicator(kind: BackendKind.nvim, connected: true)));
    expect(find.byType(NvimLogo), findsOneWidget);
    expect(find.byTooltip('Backend is nvim'), findsOneWidget);
    await expectTooltipsInSemantics(t);
  });

  // In the shell: only there do the bar's items merge into the node above them.
  testWidgets('every tooltip of the shell and its status bar has its own semantics node', (t) async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_status_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    final s = Session(port: 1) // never connected: no sockets on the fake clock
      ..repo = RepoInfo({'cwd': '/repo', 'root': '/repo', 'head': 'main'});
    addTearDown(s.dispose);
    await t.binding.setSurfaceSize(const Size(1400, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await t.pump();
    expect(find.byTooltip('Backend is nvim'), findsOneWidget);
    expect(find.byTooltip('Active Directory'), findsNothing, reason: 'moved to the header (TASK-248)');
    await expectTooltipsInSemantics(t);
  });

  testWidgets('the Active Directory header: in the repository modes only, with directory and branch', (t) async {
    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_header_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    final s = Session(port: 1)
      ..backend = ViewBackend()
      ..conn = Conn.connected
      ..repo = RepoInfo({'cwd': '/repo', 'root': '/repo', 'head': 'main'});
    await t.binding.setSurfaceSize(const Size(1400, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await t.pump();
    for (final m in Mode.values) {
      t.widget<ModeRail>(find.byType(ModeRail)).onSelect(m);
      await t.pump();
      await t.pump();
      final shows = ActiveDirHeader.modes.contains(m);
      expect(find.byType(ActiveDirHeader), shows ? findsOneWidget : findsNothing, reason: '$m');
      if (!shows) continue;
      expect(find.text('/repo'), findsOneWidget, reason: '$m');
      expect(find.byTooltip('Active Directory'), findsOneWidget);
      expect(find.byTooltip('Current branch'), findsOneWidget);
    }
    t.widget<ModeRail>(find.byType(ModeRail)).onSelect(Mode.changes);
    await t.pump();
    await expectTooltipsInSemantics(t);

    // a checkout: the new branch with "…" at the click, the plain name once the repository says so
    s.switchingTo.value = 'feature';
    await t.pump();
    expect(find.text('feature…'), findsOneWidget);
    s.switchDone('feature');
    await t.pump();
    expect(find.text('feature…'), findsOneWidget, reason: 'the repository still says main');
    s.repo = RepoInfo({'cwd': '/repo', 'root': '/repo', 'head': 'feature'});
    s.notifyListeners();
    await t.pump();
    expect(find.text('feature'), findsOneWidget);
    expect(s.switchingTo.value, isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
    await t.pump(const Duration(seconds: 2));
  });

  // flutter test always runs with kDebugMode; release absence is the `if (kDebugMode)` gate.
  testWidgets('Inspect toggles Flutter widget select mode', (t) async {
    expect(kDebugMode, isTrue);
    final notifier = WidgetsBinding.instance.debugShowWidgetInspectorOverrideNotifier;
    notifier.value = false;
    addTearDown(() => notifier.value = false);

    Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_inspect_')).path;
    addTearDown(() => Prefs.baseOverride = null);
    final s = Session(port: 1)..repo = RepoInfo({'cwd': '/repo', 'root': '/repo', 'head': 'main'});
    addTearDown(s.dispose);
    await t.pumpWidget(SessionScope(
      session: s,
      child: MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(body: Align(alignment: Alignment.topCenter, child: StatusBar())),
      ),
    ));
    await t.pump();

    expect(find.byTooltip('Inspect: click an element to see its Flutter class'), findsOneWidget);
    final icon = find.byIcon(Icons.filter_center_focus);
    expect(icon, findsOneWidget);
    expect(notifier.value, isFalse);

    await t.tap(icon);
    await t.pump();
    expect(notifier.value, isTrue);
    expect(t.widget<Icon>(icon).color, C.yellow);

    // While select mode is on, WidgetInspector intercepts taps; drive the button directly.
    final ink = t.widget<InkWell>(find.ancestor(of: icon, matching: find.byType(InkWell)));
    ink.onTap!();
    await t.pump();
    expect(notifier.value, isFalse);
    expect(t.widget<Icon>(icon).color, C.muted);
  });
}
