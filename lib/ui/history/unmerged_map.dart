import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../state/history.dart';
import '../dates.dart';
import '../pointer_tooltip.dart';
import '../theme.dart';
import '../widgets.dart';
import 'graph_list.dart';

/// The unmerged map: the checked-out branch on the left and the local branches not merged into it,
/// fanning out to the right in stacks. Loading, an error with its retry, an empty state, or the map.
class UnmergedMapView extends StatelessWidget {
  const UnmergedMapView({super.key, required this.state});

  final HistoryState state;

  @override
  Widget build(BuildContext context) {
    final error = state.unmergedError;
    if (error != null) {
      return _ErrorPane(
        message: error,
        onRetry: () => state.loadUnmerged(force: true),
      );
    }
    final map = state.unmerged;
    if (map == null) {
      return state.unmergedLoading || state.loading
          ? const Center(child: Spinner())
          : const Empty('No local branches to map');
    }
    if (map.branches.length <= 1) return Empty(_emptyText(map));
    return Column(
      children: [
        _Legend(map: map),
        const Divider(height: 1, color: C.border),
        Expanded(child: _MapBody(map: map)),
      ],
    );
  }

  /// The empty state still says how many unmerged branches sit elsewhere, so it never reads as none.
  static String _emptyText(UnmergedMap map) {
    final n = map.elsewhere;
    final none = 'No unmerged branches off ${map.root}.';
    return n == 0 ? none : '$none $n unmerged branch${n == 1 ? '' : 'es'} elsewhere.';
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.map});

  final UnmergedMap map;

  @override
  Widget build(BuildContext context) {
    final branches = map.branches.length;
    final stacked = map.stacked;
    final elsewhere = map.elsewhere;
    final text = StringBuffer('$branches branch${branches == 1 ? '' : 'es'} · $stacked stacked');
    if (elsewhere > 0) text.write(' · $elsewhere unmerged branch${elsewhere == 1 ? '' : 'es'} elsewhere');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
      child: Align(alignment: Alignment.centerLeft, child: Text('$text', style: T.small)),
    );
  }
}

class _MapBody extends StatelessWidget {
  const _MapBody({required this.map});

