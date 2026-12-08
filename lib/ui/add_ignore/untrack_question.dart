import 'package:material_ui/material_ui.dart';

import '../../backend/models.dart';
import '../../state/action_queue.dart';
import '../../state/add_ignore.dart';
import '../confirm_dialog.dart';

/// Ignore and untrack the highlighted rows, asking first when untracking would drop a staged
/// version that is nowhere else. Cancel changes nothing.
Future<ActionResult> ignoreAndUntrack(BuildContext context, AddIgnoreState st) async {
  const nothing = ActionResult('ignore', null);
  try {
    final target = await st.untrackTarget();
    if (target.staged.isNotEmpty) {
      if (!context.mounted || !await _ask(context, target.staged.keys.toList())) return nothing;
    }
    return await st.ignoreAndUntrackSelected(const IgnoreFileRef.gitignore('.gitignore'), target);
  } on Exception catch (e) {
    return ActionResult('ignore', '$e');
  }
}

Future<bool> _ask(BuildContext context, List<String> files) => confirm(
  context,
  title: 'Drop the staged version?',
  text: 'These files have a staged version that differs from both the last commit and the file on disk:\n'
      '${files.join('\n')}\n'
      'Untracking drops that version. The files on disk stay as they are.',
  okLabel: 'Ignore and untrack',
  okTip: 'Write the ignore rule, stop tracking, and lose the staged version',
  danger: true,
  keep: true,
);
