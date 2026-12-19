import 'package:material_ui/material_ui.dart';

import '../../state/merge_chunks.dart';
import '../../state/merge_view.dart';
import '../theme.dart';
import '../widgets.dart';

/// One line of code in the merge view: a fixed height, so a row's height is its line count times
/// this, and the list can jump to a conflict without laying out what is above it.
const mergeLineHeight = 18.0;

const _code = TextStyle(fontFamily: mono, fontSize: 12.5, height: mergeLineHeight / 12.5, color: C.text);
const _strut = StrutStyle(fontFamily: mono, fontSize: 12.5, height: mergeLineHeight / 12.5, forceStrutHeight: true);

/// The band colour of a side's column for a chunk: what that side changed, or the open conflict.
Color? sideBand(MergeChunk c, {required bool ours}) => switch (c.kind) {
  ChunkKind.stable => null,
  ChunkKind.conflict => C.delBg,
  ChunkKind.ours => ours ? C.current : null,
  ChunkKind.theirs => ours ? null : C.current,
  ChunkKind.same => C.current,
};

/// The band colour of the result column: open conflicts red, resolved ones green, safe ones blue.
Color? resultBand(ChunkResult r) => switch (r.how) {
  Resolved.open => C.delBg,
  Resolved.picked || Resolved.edited => r.isConflict || r.took.isNotEmpty ? C.addBg : null,
  Resolved.safe => C.current,
};

/// One aligned row of the merge view: base (when shown), ours, the gutter with its take arrow, the
/// result, the other gutter, theirs. Its height is set by the list (itemExtentBuilder).
class MergeChunkRow extends StatelessWidget {
  const MergeChunkRow({super.key, required this.state, required this.index, required this.result});

  final MergeViewState state;
  final int index;

  /// The result cell, owned by the pane (it keeps the text controllers).
  final Widget result;

  @override
  Widget build(BuildContext context) {
    final r = state.results[index];
    final c = r.chunk;
    final changed = c.kind != ChunkKind.stable;
    return Container(
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: state.cursor == index ? C.accent : Colors.transparent, width: 2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.showBase) Expanded(child: MergeLines(c.base, band: changed ? C.surface2 : null)),
          Expanded(child: MergeLines(c.ours, band: sideBand(c, ours: true))),
          MergeGutter(
            band: sideBand(c, ours: true),
            child: changed ? _Take('→', 'Take ours into the result (Alt+Left)', () => state.takeOurs(index)) : null,
          ),
          Expanded(child: result),
          MergeGutter(
            band: sideBand(c, ours: false),
            child: changed ? _Take('←', 'Take theirs into the result (Alt+Right)', () => state.takeTheirs(index)) : null,
          ),
          Expanded(child: MergeLines(c.theirs, band: sideBand(c, ours: false))),
        ],
      ),
    );
  }
}

/// A column's lines for one chunk, unwrapped, on its band colour.
class MergeLines extends StatelessWidget {
  const MergeLines(this.lines, {super.key, this.band});

  final List<String> lines;
  final Color? band;

  @override
  Widget build(BuildContext context) => Container(
    color: band,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    alignment: Alignment.topLeft,
    child: Text(lines.join('\n'), style: _code, strutStyle: _strut, softWrap: false, overflow: TextOverflow.clip),
  );
}

/// The strip between a side and the result: the band carries over (the connector), with the arrow
/// that takes that side.
class MergeGutter extends StatelessWidget {
  const MergeGutter({super.key, this.band, this.child});

  final Color? band;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Container(
    width: 24,
    color: band?.withValues(alpha: 0.5),
    alignment: Alignment.topCenter,
    child: child,
  );
}

class _Take extends StatelessWidget {
  const _Take(this.arrow, this.tip, this.onTap);

  final String arrow, tip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tip(
    tip,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          height: mergeLineHeight,
          width: 24,
          child: Center(child: Text(arrow, style: const TextStyle(color: C.accent, fontSize: 14))),
        ),
      ),
    ),
  );
}

/// The result of one chunk: editable text, and for a chunk either side changed the buttons that
/// take both sides (each order), the suggestion, and undo back to the open conflict.
class MergeResultCell extends StatelessWidget {
  const MergeResultCell({super.key, required this.state, required this.index, required this.controller});

  final MergeViewState state;
  final int index;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final r = state.results[index];
    return Container(
      color: resultBand(r),
      padding: const EdgeInsets.only(left: 6),
      child: Stack(
        children: [
          TextField(
            controller: controller,
            maxLines: null,
            style: _code,
            strutStyle: _strut,
            decoration: const InputDecoration.collapsed(hintText: ''),
            onChanged: (v) => state.edit(index, v),
          ),
          if (r.chunk.kind != ChunkKind.stable) Positioned(top: 0, right: 2, child: _ResultActions(state: state, index: index)),
        ],
      ),
    );
  }
}

class _ResultActions extends StatelessWidget {
  const _ResultActions({required this.state, required this.index});

  final MergeViewState state;
  final int index;

  @override
  Widget build(BuildContext context) {
    final r = state.results[index];
    final s = r.chunk.suggestion;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (r.took.isNotEmpty || r.how == Resolved.safe)
          Text(r.how == Resolved.safe ? 'safe ' : '${r.took} ', style: T.tiny),
        _Act(Icons.call_merge, 'Combine line by line: each side\'s change (Alt+C)', () => state.takeCombined(index)),
        _Act(Icons.vertical_align_bottom, 'Take both, ours first (Alt+Down)', () => state.takeBoth(index)),
        _Act(Icons.vertical_align_top, 'Take both, theirs first (Alt+Up)', () => state.takeBoth(index, theirsFirst: true)),
        if (s != null) _Act(Icons.auto_fix_high, 'Take the ${s.source} suggestion: ${s.reason}', () => state.takeSuggestion(index)),
        if (!r.open) _Act(Icons.undo, 'Back to the open conflict', () => state.reopen(index)),
      ],
    );
  }
}

class _Act extends StatelessWidget {
  const _Act(this.icon, this.tip, this.onTap);

  final IconData icon;
  final String tip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tip(
    tip,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(2), child: Icon(icon, size: 14, color: C.muted)),
      ),
    ),
  );
}

/// Shown above the rows: what each column is.
class MergeHeader extends StatelessWidget {
  const MergeHeader({super.key, required this.state, required this.ours, required this.theirs});

  final MergeViewState state;
  final String ours, theirs;

  @override
  Widget build(BuildContext context) => Container(
    color: C.surface2,
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        if (state.showBase) const Expanded(child: _Head('base (common ancestor)')),
        Expanded(child: _Head('ours: $ours')),
        const SizedBox(width: 24),
        Expanded(child: _Head('result${state.openCount == 0 ? '' : ' · ${state.openCount} open'}')),
        const SizedBox(width: 24),
        Expanded(child: _Head('theirs: $theirs')),
      ],
    ),
  );
}

class _Head extends StatelessWidget {
  const _Head(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Text(text, style: T.small, overflow: TextOverflow.ellipsis),
  );
}

/// A small labelled control of the merge view's bar: a text button with a tooltip and the pointer.
class MergeBarButton extends StatelessWidget {
  const MergeBarButton(this.label, this.tip, this.onPressed, {super.key, this.icon});

  final String label, tip;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Tip(tip, child: SmallButton(label, icon: icon, onPressed: onPressed));
}
