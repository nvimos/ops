import 'package:flutter/foundation.dart';

import '../backend/models.dart';
import '../query_filter.dart';

/// What a pick does (ops-remote-branches): [pick] takes a revision (Pull request's base and head),
/// [act] does something with a branch (Changes: checkout), [tick] ticks several (History, later).
enum PickMode { pick, act, tick }

/// A row of the branch list: a remote's header, a local branch, or a remote branch.
sealed class PickRow {
  const PickRow();

  /// What the field shows and a pick hands on; null for a header.
  String? get text;
}

/// A remote's section header: it stays even with no branches. [count] counts the rows the filter
/// leaves in the section, [open] whether its rows show.
class HeaderRow extends PickRow {
  const HeaderRow(this.remote, this.url, {required this.open, required this.count});

  final String remote, url;
  final bool open;
  final int count;

  @override
  String? get text => null;
}

/// A local branch with how far it is from its upstream (null: it has none).
class LocalRow extends PickRow {
  const LocalRow(this.name, [this.track]);

  final String name;
  final Track? track;

  @override
  String get text => name;
}

/// A remote branch; [upstreamOf] names the local branch that has it as upstream (when the fold is off).
class RemoteRow extends PickRow {
  const RemoteRow(this.branch, [this.upstreamOf]);

  final RemoteBranch branch;
  final String? upstreamOf;

  @override
  String get text => branch.full;
}

/// The rows of a branch picker and where the cursor is: local branches first, then one section per
/// remote (`origin` first, then alphabetical), collapsed until opened. Typing filters every section,
/// the collapsed ones too, and shows those with a match. No widgets, so a test can drive it.
class BranchPickerState extends ChangeNotifier {
  // ignore: prefer_initializing_formals
  BranchPickerState({this.mode = PickMode.pick, this.fold = false, List<String> names = const []}) : _names = names;

  final PickMode mode;

  /// A remote branch that some local branch has as upstream gets no row of its own (Changes); off, it
  /// keeps its row and says whose upstream it is (Pull request).
  final bool fold;

  List<String> _names;
  RemoteBranches _remotes = RemoteBranches.none();
  String _query = '';
  bool Function(String) _matcher = (_) => true;
  final _open = <String>{};
  List<PickRow>? _rows;

  /// The row the keyboard is on.
  int cursor = 0;

  /// Ticked rows by [PickRow.text] (tick mode).
  final ticked = <String>{};

  List<String> get names => _names;
  RemoteBranches get remotes => _remotes;

  set names(List<String> v) {
    if (identical(v, _names) || listEquals(v, _names)) return;
    _names = v;
    _rows = null;
  }

  void setRemotes(RemoteBranches v) {
    _remotes = v;
    _rows = null;
    notifyListeners();
  }

  /// The text the rows are filtered on (empty: all). No notice: it is read while building.
  void setQuery(String q) {
    final t = q.trim().toLowerCase();
    if (t == _query) return;
    _query = t;
    _matcher = compileQueryMatcher(q);
    _rows = null;
  }

  bool get filtering => _query.isNotEmpty;

  bool isOpen(String remote) => _open.contains(remote);

  void setOpen(String remote, bool open) {
    if (!(open ? _open.add(remote) : _open.remove(remote))) return;
    _rows = null;
    notifyListeners();
  }

  void toggle(String remote) => setOpen(remote, !isOpen(remote));

  /// Every row, in order; one list until something changes.
  List<PickRow> get rows => _rows ??= _build();

  /// The row the keyboard is on, if the cursor is inside the list.
  PickRow? get current => cursor >= 0 && cursor < rows.length ? rows[cursor] : null;

  /// The remote of the section the cursor is in (a header or one of its rows); null on a local row.
  String? get remoteAtCursor => switch (current) {
    HeaderRow(:final remote) => remote,
    RemoteRow(:final branch) => branch.remote,
    _ => null,
  };

  /// Whether [text] names a branch of the list (local or remote), whatever the filter.
  bool knows(String text) => _names.contains(text) || _remotes.branches.any((b) => b.full == text);

  /// The remote branch shown as [text], if there is one.
  RemoteBranch? remoteBranch(String text) => _remotes.branches.where((b) => b.full == text).firstOrNull;

  void moveTo(int i) {
    final n = rows.length;
    cursor = n == 0 ? 0 : i.clamp(0, n - 1);
    notifyListeners();
  }

  /// What a tick of [row] is stored as: the name, the full name of a remote branch, and for a local
  /// branch named like a remote one `heads/<name>` (git's own way to tell them apart).
  String? tickKey(PickRow row) => switch (row) {
    LocalRow(:final name) => remoteBranch(name) != null ? 'heads/$name' : name,
    RemoteRow(:final branch) => branch.full,
    _ => null,
  };

  void toggleTick(PickRow row) {
    final t = tickKey(row);
    if (t == null) return;
    if (!ticked.remove(t)) ticked.add(t);
    notifyListeners();
  }

  /// The remotes with `origin` first, then alphabetical.
  List<Remote> get _sections => [..._remotes.remotes]
    ..sort((a, b) => a.name == 'origin' ? (b.name == 'origin' ? 0 : -1) : (b.name == 'origin' ? 1 : a.name.compareTo(b.name)));

  bool _hit(String s) => _query.isEmpty || _matcher(s.toLowerCase());

  List<PickRow> _build() {
    final rows = <PickRow>[
      for (final n in _names)
        if (_hit(n)) LocalRow(n, _remotes.track[n]),
    ];
    // The local branches that have a remote branch as upstream, by that branch.
    final upstreamOf = <String, String>{};
    for (final e in _remotes.upstream.entries) {
      if (_names.contains(e.key)) upstreamOf.putIfAbsent(e.value, () => e.key);
    }
    for (final r in _sections) {
      final shown = [
        for (final b in _remotes.branches)
          if (b.remote == r.name && _hit(b.full) && !(fold && upstreamOf.containsKey(b.full))) b,
      ];
      final open = isOpen(r.name) || (filtering && shown.isNotEmpty);
      rows.add(HeaderRow(r.name, r.url, open: open, count: shown.length));
      if (open) rows.addAll([for (final b in shown) RemoteRow(b, fold ? null : upstreamOf[b.full])]);
    }
    return rows;
  }
}
