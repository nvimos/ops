import 'package:material_ui/material_ui.dart';

import '../../state/branch_picker.dart';
import '../../state/history.dart';
import '../../state/picker_focus.dart';
import '../branch_picker.dart';
import '../theme.dart';
import 'history_header.dart';
import '../pointer_tooltip.dart';

/// The header's ref filter: the button that opens the picker, and while refs are ticked a chip
/// ("2 refs") that clears them.
class RefFilterButton extends StatelessWidget {
  const RefFilterButton({super.key, required this.state, required this.onOpen});

  final HistoryState state;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final n = state.ticks.length;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (n > 0) ...[
          _RefsChip(count: n, applied: state.refsApplied, onClear: state.clearTicks),
          const SizedBox(width: 2),
        ],
        ToggleAction(
          icon: Icons.call_split,
          on: n > 0,
          tooltip: 'Choose the branches to draw (b)',
          onPressed: onOpen,
        ),
      ],
    );
  }
}

class _RefsChip extends StatelessWidget {
  const _RefsChip({required this.count, required this.applied, required this.onClear});

  final int count;
  final bool applied;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Tooltip(positionDelegate: pointerTooltipPosition, 
      message: applied ? 'Drawing the ticked refs only. Click to draw the default branches again' : 'None of the ticked refs exist now, so the default branches show. Click to clear',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onClear,
          child: SelectionContainer.disabled(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('$count ref${count == 1 ? '' : 's'}', style: T.small.copyWith(color: C.accent)),
                  const SizedBox(width: 2),
                  const Icon(Icons.close, size: 12, color: C.muted),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Opens the ref filter: the branch picker in tick mode, with the list open at once. A tick is
/// kept as it is clicked; closing the dialog changes nothing more.
Future<void> showRefFilter(BuildContext context, HistoryState state) =>
    showDialog<void>(context: context, builder: (_) => RefFilterDialog(state: state));

class RefFilterDialog extends StatefulWidget {
  const RefFilterDialog({super.key, required this.state});

  final HistoryState state;

  @override
  State<RefFilterDialog> createState() => _RefFilterDialogState();
}

class _RefFilterDialogState extends State<RefFilterDialog> {
  final _focus = PickerFocusNode(debugLabel: 'history refs');
  final _open = ValueNotifier(0);
  /// Where Escape leaves the field for; the next Escape from here closes the dialog.
  final _dialog = FocusNode(debugLabel: 'history refs dialog');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _open.value++;
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _open.dispose();
    _dialog.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: C.surface2,
      child: SizedBox(
        width: 440,
        height: 420,
        child: Focus(
          focusNode: _dialog,
          child: Padding(padding: const EdgeInsets.all(14), child: _content()),
        ),
      ),
    );
  }

  Widget _content() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Branches to draw', style: T.body),
      const SizedBox(height: 4),
      Text('Tick refs, local or remote. None ticked draws the default branches.', style: T.tiny),
      const SizedBox(height: 10),
      _picker(widget.state),
    ],
  );

  Widget _picker(HistoryState st) => BranchPicker(
    value: '',
    names: st.branchNames,
    focus: _focus,
    leave: _dialog,
    onPick: (_) {},
    mode: PickMode.tick,
    ticks: {...st.ticks},
    openList: _open,
    loadRemotes: remoteLoaderOf(st.session),
    fetchRemotes: remoteFetcherOf(st.session),
    onTicked: st.setTicks,
  );
}
