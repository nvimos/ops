import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/ui/nvim_logo.dart';
import 'package:nvimos_poc/ui/shell.dart';
import 'package:nvimos_poc/ui/status_bar.dart';
import 'package:nvimos_poc/ui/theme.dart';
import 'support/temp_dirs.dart';
import 'support/tooltip_semantics.dart';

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
    expect(find.byTooltip('Active Directory'), findsOneWidget);
    expect(find.byTooltip('Current branch'), findsOneWidget);
    await expectTooltipsInSemantics(t);
  });
}
