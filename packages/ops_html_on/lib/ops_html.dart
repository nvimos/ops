import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html/dom.dart' as dom;

/// Whether this build renders HTML. True here; `make configure html=off` swaps in the stub.
const bool htmlBuiltIn = true;

/// One HTML document, drawn as Flutter widgets: tags and basic CSS, no JavaScript, no web
/// requests. As tall as its content (the pane scrolls); the text takes part in the surrounding
/// `SelectionArea`. Relative links and pictures resolve against [folder]; [onLink] gets every
/// tapped link, already resolved (`file:///...` for a local one). Before a picture is loaded,
/// [refusal] says why it may not be (see the app's `pictureRefusal`).
class HtmlView extends StatelessWidget {
  const HtmlView({
    super.key,
    required this.html,
    required this.folder,
    required this.style,
    required this.onLink,
    required this.refusal,
  });

  final String html;
  final String folder;
  final TextStyle style;
  final ValueChanged<String> onLink;

  /// Why the picture at an address (`file:`, `data:`, `https:`) or path is not loaded for a document
  /// in a folder, or null.
  final String? Function(String source, {required String folder}) refusal;

  Uri get _base => Uri.directory(folder, windows: true);

  @override
  Widget build(BuildContext context) => HtmlWidget(
    html,
    // The factory below is made once per widget: a document of another folder gets its own.
    key: ValueKey(folder),
    baseUrl: _base,
    textStyle: style,
    buildAsync: false,
    factoryBuilder: () => _Pictures((source) => refusal(source, folder: folder) == null),
    customWidgetBuilder: _refused,
    onTapUrl: (url) {
      onLink(url);
      return true;
    },
  );

  /// In place of an `<img>` that is not loaded: its alt text, and why.
  Widget? _refused(dom.Element element) {
    if (element.localName != 'img') return null;
    final src = element.attributes['src'] ?? '';
    final why = refusal(_resolved(src), folder: folder);
    if (why == null) return null;
    final alt = element.attributes['alt'] ?? src;
    return Text('$alt (not shown: $why)', style: style.copyWith(fontStyle: FontStyle.italic));
  }

  /// [src] as the picture loader will get it: against the folder, unless it has a scheme.
  String _resolved(String src) {
    final uri = src.startsWith('data:') ? null : Uri.tryParse(src);
    return uri == null || uri.hasScheme || src.isEmpty ? src : _base.resolveUri(uri).toString();
  }
}

/// The widget factory's picture loaders, which `<img>` and CSS backgrounds both go through: a file the
/// check [_allows], or bytes inside the page. Nothing is fetched.
class _Pictures extends WidgetFactory {
  _Pictures(this._allows);

  final bool Function(String source) _allows;

  @override
  ImageProvider? imageProviderFromFileUri(String url) => _allows(url) ? super.imageProviderFromFileUri(url) : null;

  @override
  ImageProvider? imageProviderFromNetwork(String url) => null;

  @override
  ImageProvider? imageProviderFromAsset(String url) => null;
}
