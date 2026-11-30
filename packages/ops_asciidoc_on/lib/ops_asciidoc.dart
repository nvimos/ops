/// AsciiDoc for the preview pane: the common subset, converted to HTML in Dart.
library;

export 'src/convert.dart' show asciidocToHtml;

/// Whether this build renders AsciiDoc. True here; `make configure asciidoc=off` swaps in the stub.
const bool asciidocBuiltIn = true;
