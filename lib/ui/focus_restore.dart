import 'package:flutter/widgets.dart';

/// Give the keyboard to a labelled mode [FocusNode] when leaving a picker or overlay field.
///
/// A bare [FocusNode.unfocus] lands on the route's unlabeled modal scope
/// (`_ModalScopeState` Focus Scope). From there the shell's [Focus.onKeyEvent] is not on the
/// ancestor path of the primary focus, so Alt+[ / Alt+] do nothing (bugs.md).
void restoreModeFocus(FocusNode? target) {
  if (target == null || !target.canRequestFocus) return;
  target.requestFocus();
}
