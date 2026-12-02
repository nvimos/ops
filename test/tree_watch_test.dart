// TreeWatch hides how the systems watch a tree: one recursive watch, or one watch per folder. The
// tests choose the way through `recursive`, so they run the same on every system.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/tree_watch.dart';

import 'support/temp_dirs.dart';

String slashed(String path) => path.replaceAll(r'\', '/');

/// A source that records which folders were watched and how, and watches them for real.
class Recorder {
  final calls = <(String, bool)>[];

  Stream<FileSystemEvent> call(String dir, {required bool recursive}) {
    calls.add((dir, recursive));
    return Directory(dir).watch(recursive: recursive);
  }

  Set<String> get dirs => {for (final c in calls) c.$1};
}

Future<Directory> tree() async {
  final dir = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_tree_'));
  for (final d in ['a/b', 'build/x']) {
    await Directory('${dir.path}/$d').create(recursive: true);
  }
  await fsEventsQuiet();
  return dir;
}

TreeWatch watching(
  Directory dir,
  Recorder rec, {
  bool? recursive,
  bool deep = true,
  void Function(String dir)? onLost,
  WatchSource? source,
}) {
  final w = TreeWatch(
    dir.path,
    onEvent: (_) {},
    onLost: onLost,
    deep: deep,
    recursive: recursive,
    skip: (path) => path.endsWith('/build'),
    source: source ?? rec.call,
  );
  addTearDown(w.close);
  return w;
}

Future<void> until(bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 8));
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

void main() {
  test('where one watch covers a tree, the tree gets exactly one', () async {
    final dir = await tree();
    final rec = Recorder();
    watching(dir, rec, recursive: true);
    expect(rec.calls, [(slashed(dir.path), true)]);
  });

  test('without a recursive watch every folder gets its own, a skipped one and what is under it none', () async {
    final dir = await tree();
    final rec = Recorder();
    watching(dir, rec, recursive: false);
    final root = slashed(dir.path);
    expect(rec.dirs, {root, '$root/a', '$root/a/b'});
    expect(rec.calls.every((c) => c.$2 == false), isTrue);
  });

  test('a folder that is not deep is watched alone, on either kind of system', () async {
    for (final recursive in [true, false]) {
      final dir = await tree();
      final rec = Recorder();
      watching(dir, rec, recursive: recursive, deep: false);
      expect(rec.calls, [(slashed(dir.path), false)], reason: 'recursive: $recursive');
    }
  });

  test('a folder created later is armed, a skipped one is not', () async {
    final dir = await tree();
    final rec = Recorder();
    watching(dir, rec, recursive: false);
    final root = slashed(dir.path);
    await Directory('$root/skip/build').create(recursive: true);
    await Directory('$root/c').create();
    await until(() => rec.dirs.contains('$root/c'));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(rec.dirs.contains('$root/build'), isFalse);
    expect(rec.calls.where((c) => c.$1 == '$root/c'), hasLength(1));
  });

  test('a watch that ends is reported, and armed again a second later', () async {
    final dir = await tree();
    final rec = Recorder();
    final controllers = <StreamController<FileSystemEvent>>[];
    final lost = <String>[];
    watching(dir, rec, recursive: true, onLost: lost.add, source: (d, {required recursive}) {
      rec.calls.add((d, recursive));
      final c = StreamController<FileSystemEvent>();
      controllers.add(c);
      return c.stream;
    });
    expect(rec.calls, hasLength(1));
    await controllers.single.close();
    await until(() => lost.isNotEmpty);
    expect(lost.single, slashed(dir.path));
    await until(() => rec.calls.length == 2);
    expect(rec.calls.last, (slashed(dir.path), true));
  });
}
