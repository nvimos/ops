part of 'changes.dart';

/// Branch switch, remote checkout and the fast-forward bar.
mixin _ChangesRemotes on _ChangesActions {
  Future<String?> switchBranch(String branch, {CheckoutHow? how}) =>
      _switchTo(branch, (b) => b.checkout(branch, how: how));

  Future<String?> _switchTo(String branch, Future<void> Function(RepoBackend b) action) async {
    session.switchingTo.value = branch;
    final err = await act('checkout', action);
    if (err != null) {
      if (session.switchingTo.value == branch) session.switchingTo.value = null; // the old head is right
    } else {
      session.detachedAt.value = null;
      session.switchDone(branch);
    }
    return err;
  }

  /// The untracked files a discarding checkout of [ref] writes over; null when that cannot be told
  /// (an older relay, a failed read).
  Future<List<String>?> checkoutOverwrites(String ref) async {
    try {
      return await session.backend?.checkoutOverwrites(ref);
    } on Object {
      return null;
    }
  }

  /// Why a discard answered with [shown] on screen must not run: it would now write over a file
  /// that was not listed. Null: nothing new.
  Future<String?> unshownOverwrites(String ref, List<String>? shown) async {
    if (shown == null) return null; // the question said it could not list them
    final now = await checkoutOverwrites(ref);
    final fresh = now?.where((f) => !shown.contains(f)).toList();
    if (fresh != null && fresh.isEmpty) return null;
    return 'Not switched: ${fresh == null ? 'the untracked files could not be checked again' : '${fresh.join(', ')} appeared while you were asked'}.';
  }

  // Remote branches ------------------------------------------------------------------------------

  /// The remotes' branches and the local branches' tracks, read after each status refresh (the
  /// backend caches them); none on a relay without them.
  RemoteBranches remotes = RemoteBranches.none();

  /// Branch → the sha of its upstream when its fast-forward bar was closed.
  final _closedBar = <String, String>{};

  Future<void> loadRemotes() async {
    final b = session.backend;
    if (b == null || _disposed) return;
    _remotesStale = false;
    _remotesRoot = session.repo?.root;
    final before = fastForwardOffer;
    try {
      remotes = await b.remoteBranches();
    } on Object {
      remotes = RemoteBranches.none(); // a relay without it, or no remote: nothing remote shows
    }
    if (!_disposed && before != fastForwardOffer) notifyListeners();
  }

  /// What picking a remote branch does here ([Session.remotePick]).
  RemotePick get remotePick => session.remotePick;

  /// The way [remotePick] settles by itself, or null for Ask: the view asks then.
  RemoteChoice? get remoteChoice => switch (remotePick) {
    RemotePick.detach => const RemoteChoice.detach(),
    RemotePick.track => const RemoteChoice.track(),
    RemotePick.ask => null,
  };

  /// Why [b] cannot get a local branch (null: it can). Without [name] the branch is called like
  /// the remote one, and that name must be free locally and unambiguous across the remotes.
  String? trackClash(RemoteBranch b, {String? name}) {
    final local = (name ?? b.name).trim();
    if (local.isEmpty) return 'Give the new branch a name';
    if (branchNames.contains(local)) return 'A local branch $local already exists';
    if (name == null) {
      final twins = [for (final r in remotes.branches) if (r.name == b.name && r.remote != b.remote) r.full];
      if (twins.isNotEmpty) return '${b.name} is also on ${twins.join(', ')}: choose Ask to name the new branch';
    }
    return null;
  }

  /// Check out the commit of [b], detached; the header says `detached at origin/fix-login` at once.
  /// No switch is in flight, so [Session.switchingTo] stays clear.
  Future<String?> detachTo(RemoteBranch b, {CheckoutHow? how}) async {
    session.detachedSha = b.sha;
    session.detachedAt.value = b.full;
    final err = await act('checkout', (x) => x.checkout(b.sha, how: how));
    if (err != null && session.detachedAt.value == b.full) session.detachedAt.value = null;
    return err;
  }

  /// Make the local branch [name] (default: the remote one's) track [b] and switch to it.
  Future<String?> trackRemote(RemoteBranch b, {String? name, CheckoutHow? how}) async {
    final clash = trackClash(b, name: name);
    if (clash != null) return clash;
    final local = (name ?? b.name).trim();
    return _switchTo(local, (x) => x.checkoutTracking(b.full, local, how: how));
  }

  Future<String?> checkoutRemote(RemoteBranch b, RemoteChoice choice, {CheckoutHow? how}) =>
      choice.track ? trackRemote(b, name: choice.name, how: how) : detachTo(b, how: how);

  // Fast-forward bar -----------------------------------------------------------------------------

  /// The checked-out branch is behind its upstream and has nothing of its own, and the bar was not
  /// closed at this upstream commit; null otherwise.
  FastForwardOffer? get fastForwardOffer {
    final name = branches?.current;
    final o = name == null ? null : remotes.offerFor(name);
    return o == null || _closedBar[o.branch] == o.sha ? null : o;
  }

  /// Hide the bar until the upstream moves again.
  void closeFastForward() {
    final o = fastForwardOffer;
    if (o == null) return;
    _closedBar[o.branch] = o.sha;
    notifyListeners();
  }

  /// Bring the checked-out branch up to its upstream; [how] as for a switch with changes in the way.
  Future<String?> fastForward({CheckoutHow? how}) async {
    final o = fastForwardOffer;
    if (o == null) return null;
    final err = await act('fastForward', (b) => b.fastForward(o.branch, how: how));
    await loadRemotes();
    return err;
  }
}

/// How a remote branch is checked out: detached, or as a local branch tracking it ([name]: its
/// name, null for the remote branch's own).
class RemoteChoice {
  const RemoteChoice.detach() : track = false, name = null;
  const RemoteChoice.track([this.name]) : track = true;

  final bool track;
  final String? name;
}

/// What a status row shows for [f] on its side: conflicted, untracked, added, deleted, renamed or
/// modified.
String fileKind(StatusFile f, {required bool staged}) {
  if (f.conflicted) return 'conflicted';
  if (f.untracked) return 'untracked';
  return switch (staged ? f.index : f.worktree) {
    'A' => 'added',
    'D' => 'deleted',
    'R' => 'renamed',
    _ => 'modified',
  };
}
