import 'dart:async';

import 'package:flutter/foundation.dart';

import '../backend/backend.dart';
import '../timing/ui_timing.dart';
import 'session.dart';

/// How often History fetches the remotes while it is shown.
const autoFetchEvery = Duration(minutes: 5);

/// History's own fetch of the remotes (OpenSpec change `ops-remote-branches`, TASK-263): once on
/// showing the mode when the last fetch is older than [every], then every [every], while the mode is
/// shown and "Fetch remotes automatically in History" is on for the repository. One fetch at a time;
/// [onMoved] runs only when a ref moved. A failure is a note ([note], [tip]), never a snackbar.
class HistoryAutoFetch extends ChangeNotifier {
  HistoryAutoFetch(
    this.session, {
    required this.isActive,
    required this.onMoved,
    this.every = autoFetchEvery,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    session.addListener(sync);
    session.fetchSettingChanged.addListener(sync);
  }

  final Session session;
  final bool Function() isActive;
  final VoidCallback onMoved;
  final Duration every;
  final DateTime Function() _now;

  Timer? _timer;
  String? _root;
  DateTime? _last;
  bool _busy = false;
  bool _lacks = false;
  bool _disposed = false;
  String? _error;
  Map<String, String> _failed = const {};

  bool get busy => _busy;

  /// The older relay has no fetch: nothing is tried again this session.
  bool get relayLacks => _lacks;

  /// When the last fetch got through (some remote at least); null before the first.
  DateTime? get last => _last;

  /// The timer is running.
  bool get running => _timer != null;

  bool get _wanted =>
      !_disposed && !_lacks && isActive() && session.backend != null && session.repo != null && session.fetchRemotes;

  /// Start, stop or restart the timer for what is true now: shown, set on, a repository, a relay
  /// that can fetch. Called when the mode is shown or hidden, the repository or the setting changes.
  void sync() {
    if (!_wanted) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    final root = session.repo?.root;
    if (_timer != null && root == _root) return;
    _timer?.cancel();
    if (root != _root) {
      _root = root;
      _last = null;
      _error = null;
      _failed = const {};
    }
    _timer = Timer.periodic(every, (_) => fetchNow());
    final at = _last;
    if (at == null || _now().difference(at) >= every) fetchNow();
  }

  /// One fetch of every remote, unless one is running.
  Future<void> fetchNow() => UiTiming.instance.time('history.autoFetch', _fetch);

  Future<void> _fetch() async {
    final b = session.backend;
    if (b == null || _busy || _disposed) return;
    final root = _root;
    _busy = true;
    notifyListeners();
    try {
      final r = await b.fetch();
      if (_disposed || root != session.repo?.root) return;
      _error = null;
      _failed = r.failed;
      _last = _now();
      if (r.moved && isActive()) onMoved();
    } on RelayLacks {
      _lacks = true;
      _timer?.cancel();
      _timer = null;
    } catch (e) {
      if (_disposed || root != session.repo?.root) return;
      _error = '$e'.replaceFirst('Bad state: ', '').trim();
      _failed = const {};
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// The quiet line of the header: null when there is nothing to say (the setting is off, or no fetch
  /// has run yet).
  String? get note {
    if (_lacks) return 'fetch needs a newer relay';
    if (!session.fetchRemotes) return null;
    if (_busy) return 'fetching…';
    if (_error != null) return 'fetch failed';
    final at = _last;
    if (at == null) return null;
    final unreachable = _failed.keys.join(', ');
    return 'fetched ${_clock(at)}${unreachable.isEmpty ? '' : ' · $unreachable unreachable'}';
  }

  /// The note's tooltip: the whole reason.
  String? get tip {
    if (_lacks) return 'The relay is older than the fetch call, so History does not fetch on its own. Update ../nvimos-relay';
    if (_error != null) return _error;
    if (note == null) return null;
    if (_failed.isNotEmpty) return [for (final e in _failed.entries) '${e.key}: ${e.value}'].join('\n');
    return 'History fetches the remotes on its own every ${every.inMinutes} minutes while it is shown';
  }

  static String _clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    session.removeListener(sync);
    session.fetchSettingChanged.removeListener(sync);
    super.dispose();
  }
}
