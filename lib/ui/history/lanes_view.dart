import 'package:flutter/gestures.dart' show DragStartBehavior, PointerDeviceKind;
import 'package:material_ui/material_ui.dart';

import '../../state/history.dart';
import '../dates.dart';
import '../theme.dart';
import '../widgets.dart';
import 'graph_list.dart';
import 'lanes_merge.dart';

/// The Lanes view: every branch not merged into the base is a column of its own, the stacks read
/// downwards, and no line crosses another. Loading, an error with its retry, an empty state, or the
/// columns.
class LanesView extends StatelessWidget {
  const LanesView({super.key, required this.state});

  final HistoryState state;

  @override
  Widget build(BuildContext context) {
    final error = state.unmergedError;
    if (error != null) return _ErrorPane(message: error, onRetry: () => state.loadUnmerged(force: true));
    final map = state.lanesMap;
    if (map == null) {
      return state.unmergedLoading || state.loading ? const Center(child: Spinner()) : const Empty('No local branches to show');
    }
    if (map.branches.length <= 1) return Empty('No unmerged branches off ${map.base}.');
    return Column(
      children: [
        _Legend(map: map),
        const Divider(height: 1, color: C.border),
        Expanded(child: _Body(state: state, map: map)),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.map});

  final LanesMap map;

  @override
  Widget build(BuildContext context) {
    final n = map.branches.length;
    final text = StringBuffer('$n branch${n == 1 ? '' : 'es'} · ${map.stacked} unmerged · ${map.tiers} deep');
    if (map.notLoaded > 0) text.write(' · ${map.notLoaded} not loaded');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
      child: Align(alignment: Alignment.centerLeft, child: Text('$text', style: T.small)),
    );
  }
}

/// Where the pills stand: a column pitch and a tier pitch (newer above older).
class LanesGeometry {
  const LanesGeometry(this.map);

  final LanesMap map;

  /// The left pad has room for a whole name beside the first column (a pill centred on its line).
  static const padX = 90.0, padY = 16.0, blockWidth = 136.0, blockHeight = 24.0, gapX = 10.0, gapY = 22.0;

  double get width => padX * 2 + map.columns * blockWidth + (map.columns - 1) * gapX;
  double get height => padY * 2 + map.tiers * blockHeight + (map.tiers - 1) * gapY;
  double left(LaneBranch b) => padX + b.column * (blockWidth + gapX);
  /// As in the graph, newer is above older: the base stands at the bottom and the branches stacked
  /// on it rise above it.
  double top(LaneBranch b) => padY + (map.tiers - 1 - b.tier) * (blockHeight + gapY);
  double centerX(LaneBranch b) => left(b) + blockWidth / 2;
}

class _Body extends StatefulWidget {
  const _Body({required this.state, required this.map});

  final HistoryState state;
  final LanesMap map;

  @override
  State<_Body> createState() => _BodyState();
}

enum _LaneAction { merge, detach }

class _BodyState extends State<_Body> {
  /// The branches whose pill shows its whole name (a click toggles it).
  final _whole = <String>{};

  /// The lanes' sideways scroll: the scrollbar shows it and a mouse drag pans it. The list's own
  /// scroll keeps its default.
  final _sideways = ScrollController();

  LanesMap get map => widget.map;

  @override
  void dispose() {
    _sideways.dispose();
    super.dispose();
  }

  void _toggle(LaneBranch b) => setState(() => _whole.remove(b.name) || _whole.add(b.name));

