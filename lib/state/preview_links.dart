/// Where a link in a rendered document goes: the preview follows it like a small browser. The
/// document is repository content, so its links are classified before anything acts on them: only
/// web and mail addresses reach the system's shell.
library;

import 'package:path/path.dart' as p;

import 'preview_adapters.dart' show DocumentAdapter;

/// What an href is, judged by its text alone (no disk, no document).
sealed class LinkClass {
  const LinkClass();
}

/// `http`, `https` or `mailto`: the one kind the system may open.
class OpenWeb extends LinkClass {
  const OpenWeb(this.url);

  /// Normalized: spaces and quotes are percent-encoded.
  final String url;
}

/// A local file, as a path or a `file:` URL: it stays in the preview. [path] is decoded, with
/// forward slashes and no fragment; absolute or relative to the document.
class LocalTarget extends LinkClass {
  const LocalTarget(this.path);

  final String path;
}

/// Anything else: shown as text, never opened.
class Refused extends LinkClass {
  const Refused(this.reason);

  final String reason;
}

/// A share on another machine (`\\server\share`, `file://server/share`): reading it signs in to that
/// machine, so it is refused unless the document itself is on that share. [path] is `//server/...`.
class RefusedShare extends Refused {
  const RefusedShare(this.path) : super('A network share: opening it would send your Windows sign-in to that machine.');

  final String path;
}

/// What [href] is; null for a link that stays in the document (`#heading`) or is empty.
LinkClass? classifyLink(String href) {
  final raw = href.trim();
  if (_control.hasMatch(raw)) return const Refused(_controlReason);
  if (_drive.hasMatch(raw)) return _local(raw, encoded: false);
  final scheme = _scheme.firstMatch(raw)?.group(1)?.toLowerCase();
  return switch (scheme) {
    null => _local(raw, encoded: true),
    'http' || 'https' || 'mailto' => _web(raw),
    'file' => _fileUrl(raw),
    _ => Refused('$scheme: links are not opened.'),
  };
}

LinkClass _web(String raw) {
  final uri = Uri.tryParse(raw);
  final complete = uri != null && (uri.scheme == 'mailto' ? uri.path.isNotEmpty : uri.host.isNotEmpty);
  return complete ? OpenWeb(uri.toString()) : const Refused('Not a complete web or mail address.');
}

LinkClass? _fileUrl(String raw) {
  final uri = Uri.tryParse(raw);
  if (uri == null) return const Refused(_unreadable);
  // An HTML page's links come resolved against its folder; `#part` alone ends in that folder.
  if (uri.path.endsWith('/')) return null;
  final host = uri.host == 'localhost' ? '' : uri.host;
  return _local(host.isEmpty ? uri.path : '//$host${uri.path}', encoded: true);
}

/// [text] as a local path; [encoded] for a URL, where `%20` is a space.
LinkClass? _local(String text, {required bool encoded}) {
  var path = _slashes(text.split('#').first);
  if (encoded) {
    final decoded = _decode(path.split('?').first);
    if (decoded == null) return const Refused(_unreadable);
    path = _slashes(decoded);
  }
  if (_control.hasMatch(path)) return const Refused(_controlReason);
  if (path.startsWith('//')) return RefusedShare(path);
  if (path.startsWith('/') && _drive.hasMatch(path.substring(1))) path = path.substring(1);
  // A colon past the drive letter names an alternate data stream.
  if (path.indexOf(':', _drive.hasMatch(path) ? 2 : 0) >= 0) return const Refused('Not a file path.');
  return path.isEmpty ? null : LocalTarget(path);
}

String? _decode(String text) {
  try {
    return Uri.decodeComponent(text);
  } on ArgumentError {
    return null;
  } on FormatException {
    return null;
  }
}

/// What a tapped link means.
sealed class PreviewLink {
  const PreviewLink();
}

/// A web address (or mail): the system opens it.
class WebLink extends PreviewLink {
  const WebLink(this.url);

  final String url;
}

/// Another document (markdown or HTML): the preview shows it. [path] is relative to the repo when
/// it is inside it, else absolute, as [PreviewState.load] takes it.
class DocumentLink extends PreviewLink {
  const DocumentLink(this.path);

