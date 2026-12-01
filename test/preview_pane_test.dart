import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/preview.dart';
import 'package:nvimos_poc/state/preview_links.dart';
import 'package:ops_asciidoc/ops_asciidoc.dart' show asciidocBuiltIn;
import 'package:ops_html/ops_html.dart' show htmlBuiltIn;
import 'package:ops_markdown/ops_markdown.dart' show markdownBuiltIn;
import 'package:nvimos_poc/ui/preview_pane.dart';
import 'package:nvimos_poc/ui/theme.dart';
import 'support/tooltip_semantics.dart';

void main() {
  testWidgets('a text file previews as numbered lines, a binary one says so and can be opened', (t) async {
    final files = {
      'a.txt': Uint8List.fromList(utf8.encode('alpha\nbeta\n')),
      'a.bin': Uint8List.fromList([1, 2, 0, 3]),
    };
    final state = PreviewState(root: () => 'C:/repo', read: (path, limit) async => files[path.substring('C:/repo/'.length)]!);
    addTearDown(state.dispose);
    String? launched;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: PreviewPane(state: state, onLaunch: (file, {program = false}) => launched = file)),
      ),
    );
    expect(find.text('Nothing highlighted.'), findsOneWidget);

    await state.load(['a.txt']);
    await t.pump();
    expect(find.text('a.txt'), findsOneWidget);
    expect(find.text('alpha'), findsOneWidget);
    expect(find.text('beta'), findsOneWidget);

    await state.load(['a.bin']);
    await t.pump();
    expect(find.text('alpha'), findsNothing);
    expect(find.text('binary file, 4 bytes'), findsOneWidget);
    expect(find.byTooltip('Open with the default app:\nC:/repo/a.bin'), findsOneWidget, reason: 'names the file');
    await t.tap(find.text('Open'));
    expect(launched, 'C:/repo/a.bin');
    await expectTooltipsInSemantics(t);
  });

  testWidgets('the Preview button opens the preview, then flips a document between rendered and raw', (t) async {
    final files = {'README.md': '# Title\n', 'a.txt': 'alpha\n'};
    final state = PreviewState(
      root: () => 'C:/repo',
      renderable: const {DocKind.markdown},
      read: (path, limit) async => Uint8List.fromList(utf8.encode(files[path.substring('C:/repo/'.length)]!)),
    );
    addTearDown(state.dispose);
    var shown = false;
    Widget host() => MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, rebuild) => PreviewButton(
            state: shown ? state : null,
            onShow: () => rebuild(() => shown = true),
            onRender: (v) => state.rendered = v,
          ),
        ),
      ),
    );
    await t.pumpWidget(host());
    await state.load(['README.md']);

    await t.tap(find.text('Preview'));
    await t.pump();
    expect(shown, isTrue);
    expect(state.rendered, isTrue, reason: 'the first click only shows the preview');

    await t.tap(find.text('Preview rendered'));
    await t.pump();
    expect(state.rendered, isFalse);
    await t.tap(find.text('Preview raw'));
    await t.pump();
    expect(state.rendered, isTrue);
    await expectTooltipsInSemantics(t);

    await state.load(['a.txt']);
    await t.pump();
    await t.tap(find.text('Preview'));
    await t.pump();
    expect(state.rendered, isTrue, reason: 'nothing to flip without a document');
  });

  testWidgets('markdown is rendered or raw, a link shows its target and is followed with the pointer', (
    t,
  ) async {
    final files = {
      'README.md': Uint8List.fromList(utf8.encode('# Title\n\n[the plan](PLAN.md) and [docs](https://example.com/x)\n')),
    };
    final state = PreviewState(root: () => 'C:/repo', read: (path, limit) async => files[path.substring('C:/repo/'.length)]!);
    addTearDown(state.dispose);
    final links = <(String, String)>[];
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: PreviewPane(state: state, onLink: (href, from) => links.add((href, from)))),
      ),
    );
    await state.load(['README.md']);
    await t.pump();
    expect(state.hasDocument, isTrue);
    expect(find.text('Title', findRichText: true), findsOneWidget, reason: 'the heading, without its #');
    expect(find.byTooltip('PLAN.md'), findsOneWidget, reason: 'local link tip is the resolved path');
    expect(find.byTooltip('https://example.com/x'), findsOneWidget, reason: 'web link tip is the URL');

    final link = find.text('the plan');
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: t.getCenter(link));
    await t.pump();
    expect(RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1), SystemMouseCursors.click);
    await t.tap(link);
    expect(links, [('PLAN.md', 'C:/repo/README.md')]);


    state.rendered = false;
    await t.pump();
    expect(find.text('# Title'), findsOneWidget, reason: 'the source line');
  }, skip: !markdownBuiltIn);

  testWidgets('HTML is drawn without its tags or scripts; a link comes resolved against the page folder', (t) async {
    const page = '<h1>Welcome</h1><script>alert(1)</script><p><a href="sub/next.html#x">next</a></p>';
    final state = PreviewState(root: () => 'C:/repo', read: (path, limit) async => Uint8List.fromList(utf8.encode(page)));
    addTearDown(state.dispose);
    final links = <(String, String)>[];
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: PreviewPane(state: state, onLink: (href, from) => links.add((href, from)))),
      ),
    );
    await state.load(['docs/index.html']);
    await t.pump();
    expect(state.hasDocument, isTrue);
    expect(find.text('Welcome', findRichText: true), findsOneWidget);
    expect(find.textContaining('alert', findRichText: true), findsNothing, reason: 'no script text');
    final open = find.byTooltip('Open with the default app:\nC:/repo/docs/index.html');
    expect(open, findsOneWidget, reason: 'Open shows the real page');

    await t.tapOnText(find.textRange.ofSubstring('next'));
    await t.pump();
    expect(links.single.$2, 'C:/repo/docs/index.html');
    expect(Uri.parse(links.single.$1).removeFragment().toFilePath(windows: true), r'C:\repo\docs\sub\next.html');
    await expectTooltipsInSemantics(t);
  }, skip: !htmlBuiltIn);

  testWidgets('AsciiDoc is converted and drawn; a cross reference to another file is followed, one in the file is not', (
    t,
  ) async {
    const source = '= Guide\n\nSee <<next.adoc,Next>> and <<part,Jump>>.\n\n[[part]]\n== Part\n\n* one\n* two\n';
    final state = PreviewState(
      root: () => 'C:/repo',
      read: (path, limit) async => Uint8List.fromList(utf8.encode(source)),
    );
    addTearDown(state.dispose);
    final links = <(String, String)>[];
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: PreviewPane(state: state, onLink: (href, from) => links.add((href, from)))),
      ),
    );
    await state.load(['docs/guide.adoc']);
    await t.pump();
    expect(state.hasDocument, isTrue);
    expect(find.text('Guide', findRichText: true), findsOneWidget, reason: 'the heading, without its =');
    expect(find.text('Part', findRichText: true), findsOneWidget, reason: 'the section, without its ==');
    expect(find.text('one', findRichText: true), findsOneWidget);
    expect(find.text('two', findRichText: true), findsOneWidget);

    await t.tapOnText(find.textRange.ofSubstring('Next'));
    await t.pump();
    expect(links, hasLength(1));
    expect(links.single.$2, 'C:/repo/docs/guide.adoc');
    expect(
      (resolveLink(links.single.$1, from: links.single.$2, root: 'C:/repo') as DocumentLink).path,
      'docs/next.adoc',
      reason: 'the cross reference, resolved against the document folder',
    );

    await t.tapOnText(find.textRange.ofSubstring('Jump'));
    await t.pump();
    expect(links, hasLength(1), reason: 'an anchor in this file has nothing to open');


    state.rendered = false;
    await t.pump();
    expect(find.text('= Guide'), findsOneWidget, reason: 'the source line');
  }, skip: !asciidocBuiltIn);
}