  /// The pill's right-click menu: Merge into its parent (not on the base, which has none) and Detach
  /// worktree (on a branch that is checked out in a linked worktree). Nothing to offer: no menu.
  Future<void> _menu(LaneBranch b, Offset at) async {
    final parent = b.parentName;
    final folder = widget.state.worktrees[b.name];
    if (parent == null && folder == null) return;
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final choice = await showMenu<_LaneAction>(
      context: context,
      position: RelativeRect.fromRect(at & Size.zero, Offset.zero & overlay.size),
      items: [
        if (parent != null) PopupMenuItem(value: _LaneAction.merge, height: 32, child: Text('Merge into $parent')),
        if (folder != null) PopupMenuItem(value: _LaneAction.detach, height: 32, child: Text('Detach worktree')),
      ],
    );
    if (!mounted) return;
    switch (choice) {
      case _LaneAction.merge:
        await mergeLane(context, widget.state, b);
      case _LaneAction.detach:
        await detachLane(context, widget.state, b);
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = LanesGeometry(map);
    // The pills that show their whole name come last, so they are drawn over their neighbours.
    final ordered = [...map.branches.where((b) => !_whole.contains(b.name)), ...map.branches.where((b) => _whole.contains(b.name))];
    final behavior = ScrollConfiguration.of(context);
    // The wheel stays the list's: the sideways view is the inner one, but it claims the wheel
    // only when it has a sideways delta to use (a trackpad's dx, or shift flipping a vertical
    // one), so a plain wheel falls through to the list. history_view_test pins it.
    return Scrollbar(
      controller: _sideways,
      thumbVisibility: true,
      // The lanes' own scroll, not the list's: only the sideways notifications move the thumb.
      notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
      child: SingleChildScrollView(
        child: ScrollConfiguration(
          // A mouse drag pans the lanes; desktop leaves the mouse out of the drag devices.
          behavior: behavior.copyWith(dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse}),
          child: SingleChildScrollView(
            controller: _sideways,
            scrollDirection: Axis.horizontal,
            // From the pointer's down: a fast mouse drag can arrive as one big move, and the
            // slop before the drag is accepted would be dropped (the content would not follow).
            dragStartBehavior: DragStartBehavior.down,
            child: SizedBox(
              width: g.width,
              height: g.height,
              child: Stack(
                children: [
                  Positioned.fill(child: CustomPaint(painter: _LinePainter(g))),
                  for (final b in ordered) _placed(g, b),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A pill in its column box, cut to the box's width; a whole one is as wide as its name, centred
  /// on the column's line all the same.
  Widget _placed(LanesGeometry g, LaneBranch b) {
    final whole = _whole.contains(b.name);
    final block = _Block(
      branch: b,
      whole: whole,
      worktree: widget.state.worktrees[b.name],
      onTap: () => _toggle(b),
      onMenu: (at) => _menu(b, at),
    );
    return whole
        ? Positioned(
            key: ValueKey(b.name),
            left: g.centerX(b),
            top: g.top(b),
            height: LanesGeometry.blockHeight,
            child: FractionalTranslation(translation: const Offset(-0.5, 0), child: Align(widthFactor: 1, child: block)),
          )
        : Positioned(
            key: ValueKey(b.name),
            left: g.left(b),
            top: g.top(b),
            width: LanesGeometry.blockWidth,
            height: LanesGeometry.blockHeight,
            child: Align(child: block),
          );
  }
}

/// A branch: its pill, as the graph draws it; what it sits on and its commit count are in the
/// tooltip, as in the graph. A click shows its whole name or cuts it again; a right click opens the
/// menu.
class _Block extends StatelessWidget {
  const _Block({required this.branch, required this.whole, required this.onTap, required this.onMenu, this.worktree});

  final LaneBranch branch;
  final bool whole;

  /// The linked worktree that has the branch checked out, when one does.
  final String? worktree;
  final VoidCallback onTap;
  final ValueChanged<Offset> onMenu;

  String get _note {
    final own = '${branch.ahead} commit${branch.ahead == 1 ? '' : 's'} · ${age(branch.date)}';
    final where = branch.isBase ? 'base · $own' : 'on ${branch.parentName} · $own';
    final tree = worktree == null ? '' : '\nWorktree: $worktree';
    final menu = branch.isBase ? (worktree == null ? '' : '; right click: detach the worktree') : '; right click: merge${worktree == null ? '' : ' or detach the worktree'}';
    return '$where$tree\nClick: ${whole ? 'cut the name' : 'the whole name'}$menu';
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '${branch.name}, $_note',
    onTap: onTap,
    // Centred on its column's line, which runs behind it: the pill is translucent, so it sits on the
    // pane's own colour to hide the line.
    child: GestureDetector(
      onTap: onTap,
      onSecondaryTapUp: (d) => onMenu(d.globalPosition),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: SelectionContainer.disabled(
          child: DecoratedBox(
            decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(10)),
            child: LabelPill(branch.name, color: laneColor(branch), note: _note),
          ),
        ),
      ),
    ),
  );
}

/// The base takes the accent, as in the graph; the others a colour from their name, so a branch
/// keeps its colour between loads and launches.
Color laneColor(LaneBranch b) => b.isBase ? C.accent : branchColor(b.name);

/// The stacks as lines: up from a pill to the next one in its column, and for a fork a line that
/// leaves the parent's pill sideways, runs to the new column (a rounded corner) and rises to the
/// first pill there.
class _LinePainter extends CustomPainter {
  _LinePainter(this.g);

  final LanesGeometry g;

  static const _corner = 10.0;

  @override
  void paint(Canvas canvas, Size size) {
    final byName = {for (final b in g.map.branches) b.name: b};
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (final b in g.map.branches) {
      final parent = byName[b.parentName];
      if (parent == null) continue;
      paint.color = laneColor(b);
      final x = g.centerX(b);
      final bottom = g.top(b) + LanesGeometry.blockHeight;
      final path = Path();
      if (parent.column == b.column) {
        path
          ..moveTo(x, g.top(parent) + LanesGeometry.blockHeight / 2)
          ..lineTo(x, bottom - LanesGeometry.blockHeight / 2);
      } else {
        final y = g.top(parent) + LanesGeometry.blockHeight / 2;
        path
          ..moveTo(g.centerX(parent), y)
          ..lineTo(x - _corner, y)
          ..quadraticBezierTo(x, y, x, y - _corner)
          ..lineTo(x, bottom - LanesGeometry.blockHeight / 2);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => !identical(old.g.map, g.map);
}

class _ErrorPane extends StatelessWidget {
  const _ErrorPane({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, style: T.small, textAlign: TextAlign.center),
          const SizedBox(height: 10),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}
