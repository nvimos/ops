import 'package:material_ui/material_ui.dart';

import '../../state/history.dart';
import '../dates.dart';
import '../theme.dart';
import '../widgets.dart';
import 'graph_list.dart';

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
        Expanded(child: _Body(map: map)),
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

/// Where the blocks stand: a column pitch and a tier pitch, with a gap under each block for the bar.
class LanesGeometry {
  const LanesGeometry(this.map);

  final LanesMap map;

  static const padX = 16.0, padY = 16.0, blockWidth = 188.0, blockHeight = 92.0, gapX = 14.0, gapY = 44.0;

  double get width => padX * 2 + map.columns * blockWidth + (map.columns - 1) * gapX;
  double get height => padY * 2 + map.tiers * blockHeight + (map.tiers - 1) * gapY;
  double left(LaneBranch b) => padX + b.column * (blockWidth + gapX);
  double top(LaneBranch b) => padY + b.tier * (blockHeight + gapY);
  double centerX(LaneBranch b) => left(b) + blockWidth / 2;

  /// The y of the bar under the blocks of [tier].
  double barY(int tier) => padY + tier * (blockHeight + gapY) + blockHeight + gapY / 2;
}

class _Body extends StatelessWidget {
  const _Body({required this.map});

  final LanesMap map;

  @override
  Widget build(BuildContext context) {
    final g = LanesGeometry(map);
    return SingleChildScrollView(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: g.width,
          height: g.height,
          child: Stack(
            children: [
              Positioned.fill(child: CustomPaint(painter: _LinePainter(g))),
              for (final b in map.branches)
                Positioned(
                  left: g.left(b),
                  top: g.top(b),
                  width: LanesGeometry.blockWidth,
                  height: LanesGeometry.blockHeight,
                  child: _Block(branch: b),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A branch: its pill as in the graph, how far it is from its parent, and its newest subjects.
class _Block extends StatelessWidget {
  const _Block({required this.branch});

  final LaneBranch branch;

  String get _note {
    final own = '${branch.ahead} commit${branch.ahead == 1 ? '' : 's'}';
    return branch.isBase ? 'base · $own' : 'on ${branch.parentName} · $own';
  }

  @override
  Widget build(BuildContext context) {
    final color = branchColor(branch.name);
    return Semantics(
      container: true,
      label: '${branch.name}, $_note',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: C.surface,
          border: Border(top: BorderSide(color: color, width: 2), left: const BorderSide(color: C.border), right: const BorderSide(color: C.border), bottom: const BorderSide(color: C.border)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
          child: SelectionContainer.disabled(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [Flexible(child: LabelPill(branch.name, color: color, note: _note))]),
                const SizedBox(height: 4),
                Text('$_note · ${age(branch.date)}', style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis),
                for (final s in branch.subjects)
                  Text(s, style: T.small.copyWith(color: C.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A line down from each parent to a bar under its tier, and one down from the bar to each child.
class _LinePainter extends CustomPainter {
  _LinePainter(this.g);

  final LanesGeometry g;

  @override
  void paint(Canvas canvas, Size size) {
    final byName = {for (final b in g.map.branches) b.name: b};
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final children = <String, List<LaneBranch>>{};
    for (final b in g.map.branches) {
      if (b.parentName != null) children.putIfAbsent(b.parentName!, () => []).add(b);
    }
    for (final MapEntry(key: parentName, value: kids) in children.entries) {
      final parent = byName[parentName]!;
      final y = g.barY(parent.tier);
      final xs = [g.centerX(parent), for (final k in kids) g.centerX(k)]..sort();
      paint.color = branchColor(parentName);
      canvas.drawLine(Offset(g.centerX(parent), g.top(parent) + LanesGeometry.blockHeight), Offset(g.centerX(parent), y), paint);
      canvas.drawLine(Offset(xs.first, y), Offset(xs.last, y), paint);
      for (final k in kids) {
        paint.color = branchColor(k.name);
        canvas.drawLine(Offset(g.centerX(k), y), Offset(g.centerX(k), g.top(k)), paint);
      }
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
