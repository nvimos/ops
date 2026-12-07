import 'package:material_ui/material_ui.dart';

import '../search_field_scope.dart';
import '../theme.dart';
import '../widgets.dart';

/// Path filter field above the list (`/` / `gi`).
class AddIgnoreFilter extends StatelessWidget {
  const AddIgnoreFilter({super.key, required this.controller, required this.focus, required this.onChanged});

  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
    child: SearchFieldScope(
      controller: controller,
      child: ClearOnAltX(
        controller: controller,
        onCleared: onChanged,
        child: TextField(
          controller: controller,
          focusNode: focus,
          style: T.body,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search, size: 15, color: C.muted),
            prefixIconConstraints: const BoxConstraints(minWidth: 30),
            suffixIcon: ClearButton(controller: controller, onCleared: onChanged),
            suffixIconConstraints: ClearButton.constraints,
            hintText: 'Filter (/)',
          ),
          onChanged: onChanged,
        ),
      ),
    ),
  );
}
