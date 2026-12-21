/// Rewriting a file so that a kill or a full disk leaves either the old text or the new one, and
/// one read-modify-write of a file at a time.
library;

import 'dart:io';

import 'paths.dart';

/// The text goes to a file beside [file] first, which then takes its place. Windows refuses the
/// rename while another program holds the file; after a few tries the file is written in place, as
/// before. A link is followed, so the link stays a link; a link whose target the file system
/// cannot resolve (a RAM disk) is written through in place instead.
Future<void> replaceFile(File file, String text) async {
  final target = await _linkTarget(file);
  if (target == null) {
    await file.writeAsString(text, flush: true);
    return;
  }
  final tmp = _beside(target);
  try {
    await tmp.writeAsString(text, flush: true);
    for (var i = 0; i < _attempts; i++) {
      try {
        await tmp.rename(target.path);
        return;
      } on FileSystemException {
        await Future<void>.delayed(Duration(milliseconds: 20 * (i + 1)));
      }
    }
    await target.writeAsString(text);
  } finally {
    if (await tmp.exists()) await tmp.delete();
  }
}

/// [replaceFile] for a caller that cannot wait: one try, then in place.
void replaceFileSync(File file, String text) {
  final target = _linkTargetSync(file);
  if (target == null) {
    file.writeAsStringSync(text, flush: true);
    return;
  }
  final tmp = _beside(target);
  try {
    tmp.writeAsStringSync(text, flush: true);
    try {
      tmp.renameSync(target.path);
    } on FileSystemException {
      target.writeAsStringSync(text);
    }
  } finally {
    if (tmp.existsSync()) tmp.deleteSync();
  }
}

const _attempts = 5;

/// Reserved: [replaceFile] and [replaceFileSync] write `<target>$tempFileSuffix` beside the
/// target, so a planning-file watcher can ignore it and no other file should claim the name.
const tempFileSuffix = '.nvimos-tmp';

File _beside(File file) => File('${file.path}$tempFileSuffix');

/// What a link at [file] points at, for the rename: [file] itself when it is no link, and null
/// when the file system cannot resolve the link (a RAM disk), so the caller writes through it.
Future<File?> _linkTarget(File file) async {
  if (!await FileSystemEntity.isLink(file.path)) return file;
  final resolved = await resolvedPathOrNull(file.path);
  return resolved == null ? null : File(resolved);
}

/// The sync form of [_linkTarget].
File? _linkTargetSync(File file) {
  if (!FileSystemEntity.isLinkSync(file.path)) return file;
  final resolved = resolvedPathOrNullSync(file.path);
  return resolved == null ? null : File(resolved);
}

final _queues = <String, Future<void>>{};

/// The same file can arrive with different separators or casing on Windows; it gets one queue.
String _queueKey(String path) {
  final slashed = path.replaceAll(r'\', '/');
  return Platform.isWindows ? slashed.toLowerCase() : slashed;
}

/// Run [action], which reads and writes the file at [path], after the ones already asked for it.
Future<T> oneAtATime<T>(String path, Future<T> Function() action) {
  final key = _queueKey(path);
  final before = _queues[key] ?? Future<void>.value();
  final run = before.then((_) => action());
  late final Future<void> done;
  done = run.then<void>((_) {}, onError: (_) {}).whenComplete(() {
    if (identical(_queues[key], done)) _queues.remove(key);
  });
  _queues[key] = done;
  return run;
}
