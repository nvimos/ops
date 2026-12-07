import 'dart:io';

import 'git_repo.dart';

/// Rename [src] to [dst] on disk. [from] and [to] are the user-facing paths in errors.
///
/// Kept in its own library so Windows Access-denied retries (TASK-272) can land here
/// without fighting other LocalBackend splits.
Future<void> renamePath(String src, String dst, {required String from, required String to}) async {
  if (!await FileSystemEntity.isFile(src) && !await Directory(src).exists()) {
    throw GitException('nvimos: no such file or folder $from');
  }
  if (await FileSystemEntity.isFile(dst) || await Directory(dst).exists()) {
    throw GitException('nvimos: $to already exists');
  }
  await Directory(dst).parent.create(recursive: true);
  if (await FileSystemEntity.isDirectory(src)) {
    await _renameWithRetry(() => Directory(src).rename(dst));
  } else {
    await _renameWithRetry(() => File(src).rename(dst));
  }
}

/// Windows briefly refuses a folder rename while a recursive watcher or indexer still holds it
/// (`Access is denied`, ERROR_ACCESS_DENIED = 5). [MoveLock] covers our own opens; a few short
/// retries clear the rest (TASK-272 / archive_fallback).
Future<T> _renameWithRetry<T>(Future<T> Function() rename) async {
  const attempts = 5;
  Object? last;
  for (var i = 0; i < attempts; i++) {
    try {
      return await rename();
    } on FileSystemException catch (e) {
      last = e;
      if (!Platform.isWindows || e.osError?.errorCode != 5 || i == attempts - 1) rethrow;
      await Future<void>.delayed(Duration(milliseconds: 20 * (i + 1)));
    }
  }
  throw last!;
}
