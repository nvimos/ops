// Pictures of a rendered document are read without a click, so a picture on a network share would sign
// the user in to that machine just by previewing the file (finding S4). No share is touched here: every
// File of a share path is a trap that only records it, and the host is in the reserved .invalid domain.
// Shares and drive letters are Windows only: a `//host/share` path signs in to that machine there and
// is a plain local path on macOS and Linux, which mount shares as folders (TASK-245). Web pictures are
// not requested anywhere.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/preview.dart';
import 'package:nvimos_poc/ui/preview_pane.dart';
import 'package:nvimos_poc/ui/theme.dart';

const _host = 'nvimos-test.invalid';

/// The tests of shares and drive letters run on Windows only (see the top).
final _offWindows = !Platform.isWindows;

/// A File that must never be read: every use of it fails, and its path is on record.
class _Trap implements File {
  _Trap(this.path);

  @override
  final String path;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw FileSystemException('a network share was read', path);
}

/// Records every File made of a share or web path.
base class _Shares extends IOOverrides {
  final seen = <String>[];

  @override
  File createFile(String path) {
    final slashed = path.replaceAll(r'\', '/');
    if (!slashed.startsWith('//') && !path.contains('$_host\\share')) return super.createFile(path);
    seen.add(path);
    return _Trap(path);
  }
}

void main() {
  /// Preview [name] holding [text]; returns the share paths that got a File, and the network requests.
  Future<List<String>> preview(WidgetTester t, String name, String text) async {
    final shares = _Shares();
    final requests = <String>[];
    final state = PreviewState(root: () => 'C:/repo', read: (path, limit) async => utf8.encode(text));
    addTearDown(state.dispose);
    IOOverrides.global = shares;
    debugNetworkImageHttpClientProvider = () {
      requests.add('http');
      return HttpClient();
    };
    try {
      await t.pumpWidget(
        MaterialApp(theme: buildTheme(), home: Scaffold(body: PreviewPane(state: state, onLink: (_, _) {}))),
      );
      await state.load([name]);
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
    } finally {
      IOOverrides.global = null;
      debugNetworkImageHttpClientProvider = null;
    }
    t.takeException();
    return [...shares.seen, ...requests];
  }

  /// The files the drawn pictures would read, with forward slashes.
  List<String> drawn(WidgetTester t) => [
    for (final image in t.widgetList<Image>(find.byType(Image)))
      if (image.image case FileImage(:final file)) file.path.replaceAll(r'\', '/'),
  ];

  testWidgets('markdown: pictures of this machine are still drawn', skip: _offWindows, (t) async {
    const text = '![a](a%20b.png)\n\n![b](file:///C:/nvimos-nowhere/b.png)\n\n![c](https://$_host/c.png)\n';
    expect(await preview(t, 'README.md', text), isEmpty);
    expect(drawn(t), ['C:/repo/a b.png', 'C:/nvimos-nowhere/b.png']);
    expect(find.textContaining('c (not shown: a web picture is not fetched)', findRichText: true), findsOneWidget);
  });

  testWidgets('HTML: pictures of this machine and in the page are still drawn', skip: _offWindows, (t) async {
    const page = '<img src="a%20b.png"><img src="file:///C:/nvimos-nowhere/b.png">'
        '<img src="data:image/png;base64,iVBORw0KGgo=">';
    expect(await preview(t, 'page.html', page), isEmpty);
    expect(drawn(t), ['C:/repo/a b.png', 'C:/nvimos-nowhere/b.png']);
    expect(t.widgetList<Image>(find.byType(Image)).where((i) => i.image is MemoryImage), hasLength(1));
    expect(find.textContaining('not shown', findRichText: true), findsNothing);
  });

  const sources = {
    'a file URL with a host': 'file://$_host/share/a.png',
    'a file URL with the share in its path': 'file:////$_host/share/a.png',
    'a protocol-relative address': '//$_host/share/a.png',
  };

  for (final MapEntry(key: what, value: src) in sources.entries) {
    testWidgets('markdown: $what is not read', skip: _offWindows, (t) async {
      expect(await preview(t, 'README.md', '![a picture]($src)\n'), isEmpty);
      expect(find.textContaining('network share', findRichText: true), findsOneWidget, reason: 'says why');
      expect(find.textContaining('a picture', findRichText: true), findsOneWidget, reason: 'keeps the alt text');
    });

    testWidgets('HTML: $what is not read', skip: _offWindows, (t) async {
      expect(await preview(t, 'page.html', '<p>x</p><img src="$src" alt="a picture">'), isEmpty);
      expect(find.textContaining('network share', findRichText: true), findsOneWidget, reason: 'says why');
      expect(find.textContaining('a picture', findRichText: true), findsOneWidget, reason: 'keeps the alt text');
    });
  }

  testWidgets('HTML: a backslash share, inline pictures and CSS backgrounds are not read', skip: _offWindows,
      (t) async {
    final page = [
      '<p>before <img src="\\\\$_host\\share\\a.png"> after</p>',
      '<div style="background-image: url(file://$_host/share/b.png)">one</div>',
      '<div style="background: url(\'//$_host/share/c.png\')">two</div>',
      '<table style="background-image: url(file:////$_host/share/d.png)"><tr><td>three</td></tr></table>',
      '<a href="x.html"><img src="file://$_host/share/e.png"></a>',
      '<ul style="list-style-image: url(file://$_host/share/f.png)"><li>four</li></ul>',
    ].join('\n');
    expect(await preview(t, 'page.html', page), isEmpty);
    expect(find.textContaining('three', findRichText: true), findsOneWidget);
  });

  testWidgets('HTML: web pictures and backgrounds are not requested', (t) async {
    const page = '<img src="https://$_host/a.png" alt="web one">'
        '<div style="background-image: url(https://$_host/b.png)">two</div>'
        '<img src="ftp://$_host/c.png" alt="ftp one">';
    expect(await preview(t, 'page.html', page), isEmpty);
    expect(find.textContaining('web one', findRichText: true), findsOneWidget);
    expect(find.textContaining('ftp one', findRichText: true), findsOneWidget);
  });

  testWidgets('AsciiDoc: a share picture is not read', skip: _offWindows, (t) async {
    expect(await preview(t, 'doc.adoc', 'image::file://$_host/share/a.png[a picture]\n'), isEmpty);
    expect(find.textContaining('network share', findRichText: true), findsOneWidget);
  });
}
