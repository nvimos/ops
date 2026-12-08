import 'package:material_ui/material_ui.dart';

import '../backend/repo_backend.dart';
import '../state/overwrites.dart';
import 'confirm_dialog.dart';
import 'error_view.dart';

/// Why the rebase is not run at all: an untracked file that git does not ignore is where it writes.
/// Git would stop halfway at such a file, or remove it when base's .gitignore covers it.
String? rebaseRefusal(Overwrites over) =>
    over.plain.isEmpty ? null : 'Not rebased: untracked files in the way: ${over.plain.join(', ')}.';

/// What a rebase question says about the ignored files the rebase takes; '' when there are none.
String rebaseOverwriteText(Overwrites over) {
  if (over.all == null) {
    return 'Could not check which ignored files here the rebase writes over (an older relay cannot). '
        'Git writes over such files and keeps no copy.';
  }
  final n = over.ignored.length;
  if (n == 0) return '';
  return '$n ignored file${n == 1 ? ' here is' : 's here are'} also in the commits of this rebase. '
      'Git writes over or removes ${n == 1 ? 'it' : 'them'} and keeps no copy:\n${over.ignored.join('\n')}';
}

/// Ask before a rebase of [head] onto [base] loses something. False: nothing is to run (cancelled,
/// or the notice said why).
Future<bool> guardRebase(BuildContext context, RepoBackend? backend, String base, String head) async {
  final over = await rebaseOverwritesOf(backend, base, head);
  if (!context.mounted) return false;
  if (rebaseRefusal(over) case final refusal?) {
    showActionError(context, refusal);
    return false;
  }
  final text = rebaseOverwriteText(over);
  if (text.isEmpty) return true;
  final ok = await confirm(
    context,
    title: 'Rebase $head onto $base?',
    text: text,
    okLabel: over.all == null ? 'Rebase anyway' : 'Rebase and overwrite',
    okTip: 'Rebase; the content of the ignored files here is lost',
    danger: true,
    keep: true,
  );
  if (!ok) return false;
  final changed = unshownRebase(over, await rebaseOverwritesOf(backend, base, head));
  if (!context.mounted) return false;
  if (changed != null) showActionError(context, 'Not rebased: $changed.');
  return changed == null;
}
