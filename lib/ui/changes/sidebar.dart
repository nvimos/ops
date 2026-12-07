import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../backend/models.dart';
import '../../state/changes.dart' show fileKind;
import '../../state/list_pair.dart';
import '../file_tree.dart';
import '../list_pair_view.dart';
import '../page_step.dart';
import '../pointer_tooltip.dart';
import '../theme.dart';
import '../widgets.dart';
import 'link_button.dart';
import 'stage_checkbox.dart';

/// One side of the working tree: its title, files and folded folders.
class FileSectionData {
  const FileSectionData(
    this.title,
    this.files, {
    required this.staged,
    this.collapsedDirs = const {},
    this.active = false,
    this.selectBottom,
    this.pager,
    this.selection,
  });

  final String title;
  final List<StatusFile> files;

  /// The selected file of this list as a notice (see [FileTree.selection]).
  final ValueListenable<String?>? selection;

  /// Page Up / Page Down on this list (see [FileTree.pager]).
  final PageStepper? pager;
  final bool staged;
  final Set<String> collapsedDirs;

  /// The keys act on this list.
  final bool active;

  /// Bumps when the keyboard enters the list from below (see [FileTree.selectBottom]).
  final Listenable? selectBottom;

  /// How tall the list wants to be, for [pairHeights].
  ListSize get size {
    final rows = treeRows([for (final f in files) TreeFile(path: f.path, status: '')], collapsedDirs);
    return (rows: rows.length, row: 26, pad: 8);
  }
}

/// The left pane: branch, STAGED over CHANGES (each foldable, one with the most room, as in the
/// Pull request view), the commit box.
class ChangesSidebar extends StatelessWidget {
  const ChangesSidebar({
    super.key,
    required this.branchPicker,
    required this.sections,
    required this.pair,
    required this.clean,
    required this.selected,
    required this.selectedStaged,
    required this.onSelect,
    required this.onStep,
    required this.onMoveFile,
    required this.onMoveDir,
    required this.onMoveAll,
    required this.onToggleList,
    required this.onDominant,
    required this.onToggleDir,
    required this.onFoldAll,
    required this.commitBox,
    this.conflicts,
    this.wheelStep = 1,
  });

  final Widget branchPicker;

  /// The CONFLICTS group under the branch switcher, while there are unmerged files.
  final Widget? conflicts;
  final List<FileSectionData> sections;
  final ListPair pair;
  final bool clean;
  final String? selected;
  final bool selectedStaged;
  final void Function(String path, bool staged) onSelect;

  /// The wheel steps through the files of a list by [wheelStep] rows.
  final void Function(int delta, bool staged) onStep;

  /// Rows one Shift + wheel notch (or one step) moves the file cursor: Settings' `wheelStep`.
  final int wheelStep;
  final void Function(String path, bool staged) onMoveFile;
  final void Function(String dir, bool staged) onMoveDir;
  final void Function(bool staged) onMoveAll;
  final ValueChanged<int> onToggleList, onDominant, onFoldAll;
  final void Function(int list, String dir) onToggleDir;
  final Widget commitBox;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      branchPicker,
      ?conflicts,
      Expanded(
        child: ListPairColumn(
          pair: pair,
          sizes: [for (final s in sections) s.size],
          headers: [for (final (i, s) in sections.indexed) _header(i, s)],
          lists: [for (final (i, s) in sections.indexed) _list(i, s)],
        ),
      ),
      const Divider(height: 1),
      commitBox,
    ],
  );

  Widget _header(int i, FileSectionData s) => FileSectionHeader(
    data: s,
    collapsed: pair.collapsed[i],
    dominant: pair.dominant == i,
    onToggle: () => onToggleList(i),
    onDominant: () => onDominant(i),
    onFoldAll: () => onFoldAll(i),
    onMoveAll: () => onMoveAll(s.staged),
  );

  Widget _list(int i, FileSectionData s) {
    if (clean && !s.staged) return const Empty('Working tree clean');
    return FileSection(
      data: s,
      selected: selectedStaged == s.staged ? selected : null,
      onSelect: (p) => onSelect(p, s.staged),
      onStep: (d) => onStep(d, s.staged),
      onMoveFile: (p) => onMoveFile(p, s.staged),
      onToggleDir: (d) => onToggleDir(i, d),
      onMoveDir: (d) => onMoveDir(d, s.staged),
      wheelStep: wheelStep,
    );
  }
}

