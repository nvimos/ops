import 'package:material_ui/material_ui.dart';

import '../../backend/repo_backend.dart';
import '../../state/changes.dart';
import '../checkout_dialog.dart';

/// Uncommitted changes in the way of a switch to [target]: the modal lists them, with the untracked
/// files a discard would write over in [ref] (null: a fast-forward of [target]), and asks how to take
/// the changes along. Null: nothing is to happen (cancelled, or [report] said why); otherwise `how`
/// is null when nothing is in the way.
Future<({CheckoutHow? how})?> guardCheckout(
  BuildContext context,
  ChangesState st,
  String target, {
  required String? ref,
  required void Function(String? error) report,
}) async {
  final files = st.wipedByCheckout;
  if (files.isEmpty) return (how: null);
  final overwritten = ref == null ? const <String>[] : await st.checkoutOverwrites(ref);
  if (!context.mounted) return null;
  final how = await askCheckout(context, branch: target, files: files, overwritten: overwritten, fastForward: ref == null);
  if (how == null) return null;
  final err = how == CheckoutHow.force && ref != null ? await st.unshownOverwrites(ref, overwritten) : null;
  if (err == null) return (how: how);
  report(err);
  return null;
}
