import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

/// Whether this build renders markdown. True here; `make configure markdown=off` swaps in the stub.
const bool markdownBuiltIn = true;

/// The colours and text styles of the rendered markdown, from the app's theme.
class MarkdownLook {
  const MarkdownLook({
    required this.body,
    required this.code,
    required this.link,
    required this.muted,
    required this.codeBackground,
    required this.rule,
  });

  final TextStyle body, code;
  final Color link, muted, codeBackground, rule;
}

/// One markdown document, rendered and as tall as its content (the pane scrolls). The text takes
/// part in the surrounding `SelectionArea`. [onLink] gets every tapped link's href as written;
/// relative pictures are read from [folder]. Before a picture is loaded, [refusal] says why it may not
/// be (see the app's `pictureRefusal`). [linkTip] is the hover message for a link (resolved target);
/// the href is used when it is null.
class MarkdownView extends StatelessWidget {
  const MarkdownView({
    super.key,
    required this.data,
    required this.folder,
    required this.look,
    required this.onLink,
    required this.refusal,
    this.linkTip,
  });

  final String data;
  final String folder;
  final MarkdownLook look;
  final ValueChanged<String> onLink;

  /// Why the picture at an address (`file:`, `data:`, `https:`) or path is not loaded for a document
  /// in a folder, or null.
  final String? Function(String source, {required String folder}) refusal;

  /// Hover text for a link's href; null or empty falls back to the href as written.
  final String? Function(String href)? linkTip;

  @override
  Widget build(BuildContext context) {
    final sheet = _sheet(look);
    return MarkdownBody(
      data: data,
      styleSheet: sheet,
      extensionSet: md.ExtensionSet.gitHubFlavored,
      // Keep onTapLink for callers / API parity; the 'a' builder owns the tap (builders skip createLink).
      onTapLink: (text, href, title) {
        if (href != null) onLink(href);
      },
      builders: {'a': _LinkBuilder(onLink: onLink, linkTip: linkTip, style: sheet.a)},
      imageBuilder: _picture,
    );
  }

  /// A picture from the repo, relative to the document. One that is not loaded shows its alt text and
  /// why; one that cannot be drawn shows its alt text.
  Widget _picture(Uri uri, String? title, String? alt) {
    final name = alt ?? uri.toString();
    Widget stand(String text) => Text(text, style: look.body.copyWith(color: look.muted));
    final source = _source(uri);
    final why = refusal(source, folder: folder);
    if (why != null) return stand('$name (not shown: $why)');
    // Pictures written into the text itself (`data:`) are not drawn.
    if (uri.scheme == 'data') return stand(name);
    final file = uri.scheme == 'file' ? File.fromUri(uri) : File(source);
    return Image.file(file, errorBuilder: (context, error, stack) => stand(name));
  }

  /// What would be read for [uri]: an address with a scheme as it is, else a path in the folder.
  /// `//host/...` is an address too, of another machine.
  String _source(Uri uri) {
    // One letter is a drive, which is read as a path in the folder.
    if (uri.scheme.length > 1) return uri.toString();
    if (uri.hasAuthority) return '//${uri.authority}${uri.path}';
    return '$folder/${Uri.decodeComponent(uri.path)}';
  }
}

/// A link as its own widget: tooltip with the target, pointer cursor, tap calls [onLink]. Inside a
/// `SelectionArea` the text would take the I-beam, so the content is `SelectionContainer.disabled`.
/// Its own semantics node keeps the tooltip bubble parented (see the app's Tip / tooltip_semantics).
class _LinkBuilder extends MarkdownElementBuilder {
  _LinkBuilder({required this.onLink, required this.linkTip, required this.style});

  final ValueChanged<String> onLink;
  final String? Function(String href)? linkTip;
  final TextStyle? style;

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final href = element.attributes['href'] ?? '';
    final tip = (linkTip?.call(href) ?? href).trim();
    final textStyle = (preferredStyle ?? style)?.copyWith(
      decoration: TextDecoration.underline,
      decorationColor: (preferredStyle ?? style)?.color,
    );
    Widget child = Text(element.textContent, style: textStyle);
    child = SelectionContainer.disabled(child: child);
    child = MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: href.isEmpty ? null : () => onLink(href),
        child: child,
      ),
    );
    if (tip.isEmpty) return child;
    return Semantics(container: true, child: Tooltip(message: tip, child: child));
  }
}

MarkdownStyleSheet _sheet(MarkdownLook look) {
  final body = look.body;
  TextStyle heading(double scale) => body.copyWith(fontSize: (body.fontSize ?? 14) * scale, fontWeight: FontWeight.w600);
  return MarkdownStyleSheet(
    p: body,
    a: body.copyWith(color: look.link, decoration: TextDecoration.underline, decorationColor: look.link),
    h1: heading(1.6),
    h2: heading(1.35),
    h3: heading(1.15),
    h4: heading(1.0),
    h5: heading(1.0),
    h6: heading(1.0),
    em: const TextStyle(fontStyle: FontStyle.italic),
    strong: const TextStyle(fontWeight: FontWeight.w600),
    del: const TextStyle(decoration: TextDecoration.lineThrough),
    code: look.code.copyWith(backgroundColor: look.codeBackground),
    codeblockDecoration: BoxDecoration(color: look.codeBackground, borderRadius: BorderRadius.circular(4)),
    codeblockPadding: const EdgeInsets.all(8),
    blockquote: body.copyWith(color: look.muted),
    blockquoteDecoration: BoxDecoration(border: Border(left: BorderSide(color: look.rule, width: 3))),
    blockquotePadding: const EdgeInsets.only(left: 10),
    listBullet: body,
    tableHead: body.copyWith(fontWeight: FontWeight.w600),
    tableBody: body,
    tableBorder: TableBorder.all(color: look.rule),
    tableCellsPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    horizontalRuleDecoration: BoxDecoration(border: Border(top: BorderSide(color: look.rule))),
    checkbox: body,
    blockSpacing: 8,
  );
}