/// CONFLICTS: the files git marks unmerged in this checkout (a merge or rebase run elsewhere
/// stopped on conflicts), above STAGED. A click selects a file and shows its diff; stage, unstage
/// and discard leave these files alone. File rows keep the plain cursor, as in STAGED and CHANGES.
class ConflictsGroup extends StatelessWidget {
  const ConflictsGroup({super.key, required this.files, required this.active, required this.selected, required this.onSelect});

  final List<String> files;

  /// The keys act on this list.
  final bool active;
  final String? selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Text(
          'CONFLICTS  ${files.length}',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: active ? C.text : C.muted),
        ),
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 160),
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: files.length,
          itemBuilder: (context, i) => ConflictRow(path: files[i], selected: files[i] == selected, onTap: () => onSelect(files[i])),
        ),
      ),
      const Divider(height: 1),
    ],
  );
}

/// One unmerged file: the warning mark and its path.
class ConflictRow extends StatelessWidget {
  const ConflictRow({super.key, required this.path, required this.selected, required this.onTap});

  final String path;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(positionDelegate: pointerTooltipPosition, 
    message: 'Unmerged here: resolve it, then mark it resolved with git add. Stage, unstage and discard skip it',
    child: HoverRow(
      pointer: false,
      selected: selected,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          const Icon(Icons.warning_amber, size: 13, color: C.red),
          const SizedBox(width: 6),
          Expanded(child: Text(path, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
        ],
      ),
    ),
  );
}

/// STAGED or CHANGES: chevron, count, "Stage all" / "Unstage all", fold all, most room.
class FileSectionHeader extends StatelessWidget {
  const FileSectionHeader({
    super.key,
    required this.data,
    required this.collapsed,
    required this.dominant,
    required this.onToggle,
    required this.onDominant,
    required this.onFoldAll,
    required this.onMoveAll,
  });

  final FileSectionData data;
  final bool collapsed, dominant;
  final VoidCallback onToggle, onDominant, onFoldAll, onMoveAll;

  @override
  Widget build(BuildContext context) => SectionTitle(
    title: data.title,
    active: data.active,
    count: '${data.files.length}',
    collapsed: collapsed,
    onTap: onToggle,
    actions: [
      if (data.files.isNotEmpty) LinkButton(data.staged ? 'Unstage all' : 'Stage all', onMoveAll),
      FoldAllButton(folded: data.collapsedDirs.isNotEmpty, onTap: onFoldAll),
      DominantButton(what: data.staged ? 'staged files' : 'changes', on: dominant, onTap: onDominant),
    ],
  );
}

/// The file tree of a STAGED or CHANGES list, with a stage checkbox per file.
class FileSection extends StatelessWidget {
  const FileSection({
    super.key,
    required this.data,
    required this.selected,
    required this.onSelect,
    required this.onStep,
    required this.onMoveFile,
    this.onToggleDir,
    this.onMoveDir,
    this.wheelStep = 1,
  });

  final FileSectionData data;
  final String? selected;
  final ValueChanged<String> onSelect;
  final ValueChanged<int> onStep;
  final ValueChanged<String> onMoveFile;
  final ValueChanged<String>? onToggleDir, onMoveDir;

  /// Rows one Shift + wheel notch (or one step) moves the file cursor: Settings' `wheelStep`.
  final int wheelStep;

  @override
  Widget build(BuildContext context) => FileTree(
    wheelStep: wheelStep,
    files: [
      for (final f in data.files)
        TreeFile(
          path: f.path,
          status: fileKind(f, staged: data.staged),
          trailing: StageCheckbox(staged: data.staged, onTap: () => onMoveFile(f.path)),
        ),
    ],
    selected: selected,
    selection: data.selection,
    onSelect: onSelect,
    onStep: onStep,
    collapsed: data.collapsedDirs,
    onToggleDir: onToggleDir,
    folderTrailing: onMoveDir == null
        ? null
        : (dir) => StageCheckbox(staged: data.staged, what: 'folder', onTap: () => onMoveDir!(dir)),
    selectBottom: data.selectBottom,
    pager: data.pager,
  );
}
