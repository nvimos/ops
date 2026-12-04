/// The preview pane's state: the content of the highlighted files, one under
/// the other. Each file is shown by the first adapter (`preview_adapters.dart`)
/// that accepts it: text as lines, a PDF, a program or a shortcut as a sentence
/// with an Open button. A folder, a file that is gone and a file that cannot be
/// read say so in a line.
///
/// Reading goes through [FileReader], so tests need no disk.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' show isAbsolute;

import 'preview_adapters.dart';
import 'preview_items.dart';

export 'preview_items.dart';

/// The first [limit] bytes of the file at [path]; throws [FileSystemException].
/// [previewLimit] is also what decides "truncated": the reader returns one
/// byte more than that when the file is longer.
typedef FileReader = Future<Uint8List> Function(String path, int limit);

/// The real disk.
Future<Uint8List> readStart(String path, int limit) async {
  final file = await File(path).open();
  try {
    return await file.read(limit);
  } finally {
    await file.close();
  }
}

/// The size of the file at [path], in bytes.
typedef FileSizer = Future<int> Function(String path);

/// What changes when the file at a path is written, moved or removed: a stored preview is shown
/// again only while its stamp is the same. Synchronous, so a cursor step can draw a stored preview
/// in the same frame.
typedef FileStamp = String Function(String path);

/// The real disk: type, modification time and size, one `stat`.
String statStamp(String path) {
  final s = FileStat.statSync(path);
  return '${s.type}:${s.modified.microsecondsSinceEpoch}:${s.size}';
}

class PreviewState extends ChangeNotifier {
  PreviewState({
    required this.root,
    FileReader? read,
    FileSizer? size,
    this.stamp,
    this.adapters = previewAdapters,
    this.renderable = const {DocKind.markdown, DocKind.html, DocKind.asciidoc},
  })  : _read = read ?? readStart,
        _size = size ?? ((path) => File(path).length());

  /// The repository folder the paths are relative to; asked on every load,
  /// because Browse can switch the repository.
  final String Function() root;
  final FileReader _read;
  final FileSizer _size;
  /// Null: nothing is stored, every load reads (a pane that shows one file at a time).
  final FileStamp? stamp;

  /// Each file's items as last read, by absolute path, with the stamp it had then (TASK-251): a
  /// step onto a file read before, or read ahead ([prefetch]), draws at once. At most [cached]
  /// files and [cachedBytes] of what they read (at most [limit] each); the oldest go first. Memory
  /// is spent on purpose here: the user would rather it than wait (2026-12-04).
  final _store = <String, ({String stamp, bool pdf, int bytes, List<PreviewItem> items})>{};
  int _storedBytes = 0;
  static const cached = 500;
  static const cachedBytes = 32 * 1024 * 1024;

  /// A load is under way for other files than the ones shown: the pane dims what it shows until
  /// the new content comes, and it is never blank in between.
  final pending = ValueNotifier(false);

  /// The file types the pane knows, asked in order.
  final List<PreviewAdapter> adapters;

  /// The document kinds this build can render (`make configure markdown=` / `html=` / `asciidoc=`);
  /// a document of another kind shows as its lines in both views.
  final Set<DocKind> renderable;

  /// Draw a PDF's pages (a Settings choice); off shows a sentence and Open.
  bool renderPdf = false;

  /// At most this many bytes of a file are shown.
  static const limit = previewLimit;

  /// At most this many lines of a file are shown.
  static const maxLines = previewMaxLines;

  /// At most this many files are shown at once.
  static const maxFiles = 20;

  List<PreviewItem> _rendered = const [];
  List<PreviewItem> _text = const [];
  List<String> _paths = const [];
  int _generation = 0;
  bool _disposed = false;

  /// Documents (markdown, HTML) are drawn rendered; false shows their numbered lines. Both lists
  /// are built at load, so flipping this swaps the list and reads nothing.
  bool get rendered => _renderedView;
  bool _renderedView = true;
  set rendered(bool value) {
    if (value == _renderedView) return;
    _renderedView = value;
    notifyListeners();
  }

  /// A document this build can render is shown, so rendered or raw is a choice (the Preview button).
  bool get hasDocument => _hasDocument;
  bool _hasDocument = false;

  /// The flat list the pane draws.
  List<PreviewItem> get items => _renderedView ? _rendered : _text;

  /// The paths the last load showed, as given; a link's way back.
  List<String> get paths => _paths;

  /// The last load followed a link to a file, so each file it showed has a button that opens it.
  bool get followed => _followed;
  bool _followed = false;

  /// Show [paths]: each file, in the order given, one under the other. A path is relative to [root],
  /// or absolute (a followed link outside the repo). A [followed] link's file gets an Open (or Run)
  /// button even when it shows as text. A load that is overtaken by a newer one is dropped.
  Future<void> load(List<String> paths, {bool followed = false}) async {
    if (showStored(paths, followed: followed)) return;
    final generation = ++_generation;
    pending.value = true;
    final shown = paths.take(maxFiles).toList();
    final files = <List<PreviewItem>>[];
    for (final path in shown) {
      files.add(await _of(path));
      if (generation != _generation || _disposed) return;
    }
    _show(paths, files, followed);
  }

