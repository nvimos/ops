import 'dart:io';

import 'package:path/path.dart' as p;

/// The host's path rules: separators, roots and parent lookup, so the app can run
/// on Windows and on Linux without hardcoded separators or drive letters.
final p.Context hostPaths = Platform.isWindows ? p.windows : p.posix;

/// The folder the platform keeps a program's per-user settings in: `%APPDATA%` on Windows,
/// `~/Library/Application Support` on macOS, `$XDG_CONFIG_HOME` or `~/.config` on Linux. Null when
/// the home folder is unknown too.
String? appDataBase([Map<String, String>? env, bool? windows, bool? macOS]) {
  final values = env ?? Platform.environment;
  final home = values['HOME'] ?? values['USERPROFILE'];
  if (windows ?? Platform.isWindows) return values['APPDATA'] ?? home;
  if (home == null) return null;
  if (macOS ?? Platform.isMacOS) return '$home/Library/Application Support';
  return values['XDG_CONFIG_HOME'] ?? '$home/.config';
}

/// A path in the form the app stores and shows: canonical for the platform's
/// rules, with forward slashes so rows, the console and the spec read the same
/// on both platforms. [windows] picks those rules instead of the host's, for a
/// fake or remote file system of the other kind.
String canonicalPath(String path, {bool? windows}) {
  final isWindows = windows ?? Platform.isWindows;
  final paths = isWindows ? p.windows : p.posix;
  final normalized = paths.normalize(path);
  return isWindows ? normalized.replaceAll(r'\', '/') : normalized;
}

/// Absolute path of [relative] inside [root], in the canonical form above.
String pathIn(String root, String relative) =>
    canonicalPath(hostPaths.join(canonicalPath(root), relative));

/// [path] with symbolic links resolved, or null when the file system cannot
/// resolve them (some RAM disks fail where a normal folder succeeds). A path
/// that does not exist is not such a case: that error is passed on.
Future<String?> resolvedPathOrNull(String path) async {
  try {
    return await Directory(path).resolveSymbolicLinks();
  } on FileSystemException {
    if (!Directory(path).existsSync()) rethrow;
    return null;
  }
}

/// The sync form of [resolvedPathOrNull].
/// The sync form of [resolvedPathOrNull].
String? resolvedPathOrNullSync(String path) {
  try {
    return Directory(path).resolveSymbolicLinksSync();
  } on FileSystemException {
    if (!Directory(path).existsSync()) rethrow;
    return null;
  }
}

/// [path] with symbolic links resolved; on a file system that cannot resolve
/// them, the absolute path as written.
Future<String> resolvedPath(String path) async =>
    await resolvedPathOrNull(path) ?? Directory(path).absolute.path;

/// The sync form of [resolvedPath].
String resolvedPathSync(String path) => resolvedPathOrNullSync(path) ?? Directory(path).absolute.path;
