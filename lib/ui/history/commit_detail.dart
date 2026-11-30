import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../backend/models.dart';
import '../../state/history.dart';
import '../pr_view.dart' show ago;
import '../theme.dart';
import '../widgets.dart';
import 'graph_list.dart' show segmentColor;

/// The selected commit: who and when, the line of work it came on, its parents, the message and
/// the files it changed. A dumb molecule: values in, callbacks out.
class CommitDetail extends StatelessWidget {
  const CommitDetail({
    super.key,
    required this.graph,
    required this.row,
    required this.info,
    required this.file,
    required this.filesActive,
    required this.onParent,
    required this.onFile,
    required this.combined,
    required this.onCombined,
    required this.onPathFilter,
  });

  final HistoryGraph graph;
  final GraphRow row;

  /// Null while it loads.
  final CommitInfo? info;
  final int? file;
  final bool filesActive;
  final ValueChanged<String> onParent;
  final ValueChanged<int> onFile;

  /// On a merge: the files are what the merge itself did, not everything it brought in.
  final bool combined;
  final VoidCallback onCombined;

  /// A file's right-click menu: only the commits that touched it (or its folder).
  final ValueChanged<String> onPathFilter;

  bool get _merge => row.commit.parents.length > 1;

  @override
  Widget build(BuildContext context) {
    final i = info;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      children: [
        _Facts(graph: graph, row: row, info: i, onParent: onParent),
        const SizedBox(height: 10),
        if (i == null) const Padding(padding: EdgeInsets.all(8), child: Spinner()),
        if (i != null) SelectableText(i.message, style: T.code),
        const SizedBox(height: 12),
        if (i != null) ...[
          _filesHeader(i),
          const SizedBox(height: 4),
          for (final (n, f) in i.files.indexed)
            CommitFileRow(
              file: f,
              selected: n == file,
              active: filesActive,
              onTap: () => onFile(n),
              onPathFilter: onPathFilter,
            ),
        ],
      ],
    );
  }

  Widget _filesHeader(CommitInfo i) {
    final what = !_merge ? 'FILES CHANGED' : (combined ? 'WHAT THE MERGE DID' : 'FILES BROUGHT IN');
    return Row(
      children: [
        Expanded(child: Text('$what · ${i.files.length}', style: T.section.copyWith(color: filesActive ? C.text : C.muted))),
        if (_merge)
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: MergeDiffToggle(combined: combined, onPressed: onCombined),
            ),
          ),
      ],
    );
  }
}

/// On a merge commit: switch the files between everything it brought in (against the first parent)
/// and what the merge itself did (the combined diff).
class MergeDiffToggle extends StatelessWidget {
  const MergeDiffToggle({super.key, required this.combined, required this.onPressed});

  final bool combined;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Tooltip(
      message: combined ? 'Show everything the merge brought in (m)' : 'Show only what the merge itself did (m)',
      child: SmallButton(combined ? 'Everything brought in' : 'What the merge did', icon: Icons.call_merge, onPressed: onPressed),
    ),
  );
}

class _Facts extends StatelessWidget {
  const _Facts({required this.graph, required this.row, required this.info, required this.onParent});

  final HistoryGraph graph;
  final GraphRow row;
  final CommitInfo? info;
  final ValueChanged<String> onParent;