  final String path;
}

/// Any other local file: the preview shows it, with a button that opens it. [path] is absolute.
class FileLink extends PreviewLink {
  const FileLink(this.path);

  final String path;
}

/// A link that is not followed: its [text] (as written) is shown, to be copied, with the [reason].
class TextLink extends PreviewLink {
  const TextLink(this.text, this.reason);

  final String text;
  final String reason;
}

/// What [href], written in the document at [from] (absolute), points at; null for a link that stays
/// in the document (`#heading`).
PreviewLink? resolveLink(String href, {required String from, required String root}) {
  final text = href.trim();
  final document = _slashes(from);
  return switch (classifyLink(href)) {
    null => null,
    OpenWeb(:final url) => WebLink(url),
    LocalTarget(:final path) => _resolveLocal(path, text: text, from: document, root: root),
    // The path context folds `//server` into `/server`: [_within] puts the slash back.
    RefusedShare(:final path, :final reason) =>
      _within(_posix.normalize(path.substring(1)), _shareOf(document), text: text, reason: reason, root: root),
    Refused(:final reason) => TextLink(text, reason),
  };
}

PreviewLink _resolveLocal(String target, {required String text, required String from, required String root}) {
  final absolute = _drive.hasMatch(target) || target.startsWith('/');
  final share = _shareOf(from);
  final base = share == null ? from : from.substring(1);
  final path = _posix.normalize(absolute ? target : _posix.join(_posix.dirname(base), target));
  if (share != null && !absolute) {
    return _within(path, share, text: text, reason: 'The link leaves the network share.', root: root);
  }
  if (!_drive.hasMatch(path) && !path.startsWith('/')) return TextLink(text, 'The link leaves the drive.');
  return _file(path, root);
}

/// [path] (a share path with one leading slash) when it is on [share], the document's own; else text.
PreviewLink _within(String path, String? share, {required String text, required String reason, required String root}) {
  final full = '/$path';
  final inside = share != null && '${full.toLowerCase()}/'.startsWith(share);
  return inside ? _file(full, root) : TextLink(text, reason);
}

/// `//server/share/`, lower case, for a path on a share; null for any other.
String? _shareOf(String path) => _share.firstMatch(path.toLowerCase())?.group(0);

PreviewLink _file(String absolute, String root) {
  if (DocumentAdapter.kindOf(absolute) == null) return FileLink(absolute);
  final base = _slashes(root).replaceFirst(RegExp(r'/+$'), '');
  final inside = absolute.toLowerCase().startsWith('${base.toLowerCase()}/');
  return DocumentLink(inside ? absolute.substring(base.length + 1) : absolute);
}

/// [text] with the characters that hide or reorder it written out, as `<U+000A>`.
String visibleText(String text) => text.replaceAllMapped(
  _hidden,
  (m) => '<U+${m[0]!.codeUnitAt(0).toRadixString(16).toUpperCase().padLeft(4, '0')}>',
);

/// What a hover over a document link should say: the resolved URL or path, or the reason a refused
/// link is not opened. An in-document anchor (`#heading`) keeps the href as written.
String linkTargetTip(String href, {required String from, required String root}) => switch (resolveLink(
  href,
  from: from,
  root: root,
)) {
  null => href.trim(),
  WebLink(:final url) => url,
  DocumentLink(:final path) => path,
  FileLink(:final path) => path,
  TextLink(:final text, :final reason) => '${visibleText(text)}\n$reason',
};

const _controlReason = 'The link holds control characters.';
const _unreadable = 'The link cannot be read.';
final _drive = RegExp(r'^[A-Za-z]:[\\/]');
final _scheme = RegExp(r'^([A-Za-z][A-Za-z0-9+.\-]*):');
final _share = RegExp(r'^//[^/]+/[^/]+/');
final _control = RegExp(r'[\x00-\x1f\x7f-\x9f]');
final _hidden = RegExp(r'[\x00-\x1f\x7f-\x9f\u{200b}-\u{200f}\u{2028}-\u{202e}\u{2066}-\u{2069}\u{feff}]', unicode: true);
final _posix = p.Context(style: p.Style.posix);
String _slashes(String path) => path.replaceAll(r'\', '/');
