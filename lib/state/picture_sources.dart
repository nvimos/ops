/// Which pictures a rendered document may load. A picture is read as soon as the document is drawn,
/// with no click, and the document is repository content: so only files of this machine are read.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// Why the picture at [source] is not loaded for a document in [folder], or null when it may be.
/// [source] is what a loader would read: a file path, or an address with its scheme (`file:`,
/// `data:`, `https:`). A network share is read only when the document is on that share. [linkTarget]
/// replaces the disk's links (tests).
String? pictureRefusal(String source, {required String folder, String? Function(String path) linkTarget = _linkTarget}) {
  final scheme = _scheme.firstMatch(source)?.group(1)?.toLowerCase();
  return switch (scheme) {
    null => _pathRefusal(source, folder, linkTarget),
    'data' => null,
    'http' || 'https' => 'a web picture is not fetched',
    'file' => switch (_filePath(source)) {
      null => 'not a readable file address',
      final path => _pathRefusal(path, folder, linkTarget),
    },
    _ => '$scheme: pictures are not loaded',
  };
}

/// The path a loader reads for the `file:` address [url].
String? _filePath(String url) {
  try {
    return Uri.parse(url).toFilePath(windows: Platform.isWindows);
  } on Object {
    // A host elsewhere than Windows, an encoded slash, bytes that are no text.
    return null;
  }
}

/// [path] and every link on the way to it stay off the network, or on the share of [folder].
String? _pathRefusal(String path, String folder, String? Function(String path) linkTarget) {
  var rest = path;
  for (var followed = 0; followed < 16; followed++) {
    if (_isShare(rest)) return _onShareOf(folder, rest) ? null : _share;
    final next = _followFirstLink(p.windows.normalize(_backslashes(rest)), linkTarget);
    if (next == null) return null;
    rest = next;
  }
  return 'its links do not end';
}

/// [folder] is on a share, and [path] on the same one.
bool _onShareOf(String folder, String path) {
  if (!_isShare(folder)) return false;
  // Backslashes first: `normalize` takes one of two leading forward slashes away.
  final home = p.windows.normalize(_backslashes(folder));
  return p.windows.isWithin(p.windows.rootPrefix(home), p.windows.normalize(_backslashes(path)));
}

/// [path] with its first link replaced by the link's target, or null when no part of it is a link.
String? _followFirstLink(String path, String? Function(String path) linkTarget) {
  final parts = p.windows.split(path);
  var at = parts.first;
  for (var i = 1; i < parts.length; i++) {
    at = p.windows.join(at, parts[i]);
    final target = linkTarget(at);
    if (target == null) continue;
    // A link's target may be written as the system keeps it: `\??\C:\x`, `\??\UNC\server\share`.
    final plain = target.replaceFirst(_devicePrefix, '');
    final named = plain.toUpperCase().startsWith(r'UNC\') ? '\\\\${plain.substring(4)}' : plain;
    return p.windows.joinAll([p.windows.dirname(at), named, ...parts.skip(i + 1)]);
  }
  return null;
}

/// A UNC or device path: two slashes of either kind at its start.
bool _isShare(String path) => _backslashes(path).startsWith(r'\\');

String _backslashes(String path) => path.replaceAll('/', r'\');

String? _linkTarget(String path) {
  try {
    return FileSystemEntity.isLinkSync(path) ? Link(path).targetSync() : null;
  } on FileSystemException {
    return null;
  }
}

const _share = 'a picture on a network share is not read: that would send your Windows sign-in to its machine';

/// A scheme of two letters or more: one letter is a drive.
final _scheme = RegExp(r'^([A-Za-z][A-Za-z0-9+.-]+):');
final _devicePrefix = RegExp(r'^(\\\?\?\\|\\\\\?\\)');
