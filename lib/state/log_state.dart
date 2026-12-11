import 'package:flutter/foundation.dart';

import '../local/browser.dart';
import '../tasks/workspace.dart';
import 'action_queue.dart';
import 'session.dart';

/// One line in the Log: an action result or a repository scan.
class LogEntry {
  const LogEntry({required this.at, required this.title, required this.detail, this.error = false, this.taskId});

  final DateTime at;
  final String title;
  final String detail;
  final bool error;

  /// The task this entry is about (a completion): the Log offers to open it.
  final String? taskId;

  String get time {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
  }
}

/// The Log mode's data: the action reports the queue keeps plus the crawler's
/// scans, newest first. It never queries git or the filesystem itself.
class LogState extends ChangeNotifier {
  LogState(this.session) {
    _last = session.actions.reports.lastOrNull;
    session.actions.reportsChanged.addListener(_readReports);
    session.notices.posted.addListener(_onNotice);
    for (final (at, n) in session.notices.history) {
      _entries.insert(0, LogEntry(at: at, title: n.message, detail: n.detail ?? '', error: n.failure));
    }
    _readReports();
  }

  /// A message the UI showed (the notice bar or a note at the bottom). A failed action's notice
  /// repeats the action's own report, already in the Log: not a second line (DeepSeek's review,
  /// 2026-12-10).
  void _onNotice() {
    final n = session.notices.posted.value;
    if (n == null) return;
    final top = _entries.firstOrNull;
    if (n.failure && top != null && top.error && identical(top, _lastReportEntry) &&
        (top.detail == n.detail || top.title == n.message || top.detail.contains(n.message))) {
      return;
    }
    _add(LogEntry(at: DateTime.now(), title: n.message, detail: n.detail ?? '', error: n.failure));
  }

  final Session session;
  final List<LogEntry> _entries = [];

  /// The last action report read. The queue keeps 200 and drops the oldest, so a count of the
  /// reports read stopped at 200 and every later action was missing from the Log (DeepSeek's
  /// review, 2026-12-10).
  ActionResult? _last;
  LogEntry? _lastReportEntry;
  bool _disposed = false;

  List<LogEntry> get entries => List.unmodifiable(_entries);
  bool get isEmpty => _entries.isEmpty;

  void _readReports() {
    final reports = session.actions.reports;
    var from = 0;
    if (_last != null) {
      final at = reports.lastIndexWhere((r) => identical(r, _last));
      if (at >= 0) from = at + 1;
    }
    for (var i = from; i < reports.length; i++) {
      _entries.insert(0, _lastReportEntry = _entry(reports[i]));
    }
    _last = reports.lastOrNull ?? _last;
    _trim();
    notifyListeners();
  }

  static LogEntry _entry(ActionResult result) {
    final failure = result.failure;
    final detail = failure?.detail ??
        [
          'origin: ${result.origin ?? result.name}',
          if (result.command != null) 'command: ${result.command}',
          'changed: ${result.changed}',
        ].join('\n');
    return LogEntry(
      at: DateTime.now(),
      title: failure?.summary ?? '${result.name}: done',
      detail: detail,
      error: !result.ok,
    );
  }

  Workspace? _watched;

  /// Record what the workspace does to a task by itself: a completion (auto-Done) and its undo.
  void watch(Workspace ws) {
    _watched = ws;
    ws.autoStatus.addListener(_onAutoStatus);
    ws.autoStatusUndone.addListener(_onAutoStatusUndone);
  }

  void _onAutoStatus() {
    final a = _watched?.autoStatus.value;
    if (a == null || a.to != 'Done') return;
    _add(LogEntry(
      at: DateTime.now(),
      title: '${a.taskId} completed',
      detail: 'status: ${a.from} -> ${a.to}\nautomatic: every box was ticked',
      taskId: a.taskId,
    ));
  }

  void _onAutoStatusUndone() {
    final a = _watched?.autoStatusUndone.value;
    if (a == null || a.to != 'Done') return;
    _add(LogEntry(
      at: DateTime.now(),
      title: '${a.taskId} completion undone',
      detail: 'status: ${a.to} -> ${a.from}',
      taskId: a.taskId,
    ));
  }

  void _add(LogEntry e) {
    _entries.insert(0, e);
    _trim();
    notifyListeners();
  }

  /// This session's lines for the clipboard: one per entry, oldest first.
  String sessionText() {
    String two(int v) => v.toString().padLeft(2, '0');
    return [
      for (final e in _entries.reversed)
        '${e.at.year}-${two(e.at.month)}-${two(e.at.day)} ${e.time}  ${e.title}'
            '${e.detail.isEmpty ? '' : ' (${e.detail.split('\n').first})'}',
    ].join('\n');
  }

  /// A finished repository scan.
  void addScan(ScanReport report) {
    _entries.insert(0, LogEntry(at: DateTime.now(), title: report.summary, detail: report.detail));
    _trim();
    notifyListeners();
  }

  void clear() {
    if (_entries.isEmpty) return;
    _entries.clear();
    notifyListeners();
  }

  void _trim() {
    if (_entries.length > 200) _entries.removeRange(200, _entries.length);
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    session.actions.reportsChanged.removeListener(_readReports);
    session.notices.posted.removeListener(_onNotice);
    _watched?.autoStatus.removeListener(_onAutoStatus);
    _watched?.autoStatusUndone.removeListener(_onAutoStatusUndone);
    super.dispose();
  }
}
