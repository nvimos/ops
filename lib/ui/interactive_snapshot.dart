import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show AlertDialog, Dialog, SelectableText;

import '../backend/models.dart';

/// The version of the status file's fields; the harness refuses a build that writes an older one
/// (`$InteractiveProbeVersion` in `tool/interactive/harness.ps1`: keep the two equal).
const interactiveProbeVersion = 6;

/// What `make test-interactive` reads about the window besides focus and mode: the open dialog's
/// words and which of its buttons has the keyboard, the text of the field with the keyboard, and the
/// repository status the file modes show. Not to be called during a build.
Map<String, Object?> interactiveSnapshot(
  Status? status, {
  List<Map<String, Object?>> tasks = const [],
  String notice = '',
  List<Map<String, Object?>> log = const [],
}) {
  final dialog = _openDialog();
  final focus = FocusManager.instance.primaryFocus;
  return {
    'probe': interactiveProbeVersion,
    'notice': notice,
    'log': log,
    'dialogOpen': dialog != null,
    'dialog': dialog == null ? const <String>[] : _texts(dialog),
    'focusLabel': dialog == null ? '' : _buttonLabel(focus),
    'input': _input(focus),
    'texts': _visibleTexts(),
    'boxes': _textBoxes(),
    'dpr': WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio,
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

/// The words on screen, in tree order: what a verify case reads when a check is about what the app
/// shows (a header, the settings a search left, a connection error) rather than a file or git.
/// Deduplicated and capped, so the status file stays small. Only onstage children are visited: the
/// shell keeps every mode built (ShownStack), and reading a hidden mode's text would judge a screen
/// nobody sees.
const _textsLimit = 500;

List<String> _visibleTexts() {
  final out = <String>[];
  final seen = <String>{};
  void visit(Element e) {
    if (out.length >= _textsLimit) return;
    final w = e.widget;
    final text = switch (w) {
      Text(:final data) => data ?? w.textSpan?.toPlainText(),
      SelectableText(:final data) => data ?? w.textSpan?.toPlainText(),
      _ => null,
    };
    if (text != null && text.isNotEmpty && seen.add(text)) out.add(text);
    e.debugVisitOnstageChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.debugVisitOnstageChildren(visit);
  return out;
}

/// The same onstage words with where they are, in logical pixels from the view's top left: a verify
/// case that needs the pointer (a menu, a checkbox, a facet, a text drag) finds the control by its
/// words and clicks the centre. Flutter's UIA tree does not expose these labels, so the probe is
/// the source; multiply by `dpr` to get the window's client coordinates.
List<Map<String, Object>> _textBoxes() {
  final out = <Map<String, Object>>[];
  void visit(Element e) {
    if (out.length >= _textsLimit) return;
    final w = e.widget;
    final text = switch (w) {
      Text(:final data) => data ?? w.textSpan?.toPlainText(),
      SelectableText(:final data) => data ?? w.textSpan?.toPlainText(),
      _ => null,
    };
    if (text != null && text.isNotEmpty) {
      final box = _renderBoxOf(e);
      if (box != null && box.hasSize) {
        final at = box.localToGlobal(Offset.zero);
        out.add({'t': text, 'x': at.dx, 'y': at.dy, 'w': box.size.width, 'h': box.size.height});
      }
    }
    e.debugVisitOnstageChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.debugVisitOnstageChildren(visit);
  return out;
}

/// The box a widget paints in: the Text's own render object, or the first box under a component
/// (SelectableText wraps its editable text).
RenderBox? _renderBoxOf(Element e) {
  final own = e.renderObject;
  if (own is RenderBox) return own;
  RenderBox? found;
  void visit(Element child) {
    if (found != null) return;
    final render = child.renderObject;
    if (render is RenderBox) {
      found = render;
      return;
    }
    child.visitChildren(visit);
  }

  e.visitChildren(visit);
  return found;
}
