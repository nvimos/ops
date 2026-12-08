import '../backend/models.dart';
import '../backend/repo_backend.dart';
import 'session.dart';

/// The untracked files a switch or a fast-forward writes over: [all] of them (null: that cannot be
/// told, an older relay or a failed read) and the [ignored] ones among them.
class Overwrites {
  const Overwrites(this.all, [this.ignored = const []]);

  final List<String>? all;
  final List<String> ignored;

  /// The files lost when it runs with [how]: a discard takes them all; otherwise git refuses to
  /// write over an untracked file, but not over an ignored one, and a stash keeps neither.
  List<String> lostWith(CheckoutHow? how) => how == CheckoutHow.force ? all ?? const [] : ignored;
}

/// What moving the checkout to [ref] writes over.
Future<Overwrites> overwritesOf(Session session, String ref) async {
  List<String>? all;
  try {
    all = await session.backend?.checkoutOverwrites(ref);
  } on Object {
    all = null;
  }
  if (all == null || all.isEmpty) return Overwrites(all);
  final store = session.store;
  await store.refresh();
  // the status lists the untracked files that are not ignored
  final plain = {for (final f in store.status?.files ?? const <StatusFile>[]) if (f.untracked) f.path};
  return Overwrites(all, [for (final f in all) if (!plain.contains(f)) f]);
}

/// Why an answer given with [shown] on screen must not run with [how]: it would now write over a
/// file that was not listed. Null: nothing new, or the question said it could not list them.
Future<String?> unshownOverwrites(Session session, String ref, Overwrites shown, CheckoutHow? how) async {
  if (shown.all == null) return null;
  final now = await overwritesOf(session, ref);
  if (now.all == null) return 'the untracked files could not be checked again';
  final seen = shown.lostWith(how);
  final fresh = [for (final f in now.lostWith(how)) if (!seen.contains(f)) f];
  return fresh.isEmpty ? null : '${fresh.join(', ')} appeared while you were asked';
}
