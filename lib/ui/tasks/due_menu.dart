// The Due property of a task or a proposal: its date, and the menu that sets or clears it.

import 'package:material_ui/material_ui.dart';

import '../../tasks/browser.dart' show fmtDate;
import '../../tasks/model.dart';
import '../theme.dart';
import 'dialogs.dart';
import 'due_label.dart';

/// The dates the menu offers, from [today].
List<(String, DateTime)> dueChoices(DateTime today) => [
  ('Today', today),
  ('Tomorrow', DateTime(today.year, today.month, today.day + 1)),
  ('In a week', DateTime(today.year, today.month, today.day + 7)),
  ('End of month', DateTime(today.year, today.month + 1, 0)),
];

/// The menu value that asks for a date; every other value is the day to write, '' for none.
const _typed = '\u0000typed';

/// The date with how far off it is; a click picks another one or none.
class DueMenu extends StatelessWidget {
  const DueMenu({
    super.key,
    required this.value,
    required this.raw,
    required this.today,
    required this.tip,
    required this.onPick,
    this.open = true,
  });

  final DateTime? value;

  /// What the file holds; shown when it is not a date, so it is not silently missing.
  final String raw;
  final DateTime today;

  /// Unfinished: only then is a past date late.
  final bool open;
  final String tip;

  /// `YYYY-MM-DD`, or '' to take the date out.
  final ValueChanged<String> onPick;

  Future<void> _picked(BuildContext context, String v) async {
    if (v != _typed) return onPick(v);
    final day = await showDialog<DateTime>(context: context, builder: (_) => DueDateDialog(initial: value));
    if (day != null) onPick(fmtDate(day));
  }

  PopupMenuItem<String> _item(String value, String label, {String hint = '', bool enabled = true}) => PopupMenuItem(
    value: value,
    height: 32,
    enabled: enabled,
    mouseCursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
    child: Row(
      children: [
        Expanded(child: Text(label, style: enabled ? T.body : T.small)),
        const SizedBox(width: 16),
        Text(hint, style: T.tiny),
      ],
    ),
  );

  List<PopupMenuEntry<String>> _entries() => [
    for (final (label, day) in dueChoices(today)) _item(fmtDate(day), label, hint: shortDay(day, today)),
    _item(_typed, 'Pick a date…', hint: 'YYYY-MM-DD'),
    const PopupMenuDivider(height: 8),
    _item('', 'No date', enabled: raw.isNotEmpty),
  ];

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: tip,
    color: C.surface2,
    onSelected: (v) => _picked(context, v),
    itemBuilder: (_) => _entries(),
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: SelectionContainer.disabled(child: _DueValue(value: value, raw: raw, today: today, open: open)),
    ),
  );
}

class _DueValue extends StatelessWidget {
  const _DueValue({required this.value, required this.raw, required this.today, required this.open});

  final DateTime? value;
  final String raw;
  final DateTime today;
  final bool open;

  (String, TextStyle, Color) _look() {
    final day = value;
    if (day != null) {
      final color = dueColor(day, today, open: open);
      return (dueTip(day, today), T.body.copyWith(color: color), color);
    }
    if (raw.isNotEmpty) return ('not a date: $raw', T.small.copyWith(color: dueOrange), dueOrange);
    return ('No due date', T.small, C.faint);
  }

  @override
  Widget build(BuildContext context) {
    final (text, style, color) = _look();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.event, size: 14, color: color),
        const SizedBox(width: 8),
        Flexible(child: Text(text, style: style, overflow: TextOverflow.ellipsis)),
      ],
    );
  }
}

/// A date typed as YYYY-MM-DD; a text that is not one keeps the dialog open.
class DueDateDialog extends StatefulWidget {
  const DueDateDialog({super.key, this.initial});

  final DateTime? initial;

  @override
  State<DueDateDialog> createState() => _DueDateDialogState();
}

class _DueDateDialogState extends State<DueDateDialog> {
  late final _text = TextEditingController(text: widget.initial == null ? '' : fmtDate(widget.initial!));
  bool _bad = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final day = parseDay(_text.text);
    if (day != null) return Navigator.of(context).pop(day);
    setState(() => _bad = true);
  }

  void _cancel() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) => SelectionArea(
    child: AlertDialog(
      backgroundColor: C.surface,
      title: Text('Due date', style: T.title),
      content: SizedBox(width: 280, child: _field()),
      actions: [DialogButtons(cancel: _cancel, okLabel: 'Set', okTip: 'Set the due date (Enter)', ok: _submit)],
    ),
  );

  Widget _field() => TextField(
    controller: _text,
    autofocus: true,
    style: T.body,
    decoration: InputDecoration(hintText: 'YYYY-MM-DD', errorText: _bad ? 'Not a date: YYYY-MM-DD' : null),
    onSubmitted: (_) => _submit(),
  );
}
