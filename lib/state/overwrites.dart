import '../backend/models.dart';
import '../backend/repo_backend.dart';
import 'session.dart';

/// The untracked files a switch, a fast-forward or a rebase writes over: [all] of them (null: that
/// cannot be told, an older relay or a failed read) and the [ignored] ones among them.
class Overwrites {
  const Overwrites(this.all, [this.ignored = const []]);

  final List<String>? all;
  final List<String> ignored;

  /// The ones git does not ignore.
  List<String> get plain => [for (final f in all ?? const <String>[]) if (!ignored.contains(f)) f];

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
  return _split(all, store.status?.files ?? const []);
}

// the status lists the untracked files that are not ignored
Overwrites _split(List<String> all, List<StatusFile> status) {
  final plain = {for (final f in status) if (f.untracked) f.path};
  return Overwrites(all, [for (final f in all) if (!plain.contains(f)) f]);
}

/// What rebasing [head] onto [base] writes over or removes, as [backend] says it.
Future<Overwrites> rebaseOverwritesOf(RepoBackend? backend, String base, String head) async {
  try {
    final all = await backend?.rebaseOverwrites(base, head);
    if (all == null || all.isEmpty) return Overwrites(all);
    return _split(all, (await backend!.status()).files);
  } on Object {
    return const Overwrites(null);
  }
}

/// Why a rebase answered with [shown] on screen must not run: [now] it takes a file that was not
/// named as lost. Null: nothing new, or the question said it could not list them.
String? unshownRebase(Overwrites shown, Overwrites now) {
  if (shown.all == null) return null;
  if (now.all == null) return 'the untracked files could not be checked again';
  final fresh = [for (final f in now.all!) if (!shown.ignored.contains(f)) f];
  return fresh.isEmpty ? null : '${fresh.join(', ')} appeared while you were asked';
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
