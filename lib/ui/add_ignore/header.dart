import 'package:material_ui/material_ui.dart';

import '../side_pane.dart';
import '../theme.dart';
import '../widgets.dart';

/// Title bar: count / selection, All files, Preview, Ignore rules, Reload.
class AddIgnoreHeader extends StatelessWidget {
  const AddIgnoreHeader({
    super.key,
    required this.count,
    required this.selection,
    required this.selected,
    required this.lit,
    required this.view,
    required this.allFiles,
    required this.onAllFiles,
    required this.onReload,
    required this.onIgnoreView,
    required this.onPreviewView,
  });

  final int count;

  /// The highlight's notice and its size: only the count text listens, not the header.
  final Listenable selection;
  final int Function() selected;

  /// The list has the keyboard: its title is lit.
  final bool lit;

  /// The right-hand pane's view while it is open, or null when it is hidden.
  final SideView? view;

  /// Every tracked file shows too (the Tracked section).
  final bool allFiles;
  final VoidCallback onAllFiles, onReload, onIgnoreView, onPreviewView;

  @override
  Widget build(BuildContext context) => PaneHeader(
    title: Row(
      children: [
        Flexible(
          child: Text('Add and Ignore', overflow: TextOverflow.ellipsis, style: lit ? T.title : T.title.copyWith(color: C.muted)),
        ),
        const SizedBox(width: 8),
        ListenableBuilder(
          listenable: selection,
          builder: (context, _) => Text(selected() > 1 ? '${selected()} of $count selected' : '$count', style: T.tiny),
        ),
      ],
    ),
    trailing: [
      IconAction(
        icon: Icons.folder_copy_outlined,
        tooltip: allFiles
            ? 'Show only what git has to say about: changed and untracked files (T)'
            : 'All files: list every tracked file too, to browse and preview them (T)',
        onPressed: onAllFiles,
        color: allFiles ? C.accent : C.muted,
      ),
      IconAction(
        icon: Icons.preview_outlined,
        tooltip: view == SideView.preview ? 'Hide the pane (v)' : 'Preview the highlighted files (v)',
        onPressed: onPreviewView,
        color: view == SideView.preview ? C.accent : C.muted,
      ),
      IconAction(
        icon: Icons.rule,
        tooltip: view == SideView.ignore ? 'Hide the pane (p)' : 'Show the ignore panes: .gitignore files and lines (p)',
        onPressed: onIgnoreView,
        color: view == SideView.ignore ? C.accent : C.muted,
      ),
      IconAction(icon: Icons.refresh, tooltip: 'Reload the list (r)', onPressed: onReload),
    ],
  );
}
