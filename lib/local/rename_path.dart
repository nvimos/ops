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
    await Directory(src).rename(dst);
  } else {
    await File(src).rename(dst);
  }
}
