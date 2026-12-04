import 'package:material_ui/material_ui.dart';

import '../backend/models.dart';
import '../state/changes.dart' show RemoteChoice;
import 'theme.dart';
import 'widgets.dart';
import 'pointer_tooltip.dart';

/// The question of the setting Picking a remote branch = Ask: a local name for the new branch
/// (editable, a clash shown under the field) and Track it or Detach. Null: Cancel. [clash] says why
/// a name cannot be used, null when it can.
Future<RemoteChoice?> askRemoteCheckout(
  BuildContext context, {
  required RemoteBranch branch,
  required String? Function(String name) clash,
}) => showDialog<RemoteChoice>(
  context: context,
  builder: (_) => RemotePickDialog(branch: branch, clash: clash),
);

/// Dialog page: owns the name field; the clash check is the state's.
class RemotePickDialog extends StatefulWidget {
  const RemotePickDialog({super.key, required this.branch, required this.clash});

  final RemoteBranch branch;
  final String? Function(String name) clash;

  @override
  State<RemotePickDialog> createState() => _RemotePickDialogState();
}

class _RemotePickDialogState extends State<RemotePickDialog> {
  late final _name = TextEditingController(text: widget.branch.name);
  final _nameFocus = FocusNode(debugLabel: 'new branch name');

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _track() => Navigator.pop(context, RemoteChoice.track(_name.text.trim()));

  void _detach() => Navigator.pop(context, const RemoteChoice.detach());

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: C.surface,
    title: Text('Check out ${widget.branch.full}?', style: T.title),
    content: SizedBox(width: 380, child: ValueListenableBuilder(valueListenable: _name, builder: (_, v, _) => _body(v.text))),
    actions: _actions(),
  );

  Widget _body(String text) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Track it makes a local branch that follows the remote one; Detach checks out its commit only.', style: T.small),
      const SizedBox(height: 10),
      TextField(
        controller: _name,
        focusNode: _nameFocus,
        autofocus: true,
        style: T.body,
        onSubmitted: (_) => widget.clash(text) == null ? _track() : null,
        decoration: InputDecoration(labelText: 'Local branch name', errorText: widget.clash(text)),
      ),
    ],
  );

  List<Widget> _actions() => [
    SelectionContainer.disabled(
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 8,
        children: [
          _DialogButton(tip: 'Leave everything as it is (Esc)', child: SmallButton('Cancel', onPressed: () => Navigator.pop(context))),
          _DialogButton(
            tip: 'Check out the commit, detached; no branch is made',
            child: SmallButton('Detach', onPressed: _detach),
          ),
          ValueListenableBuilder(
            valueListenable: _name,
            builder: (_, v, _) => _DialogButton(
              tip: 'Make the local branch and switch to it, tracking ${widget.branch.full}',
              child: SmallButton('Track it', primary: true, onPressed: widget.clash(v.text) == null ? _track : null),
            ),
          ),
        ],
      ),
    ),
  ];
}

/// A button with its tooltip, in a semantics node of its own (see CLAUDE.md, tooltip semantics).
class _DialogButton extends StatelessWidget {
  const _DialogButton({required this.tip, required this.child});

  final String tip;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(container: true, child: Tooltip(positionDelegate: pointerTooltipPosition, message: tip, child: child));
}
