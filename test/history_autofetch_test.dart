import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/backend/backend.dart';
import 'package:nvimos_poc/backend/models.dart';
import 'package:nvimos_poc/state/history.dart';
import 'package:nvimos_poc/state/prefs.dart';
import 'package:nvimos_poc/state/session.dart';
import 'package:nvimos_poc/state/settings.dart';
import 'package:nvimos_poc/ui/history_view.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'history_view_test.dart' show FakeHistoryBackend;
import 'support/temp_dirs.dart';
import 'support/tooltip_semantics.dart';

/// A History backend whose fetch is the test's: [next] says what it does, [gate] holds it open.
class FetchingBackend extends FakeHistoryBackend {
  int fetches = 0, running = 0, maxRunning = 0;
  FetchResult Function() next = () => FetchResult({'failed': <String, String>{}, 'moved': false});
  Object? throwing;
  Completer<void>? gate;

  @override
  Future<FetchResult> fetch({String? remote}) async {
    fetches++;
    maxRunning = ++running > maxRunning ? running : maxRunning;
    try {
      await gate?.future;
      if (throwing != null) throw throwing!;
      return next();
    } finally {
      running--;
    }
  }
}

FetchResult moved([Map<String, String> failed = const {}]) => FetchResult({'failed': failed, 'moved': true});

