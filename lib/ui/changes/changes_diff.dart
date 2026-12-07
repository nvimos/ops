import 'package:material_ui/material_ui.dart';

import '../../backend/models.dart';
import '../diff_view.dart';
import '../list_pair_view.dart' show IconToggle;
import '../theme.dart';
import '../widgets.dart';
import 'link_button.dart';

/// The selected file's diff with file and hunk actions; unstaged files can also be discarded.
class ChangesDiff extends StatelessWidget {
  const ChangesDiff({
    super.key,
    required this.file,
    required this.staged,
    this.onLine,
    required this.onMoveFile,
    required this.onDiscardFile,
    required this.onMoveHunk,
    required this.onDiscardHunk,
    this.hunk = -1,
    this.sideBySide = false,
    this.wrap = true,
    this.onToggleWrap,
    this.hunkHeaders = true,
    this.onToggleHunkHeaders,
    this.scroll,
  });

  final DiffFile file;
  final ScrollController? scroll;
  final bool sideBySide, wrap, hunkHeaders;
  final VoidCallback? onToggleWrap, onToggleHunkHeaders;
  final bool staged;
  final int hunk;
  final void Function(int line, bool isOld)? onLine;
  final VoidCallback onMoveFile;
  final VoidCallback onDiscardFile;
  final ValueChanged<Hunk> onMoveHunk;
  final ValueChanged<Hunk> onDiscardHunk;

  @override
  Widget build(BuildContext context) {
    final fileActions = [
      if (!staged) (label: 'Discard file', danger: true, onTap: onDiscardFile),
      (label: staged ? 'Unstage file' : 'Stage file', danger: false, onTap: onMoveFile),
    ];
    return DiffView(
      file: file,
      hunk: hunk,
      scroll: scroll,
      sideBySide: sideBySide,
      wrap: wrap,
      hunkHeaders: hunkHeaders,
      onSign: onMoveHunk,
      signTip: staged ? 'Unstage hunk' : 'Stage hunk',
      onLine: onLine,
      headerActions: [
        if (onToggleHunkHeaders != null)
          IconToggle(icon: Icons.tag, tip: 'Hunk headers (zh)', on: hunkHeaders, onTap: onToggleHunkHeaders!),
        if (onToggleWrap != null)
          IconToggle(icon: Icons.wrap_text, tip: 'Line wrapping (zw)', on: wrap, onTap: onToggleWrap!),
        for (final a in fileActions)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: SmallButton(a.label, danger: a.danger, onPressed: a.onTap),
          ),
      ],
      hunkActions: (h) => [
        if (!staged) LinkButton('Discard', () => onDiscardHunk(h), color: C.red),
        const SizedBox(width: 10),
        LinkButton(staged ? 'Unstage hunk' : 'Stage hunk', () => onMoveHunk(h)),
      ],
    );
  }
}
