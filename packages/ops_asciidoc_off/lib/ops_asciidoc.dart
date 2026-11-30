/// AsciiDoc for the preview pane: the stub, `make configure asciidoc=on` swaps in the real package.
library;

/// Whether this build renders AsciiDoc. False here: the preview shows an AsciiDoc file as text and
/// has no Rendered / Text switch for it.
const bool asciidocBuiltIn = false;

/// Never shown in this build ([asciidocBuiltIn] is false); the source, unchanged, if it is.
String asciidocToHtml(String source) => source;
