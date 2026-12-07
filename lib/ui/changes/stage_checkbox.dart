import 'package:material_ui/material_ui.dart';

import '../pointer_tooltip.dart';
import '../theme.dart';
import '../widgets.dart';

/// The button at the end of a file or folder row: the word "add", which stages it; for a staged one
/// the checked box, which unstages it.
class StageCheckbox extends StatelessWidget {
  const StageCheckbox({super.key, required this.staged, required this.onTap, this.what = 'current file'});

  final bool staged;
  final VoidCallback onTap;

  /// What the click acts on, for the tooltip ("current file", "folder").
  final String what;

  @override
  Widget build(BuildContext context) {
    // The add button shows only while the mouse is over its row (always where there is no mouse);
    // the checked box of a staged item always shows, it is state. The space stays, so rows line up.
    if (!staged && !RowHover.of(context)) return const SizedBox(width: _width);
    return _button();
  }

  static const _width = 30.0;

  Widget _button() => Tooltip(positionDelegate: pointerTooltipPosition, 
    message: staged ? 'Unstage $what' : 'Stage $what',
    child: InkWell(
      mouseCursor: SystemMouseCursors.click,
      onTap: onTap,
      child: SizedBox(
        width: 30,
        child: Center(
          child: staged
              ? const Icon(Icons.check_box, size: 16, color: C.accent)
              : const Text('add', style: TextStyle(fontSize: 12, color: C.muted)),
        ),
      ),
    ),
  );
}
