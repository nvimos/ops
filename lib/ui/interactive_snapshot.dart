import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show AlertDialog, Dialog;

import '../backend/models.dart';

/// The version of the status file's fields; the harness refuses a build that writes an older one
/// (`$InteractiveProbeVersion` in `tool/interactive/harness.ps1`: keep the two equal).
const interactiveProbeVersion = 3;

/// What `make test-interactive` reads about the window besides focus and mode: the open dialog's
/// words and which of its buttons has the keyboard, the text of the field with the keyboard, and the
/// repository status the file modes show. Not to be called during a build.
Map<String, Object?> interactiveSnapshot(Status? status, {List<Map<String, Object?>> tasks = const []}) {
  final dialog = _openDialog();
  final focus = FocusManager.instance.primaryFocus;
  return {
    'probe': interactiveProbeVersion,
    'dialogOpen': dialog != null,
    'dialog': dialog == null ? const <String>[] : _texts(dialog),
    'focusLabel': dialog == null ? '' : _buttonLabel(focus),
    'input': _input(focus),
    'branch': status?.branch ?? '',
    'statusRead': status != null,
    'tasks': tasks,
    'files': [
      for (final f in status?.files ?? const <StatusFile>[])
        {'path': f.path, 'staged': f.staged, 'unstaged': f.unstaged, 'untracked': f.untracked},
    ],
  };
}

/// The topmost dialog: the last one in the tree's order.
Element? _openDialog() {
  Element? found;
  void visit(Element e) {
    if (e.widget is AlertDialog || e.widget is Dialog) {
      found = e;
    } else {
      e.visitChildren(visit);
    }
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}

List<String> _texts(Element root) {
  final out = <String>[];
  void visit(Element e) {
    final w = e.widget;
    if (w is Text) {
      final text = w.data ?? w.textSpan?.toPlainText() ?? '';
      if (text.isNotEmpty) out.add(text);
    } else {
      e.visitChildren(visit);
    }
  }

  root.visitChildren(visit);
  return out;
}

/// The words of the button with the keyboard; empty when a scope (no button) has it.
String _buttonLabel(FocusNode? node) {
  final context = node?.context;
  if (node is FocusScopeNode || context is! Element) return '';
  return _texts(context).join(' ');
}

String _input(FocusNode? node) =>
    node?.context?.findAncestorStateOfType<EditableTextState>()?.textEditingValue.text ?? '';
