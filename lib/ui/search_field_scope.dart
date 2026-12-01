import 'package:material_ui/material_ui.dart';

/// Marks a search or filter field for the shell: while [controller] is empty there is nothing to
/// search for yet, so `?` (on the key of `/` on many layouts) opens Help instead of being typed.
class SearchFieldScope extends StatelessWidget {
  const SearchFieldScope({super.key, required this.controller, required this.child});

  final TextEditingController controller;
  final Widget child;

  /// An empty search or filter field has the keyboard.
  static bool get emptyHasFocus {
    final context = FocusManager.instance.primaryFocus?.context;
    final scope = context?.findAncestorWidgetOfExactType<SearchFieldScope>();
    return scope != null && scope.controller.text.isEmpty;
  }

  @override
  Widget build(BuildContext context) => child;
}