  final UnmergedMap map;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final layout = _Layout.of(map, constraints.maxWidth, constraints.maxHeight);
      return SingleChildScrollView(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: layout.width,
            height: layout.height,
            child: Stack(
              children: [
                Positioned.fill(child: CustomPaint(painter: _EdgePainter(layout))),
                for (final node in layout.nodes) _Node(node: node),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// A node in the map: where it is, how big, and its colour.
class _Placed {
  const _Placed(this.branch, this.x, this.y, this.color);

  final UnmergedBranch branch;
  final double x, y;
  final Color color;

  double get size => branch.isRoot ? 18 : 11;
}

class _Layout {
  _Layout(this.nodes, this.width, this.height);

  final List<_Placed> nodes;
  final double width, height;

  /// Depth-first: leaves take the next vertical slot, parents sit centred over their children, and
  /// the root is centred over the whole tree. Deeper stacks get a wider column, up to a limit.
  factory _Layout.of(UnmergedMap map, double viewportWidth, double viewportHeight) {
    const padX = 34.0, padY = 30.0, rowGap = 52.0;
    final children = <String, List<UnmergedBranch>>{};
    for (final b in map.branches) {
      final parent = b.parentName;
      if (parent != null) children.putIfAbsent(parent, () => []).add(b);
    }
    final maxDepth = map.branches.fold(0, (m, b) => math.max(m, b.depth));
    // At least the width of a capped label, so the labels of a parent and its child on one row
    // don't run into each other.
    final column = maxDepth == 0 ? 0.0 : ((viewportWidth - padX * 2) / maxDepth).clamp(_Node.labelWidth + 8, 170.0);

    final ys = <String, double>{};
    var slots = 0;
    double place(UnmergedBranch b) {
      final kids = children[b.name] ?? const <UnmergedBranch>[];
      final double y;
      if (kids.isEmpty) {
        y = padY + slots * rowGap;
        slots++;
      } else {
        final placed = [for (final kid in kids) place(kid)];
        y = (placed.first + placed.last) / 2;
      }
      ys[b.name] = y;
      return y;
    }

    place(map.branches.first);
    final leaves = math.max(1, slots);
    final height = math.max(viewportHeight, padY * 2 + (leaves - 1) * rowGap);
    final width = math.max(viewportWidth, padX * 2 + maxDepth * column);
    final nodes = <_Placed>[
      for (final b in map.branches)
        _Placed(
          b,
          padX + b.depth * column,
          ys[b.name] ?? padY,
          b.isRoot ? C.accent : branchColor(b.name),
        ),
    ];
    return _Layout(nodes, width, height);
  }
}

/// The longest branch label under a node; a longer name is cut to this many characters, the last one
/// an ellipsis, and the tooltip has it in full.
const unmergedLabelMax = 16;

/// [name] as the label under its node: whole up to [max] characters, else cut with `…` at the end.
String unmergedLabel(String name, {int max = unmergedLabelMax}) =>
    name.length <= max ? name : '${name.substring(0, max - 1)}…';

/// A branch: its dot with the name under it. The dot and the label share one tooltip (the full name
/// first), so hovering a cut label shows the whole name.
class _Node extends StatelessWidget {
  const _Node({required this.node});

  final _Placed node;

  /// Room for a label of [unmergedLabelMax] characters, centred under the dot.
  static const labelWidth = 116.0;
  static const _reach = 24.0;

  @override
  Widget build(BuildContext context) {
    final tip = _tooltip(node.branch);
    return Positioned(
      left: node.x - labelWidth / 2,
      top: node.y - _reach / 2,
      width: labelWidth,
      child: Align(
        alignment: Alignment.topCenter,
        child: Tooltip(positionDelegate: pointerTooltipPosition,
          message: tip,
          child: Semantics(
            container: true,
            label: tip,
            child: MouseRegion(
              cursor: SystemMouseCursors.basic,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(width: _reach, height: _reach, child: Center(child: _Dot(node: node))),
                  _NodeLabel(name: node.branch.name, current: node.branch.isRoot),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _tooltip(UnmergedBranch b) {
    final lines = <String>[b.name];
    lines.add(b.isRoot ? 'checked out' : '${b.ahead} commit${b.ahead == 1 ? '' : 's'} ahead of ${b.parentName}');
    if (b.subject.isNotEmpty) lines.add(b.subject);
    lines.add('${dateAndTime(b.date)} · ${age(b.date)}');
    return lines.join('\n');
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.node});

  final _Placed node;

  @override
  Widget build(BuildContext context) => Container(
    width: node.size,
    height: node.size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: node.color,
      border: Border.all(color: C.surface, width: 1.5),
    ),
  );
}

/// The name under a dot, cut to [unmergedLabelMax] characters; the checked-out branch's is brighter.
class _NodeLabel extends StatelessWidget {
  const _NodeLabel({required this.name, required this.current});

  final String name;
  final bool current;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    // the node's semantics label has the full name already
    // and no I-beam over it should the map ever sit in a SelectionArea
    child: SelectionContainer.disabled(
      child: Text(
        unmergedLabel(name),
        style: T.small.copyWith(color: current ? C.text : C.muted),
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.clip,
      ),
    ),
  );
}

class _EdgePainter extends CustomPainter {
  _EdgePainter(this.layout);

  final _Layout layout;

  @override
  void paint(Canvas canvas, Size size) {
    final byName = {for (final n in layout.nodes) n.branch.name: n};
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (final node in layout.nodes) {
      final parent = node.branch.parentName;
      if (parent == null) continue;
      final from = byName[parent];
      if (from == null) continue;
      final start = Offset(from.x + from.size / 2, from.y);
      final end = Offset(node.x - node.size / 2, node.y);
      final bend = (end.dx - start.dx) * 0.5;
      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..cubicTo(start.dx + bend, start.dy, end.dx - bend, end.dy, end.dx, end.dy);
      canvas.drawPath(path, paint..color = node.color);
    }
  }

  @override
  bool shouldRepaint(_EdgePainter old) => !identical(old.layout, layout);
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
