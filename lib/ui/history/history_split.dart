import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/history.dart';
import '../../timing/ui_timing.dart';
import '../resize_badge.dart';
import '../side_pane.dart' show PaneLeftEdge;
import '../theme.dart';
import '../widgets.dart';
import '../pointer_tooltip.dart';

/// The graph and the commit detail side by side with a draggable divider, or one of them when there
/// is no room for both ([HistoryFit]) or the detail is hidden.
///
/// [graph] and [detail] are ready widgets, the same instances on every frame: a drag lays them out
/// and rebuilds neither, and each paints behind its own boundary. The graph stays in the tree
/// (offstage) while the detail has the only room, so it keeps its scroll position.
class HistorySplit extends StatefulWidget {
  const HistorySplit({super.key, required this.state, required this.graph, required this.detail});

  final HistoryState state;
  final Widget graph, detail;

  @override
  State<HistorySplit> createState() => _HistorySplitState();
}

class _HistorySplitState extends State<HistorySplit> {
  /// On while the divider is dragged; only the debug badge listens.
  final _resizing = ValueNotifier(false);
  bool _timed = false;

  HistoryState get st => widget.state;
  HistoryPanes get panes => st.panes;

  late Widget _graph = RepaintBoundary(child: widget.graph);
  late Widget _detail = RepaintBoundary(child: widget.detail);

  @override
  void initState() {
    super.initState();
    st.pane.addListener(_onPane);
  }

  /// The graph goes offstage with its tooltips' owners: a bubble left over it would have no parent
  /// in the semantics tree (the shell does the same on a mode switch).
  void _onPane() {
    if (panes.single) Tooltip.dismissAllToolTips();
  }

  @override
  void didUpdateWidget(HistorySplit old) {
    super.didUpdateWidget(old);
    if (!identical(old.state, widget.state)) {
      old.state.pane.removeListener(_onPane);
      st.pane.addListener(_onPane);
    }
    if (!identical(old.graph, widget.graph)) _graph = RepaintBoundary(child: widget.graph);
    if (!identical(old.detail, widget.detail)) _detail = RepaintBoundary(child: widget.detail);
  }

  @override
  void dispose() {
    st.pane.removeListener(_onPane);
    _resizing.dispose();
    super.dispose();
  }

  void _setResizing(bool on) => _resizing.value = on;

  void _setWidth(double width) {
    _time();
    panes.width.value = width;
  }

  /// From the first move since the last frame to the frame that shows it.
  void _time() {
    if (_timed) return;
    _timed = true;
    final span = UiTiming.instance.span('history.resizeDetail');
    WidgetsBinding.instance.addPostFrameCallback((_) => _timed = false);
    span.markPainted();
  }

  /// The header's button and the keys follow the fit; they hear of it once this frame is done.
  void _reportFit(HistoryFit fit) {
    if (fit == panes.fit.value) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) st.setFit(fit);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([panes.width, panes.detailOn, st.pane]),
    builder: (context, _) => LayoutBuilder(builder: _layout),
  );

  Widget _layout(BuildContext context, BoxConstraints box) {
    final room = box.maxWidth;
    final fit = HistoryFit.of(room);
    _reportFit(fit);
    final single = fit == HistoryFit.single;
    final detailOn = single ? st.pane.value != HistoryPane.list : panes.detailOn.value;
    final graphOn = !single || !detailOn;
    final detail = single ? room : panes.detailWidth(room);
    final graph = single || !detailOn ? room : room - historyDividerWidth - detail;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Offstage(
          key: const ValueKey('graph'),
          offstage: !graphOn,
          child: SizedBox(width: graph, child: ExcludeFocus(excluding: !graphOn, child: _graph)),
        ),
        if (detailOn && !single) _divider(fit, detail, room),
        if (detailOn)
          SizedBox(
            key: const ValueKey('detail'),
            width: detail,
            child: _badged(_detailSide(single), detail, box.maxHeight),
          ),
      ],
    );
  }

  Widget _divider(HistoryFit fit, double detail, double room) => fit == HistoryFit.free
      ? PaneLeftEdge(
          key: const ValueKey('divider'),
          width: detail,
          onWidth: _setWidth,
          onDone: () => panes.saveWidth(room),
          onReset: panes.resetWidth,
          onResize: _setResizing,
        )
      : const SizedBox(
          key: ValueKey('fixed divider'),
          width: historyDividerWidth,
          child: Center(child: VerticalDivider(width: 1, color: C.border)),
        );

  /// Alone, the detail has a bar with the way back to the graph.
  Widget _detailSide(bool single) => Column(
    children: [
      if (single) BackToGraphBar(key: const ValueKey('back'), onPressed: st.toggleDetail),
      Expanded(key: const ValueKey('content'), child: _detail),
    ],
  );

  /// The detail with the debug size badge over it, as [SidePane] has; nothing extra in a release.
  Widget _badged(Widget pane, double width, double height) {
    if (!kDebugMode) return pane;
    return Stack(
      fit: StackFit.passthrough,
      children: [pane, Positioned.fill(child: ResizeBadge(width: width, height: height, dragging: _resizing))],
    );
  }
}

/// The bar above a detail that has the mode to itself: a click on the arrow or the words goes back.
class BackToGraphBar extends StatelessWidget {
  const BackToGraphBar({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Container(
    height: 40,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    alignment: Alignment.centerLeft,
    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.border))),
    child: Semantics(
      container: true,
      child: Tooltip(positionDelegate: pointerTooltipPosition, 
        message: 'Show the graph instead of the commit detail (Left)',
        child: SmallButton('Graph', icon: Icons.arrow_back, onPressed: onPressed),
      ),
    ),
  );
}
