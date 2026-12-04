/// What a link in a repository document may reach (OpenSpec change `ops-security-posture`, S4).
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/local/file_manager.dart';
import 'package:nvimos_poc/state/preview.dart';
import 'package:nvimos_poc/state/preview_adapters.dart' show isProgramName;
import 'package:nvimos_poc/state/preview_links.dart';
import 'package:nvimos_poc/ui/link_dialog.dart';
import 'package:nvimos_poc/ui/theme.dart';

import 'support/fake_system.dart';
import 'support/temp_dirs.dart';
import 'support/tooltip_semantics.dart';

/// Hrefs that never reach a shell: shown as text.
const refused = [
  'ms-msdt:/id PCWDiagnostic',
  'search-ms:query=x&crumb=location:\\\\server\\share',
  'smb://server/share/file',
  'javascript:alert(1)',
  'JavaScript:alert(1)',
  'data:text/html;base64,PHNjcmlwdD4=',
  'vscode://file/C:/x',
  'C:relative.txt',
  'file://server/share',
  'file://server/share/doc.md',
  'file:////server/share/x.exe',
  'file:///%5C%5Cserver%5Cshare%5Cx.exe',
  r'\\server\share',
  r'\\server\share\doc.md',
  '//server/share/x.txt',
  r'\/server/share/x.txt',
  '%5C%5Cserver%5Cshare',
  '%2F%2Fserver%2Fshare',
  r'\\?\C:\Windows\notepad.exe',
  'https://example.com/a\nb',
  'doc\x00.md',
  'a%0Ab.txt',
  'file:///C:/a%0D.txt',
  'http:',
  r'http:C:\Windows\notepad.exe',
  'https:///nohost',
  'mailto:',
  'docs/file.txt%3Astream',
  'bad%FF.txt',
];

void main() {
  const root = 'C:/repo';
  const from = 'C:/repo/docs/guide.md';
  PreviewLink? link(String href, {String from = from}) => resolveLink(href, from: from, root: root);

  test('only http, https and mailto are for the system', () {
    for (final href in ['http://example.com', 'HTTPS://example.com/a?b=1&c=2#d', 'mailto:someone@example.com']) {
      expect(classifyLink(href), isA<OpenWeb>(), reason: href);
    }
    expect((classifyLink('https://example.com/a "b"') as OpenWeb).url, 'https://example.com/a%20%22b%22');
  });

  test('every other scheme, a share and control characters are text, with the link as written', () {
    for (final href in refused) {
      expect(classifyLink(href), isA<Refused>(), reason: href);
      final followed = link(href);
      expect(followed, isA<TextLink>(), reason: href);
      expect((followed as TextLink).text, href.trim(), reason: href);
    }
  });

  test('local paths stay in the preview: a drive path, a walk up, a fragment', () {
    expect((classifyLink(r'C:\Tools\a b.exe') as LocalTarget).path, 'C:/Tools/a b.exe');
    expect((link(r'C:\Tools\a b.exe') as FileLink).path, 'C:/Tools/a b.exe');
    expect((classifyLink(r'..\..\x\run.cmd') as LocalTarget).path, '../../x/run.cmd');
    expect((link(r'..\..\x\run.cmd') as FileLink).path, 'C:/x/run.cmd');
    expect((link('file:///C:/Tools/x.bat') as FileLink).path, 'C:/Tools/x.bat');
    expect((link('file://localhost/C:/Tools/x.bat') as FileLink).path, 'C:/Tools/x.bat');
    expect((link('other.md#part') as DocumentLink).path, 'docs/other.md');
    expect(link('#part'), isNull);
    expect(link(''), isNull);
    expect(link('../../../../x.txt'), isA<TextLink>(), reason: 'above the drive');
  });

  test('a document on a share links within that share, and to no other', () {
    const shared = '//host/share/docs/guide.md';
    expect((link('other.md', from: shared) as DocumentLink).path, '//host/share/docs/other.md');
    expect((link('../a.txt', from: shared) as FileLink).path, '//host/share/a.txt');
    expect((link('file://host/share/b.txt', from: shared) as FileLink).path, '//host/share/b.txt');
    expect(link('file://other/share/b.txt', from: shared), isA<TextLink>());
    expect(link(r'\\host\private\b.txt', from: shared), isA<TextLink>());
    expect(link(r'\\host\share\..\private\b.txt', from: shared), isA<TextLink>());
    expect(link('../../private/b.txt', from: shared), isA<TextLink>());
  });

  test('the file manager hands the system a web address and nothing else', () async {
    final shell = FakeLauncher();
    final files = FileManager(shell: shell);
    for (final href in [...refused, r'C:\Windows\notepad.exe', 'notepad.exe', 'file:///C:/x.exe', '#a', '']) {
      await expectLater(files.openUrl(href), throwsA(isA<FileManagerException>()), reason: href);
    }
    expect(shell.calls, isEmpty);
    await files.openUrl('https://example.com/a b');
    final (what, target, _, _) = shell.calls.single;
    expect((what, target), ('url', 'https://example.com/a%20b'));
  });

  test('hidden and reordering characters are written out', () {
    expect(visibleText('a\nb\u202Ec'), 'a<U+000A>b<U+202E>c');
  });

  test('a followed link gives its file a button, Run for one Windows would execute', () async {
    final root = onHost('C:/repo', '/repo');
    final outside = onHost('C:/x/a.txt', '/x/a.txt');
    final state = PreviewState(root: () => root, read: (path, limit) async => Uint8List.fromList(utf8.encode('x')));
    addTearDown(state.dispose);
    List<(String, bool)> buttons() => [for (final i in state.items.whereType<PreviewLaunch>()) (i.path, i.program)];

    await state.load(['a.txt']);
    expect(buttons(), isEmpty, reason: 'a highlighted file needs no button');
    await state.load([outside], followed: true);
    expect(buttons(), [(outside, false)]);
    await state.load(['go.CMD'], followed: true);
    expect(buttons(), [('$root/go.CMD', true)]);
    expect(state.followed, isTrue);
    for (final name in ['a.exe', 'a.vbs', 'a.js', 'a.lnk', 'a.scr', 'a.hta', 'a.bat. ']) {
      expect(isProgramName(name), isTrue, reason: name);
    }
    expect(isProgramName('exe'), isFalse);
    expect(isProgramName('a.txt'), isFalse);
  });

  testWidgets('a link that is not opened shows as text, with Copy', (t) async {
    final copied = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showRefusedLink(context, link('ms-msdt:/id x') as TextLink),
            child: const Text('follow'),
          ),
        ),
      ),
    );
    await t.tap(find.text('follow'));
    await t.pumpAndSettle();
    expect(find.text('Link not opened'), findsOneWidget);
    expect(find.text('ms-msdt: links are not opened.'), findsOneWidget);
    expect(find.text('ms-msdt:/id x'), findsOneWidget);
    await expectTooltipsInSemantics(t);
    await t.tap(find.text('Copy'));
    await t.pumpAndSettle();
    expect(copied, ['ms-msdt:/id x']);
    expect(find.text('Link not opened'), findsNothing);
  });
}
