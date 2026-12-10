import 'package:material_ui/material_ui.dart';

import '../backend/models.dart';
import 'theme.dart';
import 'widgets.dart';

/// What to do about the merge that waits already; null: Cancel, nothing changes.
enum WaitingChoice { goOn, startOver }

Future<WaitingChoice?> askWaiting(BuildContext context, {required String base, required String head, required MergeWaiting waiting}) =>
    showDialog<WaitingChoice>(context: context, builder: (_) => MergeWaitingDialog(base: base, head: head, waiting: waiting));

/// The words of [MergeWaitingDialog]: where the merge is, what is in it and what starting over loses.
String waitingText(String base, String head, MergeWaiting w) {
  if (w.unknown) {
    return 'The relay is too old to say whether a merge of $head is waiting already.\n'
        'Starting the merge throws a waiting one away, with every conflict resolved in it.';
  }
  final resolved = w.resolved;
  final top = w.onTop == 0 ? '' : ', with ${w.onTop} commit${w.onTop == 1 ? '' : 's'} on top';
  return [
    'It waits in ${w.path}',
    if (w.committed) 'Committed ${w.branch.isEmpty ? 'on no branch' : 'on ${w.branch}'}$top, not yet in $base',
    if (!w.committed) ...[
      'Resolved: ${resolved.isEmpty ? 'none' : resolved.join(', ')}',
      'Unresolved: ${w.unresolved.isEmpty ? 'none' : w.unresolved.join(', ')}',
    ],
    w.committed
        ? 'Starting over deletes that folder${w.branch.isEmpty ? '' : ' and ${w.branch}'}: the merge and every '
            'commit and edit made there are lost.'
        : 'Starting over deletes that folder: the resolutions and every edit made there are lost.',
    if (!w.canGoOn)
      'It was not made from the commits $base and $head have now, so it cannot be finished here. '
          'You can still copy from the folder.',
  ].join('\n');
}

/// Asked before a merge would delete the one waiting. Cancel has the keys.
class MergeWaitingDialog extends StatelessWidget {
  const MergeWaitingDialog({super.key, required this.base, required this.head, required this.waiting});

  final String base, head;
  final MergeWaiting waiting;

  @override
  Widget build(BuildContext context) => SelectionArea(
    child: AlertDialog(
      backgroundColor: C.surface,
      scrollable: true,
      title: Text(waiting.unknown ? 'Merge $head into $base?' : 'A merge of $head is already waiting', style: T.title),
      content: Text(waitingText(base, head, waiting), style: T.body),
      actions: [SelectionContainer.disabled(child: _Buttons(waiting: waiting))],
    ),
  );
}

class _Buttons extends StatelessWidget {
  const _Buttons({required this.waiting});

  final MergeWaiting waiting;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.end,
    spacing: 8,
    runSpacing: 8,
    children: [
      Tip('Nothing changes (Esc)', child: SmallButton('Cancel', autofocus: true, onPressed: () => Navigator.pop(context))),
      Tip(
        waiting.unknown ? 'Start the merge; a waiting one is deleted' : 'Delete the waiting merge and start a new one',
        child: SmallButton(
          waiting.unknown ? 'Start the merge' : 'Start over',
          danger: true,
          onPressed: () => Navigator.pop(context, WaitingChoice.startOver),
        ),
      ),
      if (waiting.canGoOn)
        Tip(
          'Open the waiting merge as it was left',
          child: SmallButton('Go on with it', primary: true, onPressed: () => Navigator.pop(context, WaitingChoice.goOn)),
        ),
    ],
  );
}
