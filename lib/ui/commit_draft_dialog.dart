import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../state/commit_draft.dart';
import '../state/session.dart';
import 'error_view.dart';
import 'text_width.dart';
import 'theme.dart';
import 'widgets.dart';

/// What the commit dialog was closed with; the X, Esc and a click outside are [hide] too.
enum CommitDialogResult { accept, hide, cancel }

/// The commit message as a dialog over the app, from any mode: a text area of about 90 x 6
/// characters that can be resized from its lower right corner, and Accept (commit what is staged),
/// Hide (keep the text) and Cancel (clear it). Edits the session's [CommitDraft], the same text as
/// the Changes commit field. Ctrl+Enter accepts.
class CommitDraftDialog extends StatefulWidget {
  const CommitDraftDialog({super.key, required this.draft});

  final CommitDraft draft;

  @override
  State<CommitDraftDialog> createState() => _CommitDraftDialogState();
}

class _CommitDraftDialogState extends State<CommitDraftDialog> {
  static const _columns = 90, _lines = 6, _minSize = Size(220, 80);
  final _focus = FocusNode(debugLabel: 'commit dialog message');
  late final _size = ValueNotifier<Size>(widget.draft.savedSize ?? _defaultSize());
  late final _blank = ValueNotifier<bool>(widget.draft.isBlank);
  Size _dragStart = Size.zero;
  Offset _pointerStart = Offset.zero;

  @override
  void initState() {
    super.initState();
    widget.draft.text.addListener(_onText);
  }

  @override
  void dispose() {
    widget.draft.text.removeListener(_onText);
    _size.dispose();
    _blank.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// 90 characters by 6 lines in the code font, plus the field's padding.
  static Size _defaultSize() {
    final line = TextPainter(text: const TextSpan(text: 'M', style: T.code), textDirection: TextDirection.ltr)
      ..layout();
    return Size(textWidth('M' * _columns, T.code) + 28, line.height * _lines + 28);
  }

  void _onText() => _blank.value = widget.draft.isBlank;

  void _close(CommitDialogResult r) => Navigator.pop(context, r);

  void _accept() {
    if (!widget.draft.isBlank) _close(CommitDialogResult.accept);
  }

  /// The grip is anchored to the pointer: start size plus pointer travel, clamped to the window.
  void _gripDown(DragStartDetails d) {
    _dragStart = _fit(_size.value);
    _pointerStart = d.globalPosition;
  }

  void _gripMove(DragUpdateDetails d) {
    final to = _dragStart + (d.globalPosition - _pointerStart);
    _size.value = Size(to.width, to.height);
  }

  void _gripEnd([Object? _]) => widget.draft.saveSize(_fit(_size.value));

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: C.surface,
      constraints: const BoxConstraints(), // the text area sets the width, not the default 560
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ValueListenableBuilder<Size>(
          valueListenable: _size,
          builder: (context, size, field) => SizedBox(
            width: _fit(size).width,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _title(),
                const SizedBox(height: 10),
                SizedBox(height: _fit(size).height, child: field),
                const SizedBox(height: 12),
                _buttons(),
              ],
            ),
          ),
          child: _textArea(),
        ),
      ),
    );
  }

  Widget _title() => Row(
    children: [
      const Expanded(child: Text('Commit message', style: T.title)),
      Tip(
        'Close, the text stays (Esc)',
        child: IconButton(
          key: const ValueKey('commit-dialog-x'),
          icon: const Icon(Icons.close, size: 16),
          visualDensity: VisualDensity.compact,
          mouseCursor: SystemMouseCursors.click,
          onPressed: () => _close(CommitDialogResult.hide),
        ),
      ),
    ],
  );

  /// The window leaves room for the dialog's padding and the title and buttons rows.
  Size _fit(Size size) {
    final win = MediaQuery.sizeOf(context);
    return Size(
      size.width.clamp(_minSize.width, (win.width - 120).clamp(_minSize.width, double.infinity)),
      size.height.clamp(_minSize.height, (win.height - 220).clamp(_minSize.height, double.infinity)),
    );
  }

  /// The field with the resize grip on its lower right corner.
  Widget _textArea() => Stack(
    children: [
      Positioned.fill(
        child: CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.enter, control: true): _accept},
          child: TextField(
            controller: widget.draft.text,
            focusNode: _focus,
            autofocus: true,
            expands: true,
            maxLines: null,
            minLines: null,
            textAlignVertical: TextAlignVertical.top,
            style: T.code,
          ),
        ),
      ),
      Positioned(right: 0, bottom: 0, child: _grip()),
    ],
  );

  Widget _grip() => Tip(
    'Drag to resize',
    child: MouseRegion(
      cursor: SystemMouseCursors.resizeDownRight,
      child: GestureDetector(
        key: const ValueKey('commit-dialog-grip'),
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onPanStart: _gripDown,
        onPanUpdate: _gripMove,
        onPanEnd: _gripEnd,
        onPanCancel: _gripEnd,
        child: const Padding(padding: EdgeInsets.all(3), child: Icon(Icons.south_east, size: 12, color: C.faint)),
      ),
    ),
  );

  Widget _buttons() => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      Tip(
        'Close and throw the text away',
        child: SmallButton('Cancel', onPressed: () => _close(CommitDialogResult.cancel)),
      ),
      const SizedBox(width: 8),
      Tip(
        'Close, the text is here again next time',
        child: SmallButton('Hide', onPressed: () => _close(CommitDialogResult.hide)),
      ),
      const SizedBox(width: 8),
      ValueListenableBuilder<bool>(
        valueListenable: _blank,
        builder: (context, blank, _) => Tip(
          'Commit what is staged with this message (Ctrl+Enter)',
          child: SmallButton('Accept', primary: true, onPressed: blank ? null : _accept),
        ),
      ),
    ],
  );
}

/// Shows the commit dialog over the app and does what it was closed with: Cancel clears the draft,
/// Accept commits what is staged (the draft is cleared, or kept with the error shown).
Future<void> showCommitDraftDialog(BuildContext context, Session session) async {
  final draft = session.commitDraft;
  final r = await showDialog<CommitDialogResult>(context: context, builder: (_) => CommitDraftDialog(draft: draft));
  switch (r) {
    case CommitDialogResult.cancel:
      draft.clear();
    case CommitDialogResult.accept:
      final err = await draft.commit(session.actions);
      if (context.mounted) showActionError(context, err);
    case CommitDialogResult.hide || null:
      break;
  }
}
