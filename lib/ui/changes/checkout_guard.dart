import 'package:material_ui/material_ui.dart';

import '../../backend/models.dart';
import '../../backend/repo_backend.dart';
import '../../state/overwrites.dart';
import '../../state/session.dart';
import '../checkout_dialog.dart';
import '../confirm_dialog.dart';

/// Ask before a switch to [target] (the ref [ref]), or with [upstream] a fast-forward of the
/// checked-out [target] to it, loses something. Uncommitted [files] get the modal that lists them
/// and asks how to take them along; with none, ignored files in the way are asked about. Null:
/// nothing is to happen (cancelled, or [report] said why); otherwise `how` is null when there is
/// nothing to take along.
Future<({CheckoutHow? how})?> guardCheckout(
  BuildContext context,
  Session session,
  String target, {
  required List<StatusFile> files,
  required void Function(String? error) report,
  String? ref,
  String? upstream,
}) async {
  if (upstream == null && files.isEmpty) return (how: null);
  final at = upstream == null ? ref! : '$target@{upstream}';
  final over = await overwritesOf(session, at);
  if (!context.mounted) return null;
  CheckoutHow? how;
  if (files.isNotEmpty) {
    how = await askCheckout(
      context,
      branch: target,
      files: files,
      overwritten: over.all,
      ignored: over.ignored,
      upstream: upstream,
    );
    if (how == null) return null;
  } else if (over.all != null && over.ignored.isEmpty) {
    return (how: null);
  } else if (!await _askOverwrite(context, target, over.all == null ? null : over.ignored, upstream)) {
    return null;
  }
  final err = await unshownOverwrites(session, at, over, how);
  if (err == null) return (how: how);
  report('Not ${upstream == null ? 'switched' : 'fast-forwarded'}: $err.');
  return null;
}

/// No uncommitted change, but git would write over [ignored] files (null: they cannot be listed).
Future<bool> _askOverwrite(BuildContext context, String target, List<String>? ignored, String? upstream) {
  final from = upstream ?? target;
  final deed = upstream == null ? 'Switch' : 'Fast-forward';
  final many = (ignored?.length ?? 0) != 1;
  return confirm(
    context,
    title: upstream == null ? 'Switch to $target?' : 'Fast-forward $target?',
    text: ignored == null
        ? 'Could not check which ignored files here are also in $from (an older relay cannot). '
              'Git writes over such files and keeps no copy.'
        : '${ignored.length} ignored file${many ? 's here are' : ' here is'} also in $from. '
              'Git writes over ${many ? 'them' : 'it'} and keeps no copy:\n${ignored.join('\n')}',
    okLabel: '$deed ${ignored == null ? 'anyway' : 'and overwrite'}',
    okTip: '$deed; the content of the ignored files here is lost',
    danger: true,
    keep: true,
  );
}
