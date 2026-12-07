import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../nav_keys.dart';
import '../pointer_tooltip.dart';
import '../theme.dart';
import '../widgets.dart';

/// At the end of the commit message field: open it in a large modal, and clear it (only while
/// there is text).
class _FieldButtons extends StatelessWidget {
  const _FieldButtons({required this.controller, required this.focus, required this.onExpand});

  final TextEditingController controller;
  final FocusNode focus;
  final VoidCallback onExpand;

  void _clear() {
    controller.clear();
    focus.requestFocus();
  }

  /// The buttons are one semantics node of their own. Without it the X that comes with the first
  /// letter reshapes the field's node: the editable text gets a new node id, the Windows
  /// accessibility bridge sees its focus move and sends the old node "lost accessibility focus",
  /// and a Material TextField on Windows unfocuses on that. Typing lost the keyboard after one letter.
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _FieldButton(icon: Icons.open_in_full, tip: 'Edit the message in a larger window', onTap: onExpand),
          if (controller.text.isNotEmpty) _FieldButton(icon: Icons.close, tip: 'Clear the message', onTap: _clear),
        ],
      ),
    ),
  );
}

class _FieldButton extends StatelessWidget {
  const _FieldButton({required this.icon, required this.tip, required this.onTap});

  final IconData icon;
  final String tip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(positionDelegate: pointerTooltipPosition, 
    message: tip,
    child: InkWell(
      mouseCursor: SystemMouseCursors.click,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(icon, size: 15, color: C.muted),
      ),
    ),
  );
}

/// Message field and the Commit button.
/// Ctrl+Enter in the message commits; Esc goes back to the file list; Tab goes on to the diff,
/// Shift+Tab back to CHANGES.

class CommitBox extends StatelessWidget {
  const CommitBox({
    super.key,
    required this.controller,
    required this.focus,
    required this.onExpand,
    required this.label,
    required this.enabled,
    required this.onCommit,
    required this.onLeave,
    required this.onTab,
    required this.onShiftTab,
    required this.onArrowAtEdge,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final String label;
  final bool enabled;
  final VoidCallback onExpand, onCommit, onLeave, onTab, onShiftTab;

  /// An arrow key that has nowhere to go inside the field; returns true when it took the key.
  final bool Function(NavDir dir) onArrowAtEdge;

  /// Whether the caret is on the first visual line of the text.
  bool _onFirstLine() {
    final box = focus.context?.findAncestorStateOfType<EditableTextState>()?.renderEditable;
    final caret = controller.selection.extentOffset;
    return box == null || box.getLineAtOffset(TextPosition(offset: caret)).start == 0;
  }

  /// Whether an arrow in direction [dir] would not move the caret: the key steps out instead.
  bool _atEdge(NavDir dir) {
    final sel = controller.selection;
    if (controller.text.isEmpty) return true;
    if (!sel.isCollapsed) return false;
    return switch (dir) {
      NavDir.up => _onFirstLine(),
      NavDir.left => sel.baseOffset <= 0,
      _ => false,
    };
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final arrow =
        k == LogicalKeyboardKey.arrowUp ||
        k == LogicalKeyboardKey.arrowDown ||
        k == LogicalKeyboardKey.arrowLeft ||
        k == LogicalKeyboardKey.arrowRight;
    final nav = arrow ? navKey(e) : null; // letters type into the field
    if (nav == null || !_atEdge(nav.dir)) return KeyEventResult.ignored;
    return onArrowAtEdge(nav.dir) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.enter, control: true): onCommit,
              const SingleActivator(LogicalKeyboardKey.escape): onLeave,
              const SingleActivator(LogicalKeyboardKey.tab): onTab,
              const SingleActivator(LogicalKeyboardKey.tab, shift: true): onShiftTab,
            },
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: _onKey,
              child: TextField(
                controller: controller,
                focusNode: focus,
                minLines: 2,
                maxLines: 6,
                style: T.body,
                decoration: InputDecoration(
                  hintText: 'Commit message  (cc, Ctrl+Enter commits)',
                  suffixIcon: _FieldButtons(controller: controller, focus: focus, onExpand: onExpand),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SmallButton(label, primary: true, onPressed: enabled ? onCommit : null),
        ],
      ),
    );
  }
}
