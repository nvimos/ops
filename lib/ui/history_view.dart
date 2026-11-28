import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../backend/models.dart';
import '../state/diff_prefs.dart';
import '../state/history.dart';
import 'diff_view.dart';
import 'history/commit_detail.dart';
import 'history/graph_list.dart';
import 'key_sequence.dart';
import 'nav_keys.dart';
import 'reveal.dart';
import 'theme.dart';
import 'view_bar.dart';
import 'widgets.dart';

/// The History mode: the graph of the local branches on the left, the selected commit's detail and
/// the diff of one of its files on the right. Keys: j / k move, Right / Left go list → files →
/// diff and back, `y` copies the hash, `r` reloads.
class HistoryView extends StatefulWidget {
  const HistoryView({super.key, required this.state, this.onRail});

  final HistoryState state;
  final VoidCallback? onRail;

  @override
  State<HistoryView> createState() => HistoryViewState();
}

class HistoryViewState extends State<HistoryView> {
  final focus = FocusNode(debugLabel: 'history');
  final _listScroll = ScrollController();
  final _diffScroll = ScrollController();
  static const _far = 1 << 20;
  late final _keys = KeySequence({
    'gg': () => _move(-_far),
    'G': () => _move(_far),
    'y': _copyHash,
    'r': st.refresh,
  });

  HistoryState get st => widget.state;
  DiffPrefs get _prefs => st.session.diffPrefs;

  @override
  void initState() {
    super.initState();
    st.selection.addListener(_reveal);
    st.file.addListener(_resetDiff);
    focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    st.selection.removeListener(_reveal);
    st.file.removeListener(_resetDiff);
    focus.dispose();
    _listScroll.dispose();
    _diffScroll.dispose();
    super.dispose();
  }

  /// The first time the mode gets the keys it loads the graph.
  void _onFocus() {
    if (focus.hasFocus) st.ensureLoaded();
  }

  void _reveal() {
    final s = st.selection.value;
    if (s != null) revealRange(_listScroll, s * graphRowHeight, graphRowHeight);
  }

  void _resetDiff() {
    if (_diffScroll.hasClients) _diffScroll.jumpTo(0);
  }

  void _move(int delta) => st.move(delta);

  void _copyHash() {
    final sha = st.selectedRow?.commit.sha;
    if (sha != null) Clipboard.setData(ClipboardData(text: sha));
  }

  void _scrollDiff(int lines) {
    if (!_diffScroll.hasClients) return;
    final p = _diffScroll.position;
    _diffScroll.jumpTo((p.pixels + lines * 18.0).clamp(p.minScrollExtent, p.maxScrollExtent));
  }

  void _tap(int row) {
    st.select(row);
    st.pane.value = HistoryPane.list;
    focus.requestFocus();
  }

  void _tapFile(int i) {
    st.openFile(i);
    focus.requestFocus();
  }

  void _tapParent(String sha) {
    st.selectSha(sha);
    focus.requestFocus();
  }

  void _onLayout(DiffLayout l) => _prefs.setLayout(l == DiffLayout.conflict ? DiffLayout.unified : l);

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.enter && st.pane.value == HistoryPane.files) {
      st.movePane(1);
      return KeyEventResult.handled;
    }
    final nav = _keys.pending ? null : navKey(e);
    if (nav == null) return _keys.press(e.character) ? KeyEventResult.handled : KeyEventResult.ignored;
    if (nav.vertical) {
      st.pane.value == HistoryPane.diff ? _scrollDiff(nav.delta * (nav.big ? 10 : 3)) : _move(nav.delta * (nav.big ? 10 : 1));
    } else if (nav.dir == NavDir.left && st.pane.value == HistoryPane.list) {
      widget.onRail?.call();
    } else {
      st.movePane(nav.delta);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focus,
    onKeyEvent: _onKey,
    child: Column(
      children: [
        ListenableBuilder(
          listenable: _prefs,
          builder: (context, _) => ViewBar(layout: _prefs.layout, mergeOpen: false, onLayout: _onLayout),
        ),
        Expanded(
          child: Row(
            children: [
              Expanded(flex: 5, child: _graphPane()),
              const VerticalDivider(width: 1, color: C.border),
              Expanded(flex: 6, child: _detailPane()),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _graphPane() => ListenableBuilder(
    listenable: st,
    builder: (context, _) => Column(
      children: [
        PaneHeader(title: Text(_title()), trailing: [_refresh()]),
        Expanded(child: _graphBody()),
      ],
    ),
  );

  String _title() {
    final g = st.graph;
    return g == null ? 'History' : 'History · ${g.rows.length} commits';
  }

  Widget _refresh() => Semantics(
    container: true,
    child: st.loading
        ? const Spinner()
        : IconAction(icon: Icons.refresh, tooltip: 'Reload the history (r)', onPressed: st.refresh),
  );

  Widget _graphBody() {
    final g = st.graph;
    if (st.error != null) return Empty(st.error!);
    if (g == null) return st.loading ? const Center(child: Spinner()) : const Empty('Open the mode to load the history');
    if (g.rows.isEmpty) return const Empty('No commits');
    return GraphList(graph: g, selected: st.selection, onTap: _tap, scroll: _listScroll);
  }

  Widget _detailPane() => ListenableBuilder(
    listenable: Listenable.merge([st.selection, st.detail, st.detailError, st.file, st.pane, _prefs]),
    builder: (context, _) => _detail(),
  );

  Widget _detail() {
    final g = st.graph, row = st.selectedRow;
    if (g == null || row == null) return const Empty('Pick a commit');
    final info = st.detail.value;
    final err = st.detailError.value;
    return Column(
      children: [
        SizedBox(
          height: 300,
          child: err != null
              ? Empty(err)
              : CommitDetail(
                  graph: g,
                  row: row,
                  info: info,
                  file: st.file.value,
                  filesActive: st.pane.value == HistoryPane.files,
                  onParent: _tapParent,
                  onFile: _tapFile,
                ),
        ),
        const Divider(height: 1, color: C.border),
        Expanded(child: _diff(info)),
      ],
    );
  }

  Widget _diff(CommitInfo? info) {
    if (info == null || info.files.isEmpty) return const Empty('No files changed');
    final f = info.files[(st.file.value ?? 0).clamp(0, info.files.length - 1)];
    return DiffView(
      file: f,
      sideBySide: _prefs.layout == DiffLayout.sideBySide,
      wrap: _prefs.wrap,
      hunkHeaders: _prefs.hunkHeaders,
      scroll: _diffScroll,
    );
  }
}
