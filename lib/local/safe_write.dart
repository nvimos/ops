/// Rewriting a file so that a kill or a full disk leaves either the old text or the new one, and
/// one read-modify-write of a file at a time.
library;

import 'dart:io';

/// The text goes to a file beside [file] first, which then takes its place. Windows refuses the
/// rename while another program holds the file; after a few tries the file is written in place, as
/// before. A link is followed, so the link stays a link.
Future<void> replaceFile(File file, String text) async {
  final target = await FileSystemEntity.isLink(file.path) ? File(await file.resolveSymbolicLinks()) : file;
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
  final target = FileSystemEntity.isLinkSync(file.path) ? File(file.resolveSymbolicLinksSync()) : file;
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