void main() {
  const every = Duration(minutes: 5);

  setUp(() => Prefs.baseOverride = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_autofetch_')).path);
  tearDown(() => Prefs.baseOverride = null);

  late Session session;
  late HistoryState state;
  late FetchingBackend backend;
  var now = DateTime(2026, 12, 3, 14, 0);

  /// A History state on a fake clock: [now] moves with [pass].
  HistoryState make({String root = '/repo-a'}) {
    backend = FetchingBackend();
    session = Session(prefs: Prefs.load())..backend = backend;
    session.repo = RepoInfo({'cwd': root, 'root': root});
    now = DateTime(2026, 12, 3, 14, 0);
    state = HistoryState(session, fetchEvery: every, now: () => now);
    final (s, ses) = (state, session);
    addTearDown(() {
      s.dispose();
      ses.dispose();
    });
    return state;
  }

  Future<void> pass(WidgetTester t, Duration d) async {
    now = now.add(d);
    await t.pump(d);
    await t.pump();
  }

  testWidgets('shown with no fetch yet: fetches at once, then every interval', (t) async {
    make().active(true);
    await t.pump();
    expect(backend.fetches, 1);
    await pass(t, every);
    expect(backend.fetches, 2);
    await pass(t, every);
    expect(backend.fetches, 3);
    expect(state.autoFetch.note, 'fetched 14:10');
  });

  testWidgets('shown again within the interval: no fetch; after it: one', (t) async {
    make().active(true);
    await t.pump();
    state.active(false);
    await pass(t, const Duration(minutes: 2));
    state.active(true);
    await t.pump();
    expect(backend.fetches, 1, reason: 'the last fetch is 2 minutes old');
    state.active(false);
    await pass(t, const Duration(minutes: 4));
    state.active(true);
    await t.pump();
    expect(backend.fetches, 2);
  });

  testWidgets('hidden: no timer, no fetch', (t) async {
    make().active(true);
    await t.pump();
    state.active(false);
    expect(state.autoFetch.running, isFalse);
    await pass(t, every * 3);
    expect(backend.fetches, 1);
  });

  testWidgets('the setting off stops it, on starts it (global)', (t) async {
    make();
    final settings = SettingsState(session);
    addTearDown(settings.dispose);
    settings.setFetchRemotes(false);
    state.active(true);
    await pass(t, every * 2);
    expect(backend.fetches, 0);
    expect(state.autoFetch.note, isNull);
    settings.setFetchRemotes(true);
    await t.pump();
    expect(backend.fetches, 1);
    settings.setFetchRemotes(false);
    await pass(t, every * 2);
    expect(backend.fetches, 1);
    expect(state.autoFetch.running, isFalse);
  });

  testWidgets('a repository\'s own value beats the global one', (t) async {
    make();
    final settings = SettingsState(session);
    addTearDown(settings.dispose);
    settings.setFetchRemotes(true);
    settings.setFetchRemotesOwn(true);
    settings.setFetchRemotes(false); // this repository only
    state.active(true);
    await pass(t, every * 2);
    expect(backend.fetches, 0);
    settings.setFetchRemotesOwn(false); // back to the global value (on)
    await t.pump();
    expect(backend.fetches, 1);
  });

  testWidgets('another repository starts over: fetches at once', (t) async {
    make().active(true);
    await t.pump();
    expect(backend.fetches, 1);
    session.repo = RepoInfo({'cwd': '/repo-b', 'root': '/repo-b'});
    session.notifyListeners(); // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    await t.pump();
    expect(backend.fetches, 2);
  });

  testWidgets('the graph reloads only when a ref moved', (t) async {
    make().active(true);
    await t.pump();
    final loads = backend.graphCalls.length; // a fetch that moved nothing
    expect(backend.graphCalls, isEmpty);
    backend.next = () => moved();
    await pass(t, every);
    expect(backend.graphCalls.length, greaterThan(loads));
    final after = backend.graphCalls.length;
    backend.next = () => FetchResult({'failed': <String, String>{}, 'moved': false});
    await pass(t, every);
    expect(backend.graphCalls.length, after);
  });

  testWidgets('a remote that failed is named in the note and its tooltip; the fetch still counts', (t) async {
    make();
    backend.next = () => moved({'m1': 'unreachable'});
    state.active(true);
    await t.pump();
    expect(state.autoFetch.note, 'fetched 14:00 · m1 unreachable');
    expect(state.autoFetch.tip, 'm1: unreachable');
  });

  testWidgets('a refused or failed fetch is a quiet note, not an error', (t) async {
    make();
    backend.throwing = StateError('nvimos: fetch refused: core.fsmonitor is set in .git/config');
    state.active(true);
    await t.pump();
    expect(state.autoFetch.note, 'fetch failed');
    expect(state.autoFetch.tip, contains('core.fsmonitor'));
    expect(state.error, isNull);
    backend.throwing = null;
    await pass(t, every);
    expect(state.autoFetch.note, 'fetched 14:05');
  });

  testWidgets('an older relay turns it off for the session with one note', (t) async {
    make();
    backend.throwing = RelayLacks('fetch_start');
    state.active(true);
    await t.pump();
    expect(state.autoFetch.relayLacks, isTrue);
    expect(state.autoFetch.note, 'fetch needs a newer relay');
    await pass(t, every * 3);
    state.active(false);
    state.active(true);
    await t.pump();
    expect(backend.fetches, 1, reason: 'no repeated tries');
    expect(state.autoFetch.running, isFalse);
  });

  testWidgets('never two fetches at once', (t) async {
    make();
    backend.gate = Completer<void>();
    state.active(true);
    await t.pump();
    expect(state.autoFetch.note, 'fetching…');
    await pass(t, every * 2); // two ticks while the first runs
    state.autoFetch.fetchNow();
    await t.pump();
    expect(backend.fetches, 1);
    expect(backend.maxRunning, 1);
    backend.gate!.complete();
    await t.pump();
    await t.pump();
    expect(state.autoFetch.note, startsWith('fetched'));
  });

  testWidgets('a fetch that ends after History was hidden updates the note and reloads nothing', (t) async {
    make();
    backend.gate = Completer<void>();
    backend.next = () => moved();
    state.active(true);
    await t.pump();
    state.active(false);
    backend.gate!.complete();
    await t.pump();
    await t.pump();
    expect(backend.graphCalls, isEmpty);
    expect(state.autoFetch.note, startsWith('fetched'));
  });

  testWidgets('the header shows the note with a tooltip', (t) async {
    make();
    backend.next = () => moved({'m1': 'unreachable'});
    await t.binding.setSurfaceSize(const Size(1400, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    state.active(true);
    await t.pumpWidget(
      MaterialApp(theme: buildTheme(), home: Scaffold(body: HistoryView(state: state))),
    );
    await t.pump();
    await t.pump();
    expect(find.text('fetched 14:00 · m1 unreachable'), findsOneWidget);
    expect(find.byTooltip('m1: unreachable'), findsOneWidget);
    await expectTooltipsInSemantics(t);
  });
}