  @override
  Widget build(BuildContext context) {
    final c = row.commit;
    final i = info;
    final seg = graph.segmentOf(row);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(c.subject, style: T.title),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Pill(seg.name, color: segmentColor(graph, row.segment)),
            Text(_origin(seg), style: T.small),
          ],
        ),
        const SizedBox(height: 6),
        _line('Author', i == null ? c.author : '${i.author} <${i.email}>', _when(i?.date ?? c.date)),
        if (i != null && (i.committer != i.author || i.committerDate != i.date))
          _line('Committer', i.committer, _when(i.committerDate)),
        _hashLine(c.sha),
        if (c.parents.isNotEmpty) _parents(c.parents),
      ],
    );
  }

  String _origin(Segment s) {
    final parts = <String>[
      if (s.live) 'branch' else if (s.remote) 'remote branch' else 'branch, deleted',
      if (s.stackedOn != null) 'on ${s.stackedOn}',
      if (s.mergedInto != null) 'merged into ${s.mergedInto} by ${shortSha(s.mergedBy!)}',
    ];
    return parts.join(' · ');
  }

  static String _when(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)} · ${ago(t)}';
  }

  Widget _line(String what, String who, String when) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$what  ', style: T.small),
          TextSpan(text: who, style: T.body),
          TextSpan(text: '   $when', style: T.small),
        ],
      ),
    ),
  );

  Widget _hashLine(String sha) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Row(
      children: [
        const Text('Commit  ', style: T.small),
        Flexible(child: SelectableText(sha, style: T.code.copyWith(fontSize: 11.5, color: C.muted))),
        Semantics(
          container: true,
          child: IconAction(
            icon: Icons.copy,
            tooltip: 'Copy the hash (y)',
            onPressed: () => Clipboard.setData(ClipboardData(text: sha)),
          ),
        ),
      ],
    ),
  );

  Widget _parents(List<String> parents) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(parents.length > 1 ? 'Parents' : 'Parent', style: T.small),
        for (final p in parents) ParentLink(sha: p, onTap: () => onParent(p)),
      ],
    ),
  );
}

/// A parent's short hash; a click selects it in the graph.
class ParentLink extends StatelessWidget {
  const ParentLink({super.key, required this.sha, required this.onTap});

  final String sha;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Tooltip(
      message: 'Go to ${shortSha(sha)}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: Text(shortSha(sha), style: T.code.copyWith(fontSize: 11.5, color: C.accent)),
        ),
      ),
    ),
  );
}

/// One changed file: status letter, path, + and − counts. Plain cursor, as file rows elsewhere; a
/// right click offers the path filter for the file or its folder.
class CommitFileRow extends StatelessWidget {
  const CommitFileRow({
    super.key,
    required this.file,
    required this.selected,
    required this.active,
    required this.onTap,
    required this.onPathFilter,
  });

  final DiffFile file;
  final bool selected, active;
  final VoidCallback onTap;
  final ValueChanged<String> onPathFilter;

  Future<void> _menu(BuildContext context, Offset at) async {
    final slash = file.path.lastIndexOf('/');
    final folder = slash > 0 ? '${file.path.substring(0, slash)}/' : null;
    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      items: [
        PopupMenuItem(value: file.path, mouseCursor: SystemMouseCursors.click, child: const Text('Only commits that touched this file')),
        if (folder != null)
          PopupMenuItem(value: folder, mouseCursor: SystemMouseCursors.click, child: Text('Only commits that touched $folder')),
      ],
    );
    if (picked != null) onPathFilter(picked);
  }

  @override
  Widget build(BuildContext context) {
    final (letter, color) = switch (file.status) {
      'added' => ('A', C.green),
      'deleted' => ('D', C.red),
      'renamed' => ('R', C.purple),
      _ => ('M', C.yellow),
    };
    final name = file.status == 'renamed' ? '${file.oldPath} → ${file.path}' : file.path;
    return HoverRow(
      selected: selected,
      bar: selected && active ? C.accent : Colors.transparent,
      pointer: false,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      onTap: onTap,
      onContextMenu: (at) => _menu(context, at),
      child: Row(
        children: [
          SizedBox(width: 16, child: Text(letter, style: T.code.copyWith(color: color, fontSize: 11.5))),
          Expanded(child: Text(name, style: T.body, maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (file.binary) const Text('binary', style: T.tiny),
          if (!file.binary) ...[
            Text('+${file.additions}', style: T.tiny.copyWith(color: C.addSign)),
            const SizedBox(width: 6),
            Text('−${file.deletions}', style: T.tiny.copyWith(color: C.red)),
          ],
        ],
      ),
    );
  }
}
