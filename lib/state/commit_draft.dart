import 'package:flutter/widgets.dart';

import 'action_queue.dart';
import 'prefs.dart';

/// The commit message being written: one draft for the Changes commit field and the commit dialog
/// (any mode), so starting in one and finishing in the other works. The text and caret live in
/// [text]; the dialog's text area size is kept in the user's state file.
class CommitDraft {
  CommitDraft(this._prefs);

  final Prefs _prefs;

  /// The message and its selection; both editors edit this controller.
  final text = TextEditingController();

  static const widthKey = 'commitDialogWidth';
  static const heightKey = 'commitDialogHeight';

  /// The text area's remembered size, null until the user resized it (the dialog then starts at about 90 x 6).
  Size? get savedSize {
    final w = _prefs.number(widthKey), h = _prefs.number(heightKey);
    return w == null || h == null ? null : Size(w.toDouble(), h.toDouble());
  }

  void saveSize(Size size) {
    _prefs.setNumber(widthKey, size.width.round());
    _prefs.setNumber(heightKey, size.height.round());
  }

  bool get isBlank => text.text.trim().isEmpty;

  void clear() => text.clear();

  /// Commit what is staged with the draft through the action queue; the draft is cleared on success and
  /// kept on failure. Returns the error text, null on success.
  Future<String?> commit(ActionQueue actions) async {
    final message = text.text;
    final r = await actions.run('commit', (b) => b.commit(message), area: 'changes');
    if (r.error == null) text.clear();
    return r.error;
  }

  void dispose() => text.dispose();
}