  /// Show [paths] now, if every file is stored and unchanged on disk; false reads nothing and
  /// changes nothing. A load still under way is dropped.
  bool showStored(List<String> paths, {bool followed = false}) {
    if (_disposed) return false;
    final files = <List<PreviewItem>>[];
    for (final path in paths.take(maxFiles)) {
      final file = _stored(path);
      if (file == null) return false;
      files.add(file);
    }
    ++_generation;
    _show(paths, files, followed);
    return true;
  }

  /// The shown content stays; a load under way for other files is dropped.
  void keep() {
    ++_generation;
    pending.value = false;
  }

  /// Read [paths] into the store, one at a time, so a step onto one of them draws at once. A newer
  /// call drops what is left of an older one. Folders and PDFs are left out (a PDF's pages are
  /// drawn, not read).
  Future<void> prefetch(List<String> paths) async {
    if (stamp == null) return;
    final generation = ++_prefetching;
    for (final path in paths) {
      if (generation != _prefetching || _disposed) return;
      if (path.endsWith('/') || path.toLowerCase().endsWith('.pdf') || _stored(path) != null) continue;
      await _of(path);
    }
  }

  int _prefetching = 0;

  /// The stored items of [relative], if its stamp has not moved since.
  List<PreviewItem>? _stored(String relative) {
    if (relative.endsWith('/')) return const [PreviewNote('folder')];
    final stampOf = stamp;
    if (stampOf == null) return null;
    final path = _absolute(relative);
    final hit = _store[path];
    if (hit == null || hit.pdf != renderPdf) return null;
    return hit.stamp == stampOf(path) ? hit.items : null;
  }

  void _show(List<String> paths, List<List<PreviewItem>> files, bool followed) {    final items = <PreviewItem>[];
    for (final (i, file) in files.indexed) {
      final path = paths[i];
      items
        ..add(PreviewHeader(path))
        ..addAll(followed ? _openable(_absolute(path), file) : file);
    }
    if (paths.length > maxFiles) {
      items.add(PreviewNote('${paths.length - maxFiles} more highlighted files are not shown'));
    }
    _paths = List.unmodifiable(paths);
    _followed = followed;
    bool drawn(PreviewItem item) => item is PreviewDocument && renderable.contains(item.kind);
    _rendered = [
      for (final item in items)
        if (drawn(item)) ...[
          item,
          if ((item as PreviewDocument).cut) const PreviewNote('the rest of the file is not shown'),
        ] else if (item is PreviewDocument) ...item.lines else item,
    ];
    _text = [
      for (final item in items)
        if (item is PreviewDocument) ...item.lines else item,
    ];
    _hasDocument = items.any(drawn);
    pending.value = false;
    notifyListeners();
  }

  String _absolute(String path) => isAbsolute(path) ? path : '${root()}/$path';

  /// [items] with the button in front, unless they have one or are only a note (nothing to open).
  List<PreviewItem> _openable(String path, List<PreviewItem> items) {
    if (items.any((i) => i is PreviewLaunch) || items.every((i) => i is PreviewNote)) return items;
    return [PreviewLaunch(path, 'linked file', program: isProgramName(path)), ...items];
  }

  Future<List<PreviewItem>> _of(String relative) async {
    if (relative.endsWith('/')) return const [PreviewNote('folder')];
    final path = _absolute(relative);
    final stampOf = stamp;
    if (stampOf == null) return (await _readItems(path)).items;
    // Stamped before the read: a write during it makes the next look miss, never show it stale.
    final before = stampOf(path);
    final pdf = renderPdf;
    final (:items, :bytes) = await _readItems(path);
    if (_disposed) return items;
    _storedBytes -= _store.remove(path)?.bytes ?? 0;
    _store[path] = (stamp: before, pdf: pdf, bytes: bytes, items: items);
    _storedBytes += bytes;
    while (_store.length > cached || (_storedBytes > cachedBytes && _store.length > 1)) {
      _storedBytes -= _store.remove(_store.keys.first)!.bytes;
    }
    return items;
  }

  /// How many files the store holds and how many bytes they read; for tests.
  @visibleForTesting
  ({int files, int bytes}) get debugStored => (files: _store.length, bytes: _storedBytes);

  Future<({List<PreviewItem> items, int bytes})> _readItems(String path) async {
    try {
      final bytes = await _read(path, limit + 1);
      if (bytes.isEmpty) return (items: const <PreviewItem>[PreviewNote('empty file')], bytes: 0);
      final source = PreviewSource(path: path, bytes: bytes, readSize: () => _size(path), renderPdf: renderPdf);
      final items = await adapters.firstWhere((adapter) => adapter.accepts(source)).render(source);
      return (items: items, bytes: bytes.length);
    } on PathNotFoundException {
      return (items: const <PreviewItem>[PreviewNote('not on disk')], bytes: 0);
    } on FileSystemException catch (error) {
      return (items: <PreviewItem>[PreviewNote('cannot be read: ${error.osError?.message ?? error.message}')], bytes: 0);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    pending.dispose();
    super.dispose();
  }
}
