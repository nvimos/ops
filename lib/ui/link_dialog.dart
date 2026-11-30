/// What the preview shows for a link it does not open.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../state/preview_links.dart';
import 'theme.dart';
import 'widgets.dart';

/// Show why [link] is not opened.
Future<void> showRefusedLink(BuildContext context, TextLink link) => showDialog<void>(
  context: context,
  builder: (context) => RefusedLinkDialog(link: link),
);

/// A link the app does not open: why, the link as text, and Copy. As in every modal, the title and
/// the text are selectable and the buttons stay buttons.
class RefusedLinkDialog extends StatelessWidget {
  const RefusedLinkDialog({super.key, required this.link});

  final TextLink link;

  void _copy(BuildContext context) {
    Clipboard.setData(ClipboardData(text: visibleText(link.text)));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => SelectionArea(
    child: AlertDialog(
      backgroundColor: C.surface,
      scrollable: true,
      title: const Text('Link not opened', style: T.title),
      content: SizedBox(width: 520, child: _body()),
      actions: [SelectionContainer.disabled(child: _buttons(context))],
    ),
  );

  Widget _body() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(link.reason, style: T.small),
      const SizedBox(height: 10),
      Text(visibleText(link.text), style: T.code),
    ],
  );

  Widget _buttons(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      Tip(
        'Close without copying (Esc)',
        child: SmallButton('Close', autofocus: true, onPressed: () => Navigator.pop(context)),
      ),
      const SizedBox(width: 8),
      Tip(
        'Copy the link as text',
        child: SmallButton('Copy', icon: Icons.copy, onPressed: () => _copy(context)),
      ),
    ],
  );
}
