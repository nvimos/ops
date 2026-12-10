import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../rpc/client.dart';
import '../state/prefs.dart';
import '../state/session.dart';
import 'theme.dart';
import 'widgets.dart';

/// The first line a person needs from an error text: no `NvimError(...)` / `Lua:` prefixes,
/// no stack traceback.
String shortError(String full) => NvimError.shorten(full.replaceFirst(RegExp(r'^NvimError\([^)]*\):\s*'), ''));

/// An error in place of a view: the short message, then the full text with the trace,
/// all selectable, and a Copy button.
class ErrorPane extends StatelessWidget {
  const ErrorPane(this.text, {super.key, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final short = shortError(text);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(Icons.error_outline, size: 16, color: C.red),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(short, style: T.title)),
                const SizedBox(width: 8),
                SmallButton('Copy', icon: Icons.copy, onPressed: () => Clipboard.setData(ClipboardData(text: text))),
                if (onRetry != null) ...[const SizedBox(width: 6), SmallButton('Retry', onPressed: onRetry)],
              ],
            ),
            if (text.trim() != short) ...[
              const SizedBox(height: 12),
              Text(text, style: T.code.copyWith(color: C.muted)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Show an action's error (null: nothing) in the notice bar, with a Details button to the full,
/// selectable text. A plain message (nothing more to show) gets no Details button. Without a session
/// above [context] (a lone widget in a test) it is a snackbar.
void showActionError(BuildContext context, String? err) {
  if (err == null || !context.mounted) return;
  final short = shortError(err);
  final scope = context.getInheritedWidgetOfExactType<SessionScope>();
  if (scope != null) {
    final session = scope.notifier!;
    final held = _heldByWorktree(err);
    // git refuses a checkout of a branch another worktree holds: offer to go there (local backend)
    final go = held != null && session.kind == BackendKind.local;
    session.notices.show(
      short,
      detail: err,
      actionLabel: go ? 'Switch to that worktree' : null,
      onAction: go ? () => session.openFolder(held) : null,
    );
    return;
  }
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(short),
      duration: const Duration(seconds: 6),
      action: short == err.trim()
          ? null
          : SnackBarAction(label: 'Details', onPressed: () => showErrorDetails(context, err)),
    ),
  );
}

/// Put a note shown at the bottom (a snackbar) in the Log too: every message the UI shows is
/// listed there (the user, 2026-12-10). No session above [context] (a lone widget in a test): nothing.
void logNote(BuildContext context, String text, {bool failure = false}) =>
    context.getInheritedWidgetOfExactType<SessionScope>()?.notifier?.notices.record(text, failure: failure);

/// A short note that the app did something by itself, with Undo. It goes away after 3 s,
/// or, when the mouse is over it then, as soon as the mouse leaves.
void showAutoStatus(
  BuildContext context,
  String text, {
  required VoidCallback onUndo,
}) {
  logNote(context, text);
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  late final ScaffoldFeatureController<SnackBar, SnackBarClosedReason> shown;
  shown = messenger.showSnackBar(
    SnackBar(
      padding: EdgeInsets.zero,
      duration: const Duration(days: 1), // the note closes itself, see HoverDismiss
      content: HoverDismiss(
        after: const Duration(seconds: 3),
        onDismiss: () => shown.close(),
        child: Row(
          children: [
            Expanded(child: Text(text)),
            TextButton(
              onPressed: () {
                shown.close();
                onUndo();
              },
              child: const Text('Undo'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Calls [onDismiss] [after] a delay, but not while the mouse is over [child]: then it waits
/// until the mouse leaves.
class HoverDismiss extends StatefulWidget {
  const HoverDismiss({super.key, required this.after, required this.onDismiss, required this.child});

  final Duration after;
  final VoidCallback onDismiss;
  final Widget child;

  @override
  State<HoverDismiss> createState() => _HoverDismissState();
}

class _HoverDismissState extends State<HoverDismiss> {
  late final Timer _timer = Timer(widget.after, _elapsed);
  bool _hover = false;
  bool _due = false;

  @override
  void initState() {
    super.initState();
    _timer; // start the clock
  }

  void _elapsed() {
    _due = true;
    if (!_hover) widget.onDismiss();
  }

  void _hovering(bool on) {
    _hover = on;
    if (!on && _due) widget.onDismiss();
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => _hovering(true),
    onExit: (_) => _hovering(false),
    child: Padding(padding: const EdgeInsets.only(left: 24, right: 8), child: widget.child),
  );
}

Future<void> showErrorDetails(BuildContext context, String err) => showDialog<void>(
  context: context,
  builder: (c) => AlertDialog(
    backgroundColor: C.surface,
    contentPadding: EdgeInsets.zero,
    content: SizedBox(width: 680, height: 420, child: ErrorPane(err)),
    actions: [SmallButton('Close', onPressed: () => Navigator.pop(c))],
  ),
);

/// The folder of the worktree that holds the branch, from git's refusal (`'main' is already used by
/// worktree at 'C:/x'`, or `already checked out at` in other versions); null for any other error.
String? _heldByWorktree(String err) =>
    RegExp(r"'[^']+' is already (?:used by worktree|checked out) at '([^']+)'").firstMatch(err)?.group(1);
