import 'package:material_ui/material_ui.dart';

import '../local/tool_finder.dart';
import 'pointer_tooltip.dart';
import 'theme.dart';
import 'widgets.dart';

/// Settings → Git → Merge tools: where Meld and Mergiraf were found (read-only), or "not found"
/// with the places searched, and a Look again button ([ToolFinder.rescan]).
class MergeToolRows extends StatefulWidget {
  const MergeToolRows({super.key, this.finder});

  /// Tests pass their own; the app's by default.
  final ToolFinder? finder;

  static const tools = [Tool.meld, Tool.mergiraf];

  @override
  State<MergeToolRows> createState() => _MergeToolRowsState();
}

class _MergeToolRowsState extends State<MergeToolRows> {
  ToolFinder get _finder => widget.finder ?? ToolFinder.instance;
  Map<Tool, String?> _found = const {};

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    final found = {for (final t in MergeToolRows.tools) t: await _finder.find(t)};
    if (mounted) setState(() => _found = found);
  }

  void _again() {
    _finder.rescan();
    _look();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final t in MergeToolRows.tools) _ToolRow(tool: t, path: _found[t], looked: _found.containsKey(t)),
      _LookAgain(onPressed: _again),
    ],
  );
}

/// One program: its name, then the path found, or "not found" with what was searched.
class _ToolRow extends StatelessWidget {
  const _ToolRow({required this.tool, required this.path, required this.looked});

  final Tool tool;
  final String? path;
  final bool looked;

  String get _label => switch (tool) {
    Tool.meld => 'Meld',
    Tool.mergiraf => 'Mergiraf',
    Tool.nvimQt => 'nvim-qt',
  };

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 90, child: Text(_label, style: T.body)),
        Expanded(
          child: SelectableText(
            !looked ? 'looking…' : path ?? 'not found; looked in ${tool.searched}',
            style: path == null ? T.tiny : T.code,
          ),
        ),
      ],
    ),
  );
}

class _LookAgain extends StatelessWidget {
  const _LookAgain({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Tooltip(
        positionDelegate: pointerTooltipPosition,
        message: 'Search PATH and the install folders again',
        child: SmallButton('Look again', icon: Icons.refresh, onPressed: onPressed),
      ),
    ),
  );
}
