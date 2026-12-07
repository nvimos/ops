import 'package:material_ui/material_ui.dart';

import '../../state/add_ignore.dart';
import '../path_cells.dart';
import '../theme.dart';
import '../widgets.dart';
import '../pointer_tooltip.dart';

/// Heights of the list items; every row and header has one, so a row's top follows from its index.
const double addIgnoreRowHeight = 30;
const double addIgnoreHeaderHeight = 28;

String _sectionTitle(AddIgnoreSection s) => switch (s) {
  AddIgnoreSection.conflicts => 'Conflicts',
  AddIgnoreSection.staged => 'Staged',
  AddIgnoreSection.changed => 'Changed',
  AddIgnoreSection.untracked => 'Untracked',
  AddIgnoreSection.tracked => 'Tracked',
};

/// The section heading above its rows, as in Purrage: `Staged (3)` in the section style, at the bottom
/// of its strip, close to its rows.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.section, this.count, {super.key});

  final AddIgnoreSection section;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
    child: Align(
      alignment: Alignment.bottomLeft,
      child: Text('${_sectionTitle(section)} ($count)', style: T.section, maxLines: 1),
    ),
  );
}

/// What a row's letter says and its colour, as `git status -s` prints that side and colours it with
/// its defaults: the index side is green (`color.status.added` / `updated`), the worktree side is
/// red (`changed`), and an untracked or unmerged path is red too. The theme's greens and reds are
/// muted so the letters sit in the dark sheet instead of glowing like a terminal.
(String, Color) _kind(AddIgnoreRow row) {
  final file = row.file;
  if (row.conflicted) {
    final code = file.index.trim().isEmpty ? file.worktree.trim() : file.index.trim();
    return (code.isEmpty ? 'U' : code, C.red);
  }
  if (row.untracked) return ('?', C.red);
  if (row.clean) return ('·', C.muted);
  final staged = row.section == AddIgnoreSection.staged;
  final code = (staged ? file.index : file.worktree).trim();
  if (code.isEmpty) return ('M', staged ? C.green : C.red);
  return (code, staged ? C.green : C.red);
}

/// What the row's letter means on its side, for the hover tooltip.
String _kindTip(AddIgnoreRow row, String letter) {
  if (row.conflicted) return 'Unmerged: a conflict is waiting to be resolved';
  if (row.untracked) return 'Untracked: git does not track this path yet';
  if (row.clean) return 'Tracked: committed and unchanged';
  final what = switch (letter) {
    'A' => 'Added',
    'D' => 'Deleted',
    'R' => 'Renamed',
    'C' => 'Copied',
    'T' => 'Type changed',
    _ => 'Modified',
  };
  return row.section == AddIgnoreSection.staged
      ? '$what: staged in the index, ready to commit'
      : '$what: in the working tree, not staged yet';
}

/// One whole-file row: the kind of change, the folder, the actions in their fixed slot, then the name,
/// as in Purrage. The columns are top-level children of the row, so every row's folder ends and name
/// starts at the same place.
class AddIgnoreRowTile extends StatelessWidget {
  const AddIgnoreRowTile({
    super.key,
    required this.row,
    required this.cursor,
    required this.selected,
    required this.onTap,
    required this.onAdd,
    required this.onUntrack,
    required this.onIgnore,
    required this.onMenu,
  });

  final AddIgnoreRow row;

  /// The keyboard cursor is on this row.
  final bool cursor;

  /// The row is highlighted (part of the selection).
  final bool selected;
  final VoidCallback onTap, onAdd, onUntrack, onIgnore;

  /// A right click, with where it happened.
  final ValueChanged<Offset> onMenu;

  /// The room the row's buttons take (three 21 px icons: add, untrack, ignore), so the name column
  /// stays put whatever a row shows and whether the mouse is on it.
  static const double actionsWidth = 63;

  @override
  Widget build(BuildContext context) {
    final (letter, color) = _kind(row);
    return HoverRow(
      selected: selected || cursor,
      pointer: false, // a click on a file row is obvious (the file lists keep the plain cursor)
      onTap: onTap,
      onContextMenu: onMenu,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: SizedBox(
        height: addIgnoreRowHeight,
        child: Row(
          children: [
            Tooltip(positionDelegate: pointerTooltipPosition, 
              message: _kindTip(row, letter),
              child: SizedBox(width: 18, child: Text(letter, style: T.small.copyWith(color: color, fontWeight: FontWeight.w600))),
            ),
            const SizedBox(width: 8),
            Expanded(flex: 2, child: PathFolder(row.folder)),
            const SizedBox(width: 8),
            SizedBox(width: actionsWidth, child: _Actions(row: row, onAdd: onAdd, onUntrack: onUntrack, onIgnore: onIgnore)),
            const SizedBox(width: 8),
            Expanded(flex: 3, child: PathName(row.name, color: row.isDirectory ? C.folder : null)),
          ],
        ),
      ),
    );
  }
}

/// The row's buttons, always there: add or untrack, then the eye that ignores the row (and stops
/// tracking it when it is tracked, so the file goes away). Delete is in the right-click menu, as in
/// Purrage.
class _Actions extends StatelessWidget {
  const _Actions({required this.row, required this.onAdd, required this.onUntrack, required this.onIgnore});

  final AddIgnoreRow row;
  final VoidCallback onAdd, onUntrack, onIgnore;

  @override
  Widget build(BuildContext context) {
    final staged = row.section == AddIgnoreSection.staged;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!staged && !row.conflicted && !row.clean) IconAction(icon: Icons.add, tooltip: 'Add: stage the whole file (t)', onPressed: onAdd),
        if (row.section != AddIgnoreSection.untracked && !row.conflicted)
          IconAction(icon: Icons.remove, tooltip: 'Untrack: take it out of the index (u)', onPressed: onUntrack),
        if (!row.conflicted)
          IconAction(
            icon: Icons.visibility_off_outlined,
            tooltip: row.untracked
                ? 'Ignore: add the literal path to the project .gitignore (I; i or right-click to choose)'
                : 'Ignore and untrack: add the literal path to the project .gitignore and stop tracking it, '
                      'so it leaves the list (I; i or right-click to choose)',
            onPressed: onIgnore,
          ),
      ],
    );
  }
}
