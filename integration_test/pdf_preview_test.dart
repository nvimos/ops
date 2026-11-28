import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nvimos_poc/state/preview.dart';
import 'package:nvimos_poc/ui/preview_pane.dart';
import 'package:nvimos_poc/ui/theme.dart';
import 'package:ops_pdf/ops_pdf.dart';

/// The PDF render check (`make pdf-check`, the release workflow's `pdf` job; OpenSpec change
/// `ops-pdf-preview`): the Windows app built with PDF on draws the pages of a sample PDF in the
/// preview pane, through pdfrx and the real PDFium. It checks what a unit test can't: the plugin is
/// registered, PDFium loads and renders.
///
/// Only for the PDF build: with the stub (`pdfBuiltIn` false) it fails at once, so it lives outside
/// `test/` and the everyday (PDF off) runs never load it. It doesn't import pdfrx (that resolves
/// only with PDF on, and `make analyze` runs with it off): pdfrx's page widget is found by its name.
///
/// The sample is `test/fixtures/sample.pdf`, written by `tool/sample_pdf.dart`: three pages, each its
/// own size and colour with its number (1: A4 portrait, red; 2: A4 landscape, green; 3: A5 portrait,
/// blue), so the centre pixel tells which page was drawn. The path is relative to the project
/// folder, the app's working folder under `flutter test -d windows`.

const pages = [(w: 595.0, h: 842.0, rgb: (255, 0, 0)), (w: 842.0, h: 595.0, rgb: (0, 153, 0)), (w: 420.0, h: 595.0, rgb: (0, 0, 255))];

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('the PDF build draws the sample\'s pages in the preview', (t) async {
    expect(pdfBuiltIn, isTrue, reason: 'run with PDF on: make configure pdf=on');
    final state = PreviewState(root: () => 'test/fixtures')..renderPdf = true;
    addTearDown(state.dispose);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: PreviewPane(state: state))));
    await state.load(['sample.pdf']);
    await t.pump();
    expect(find.byType(PdfPages), findsOneWidget);

    final views = find.byWidgetPredicate((w) => w.runtimeType.toString() == 'PdfPageView');
    final images = find.descendant(of: views, matching: find.byType(RawImage));
    for (var i = 0; i < 300 && images.evaluate().length < pages.length; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(views, findsNWidgets(pages.length), reason: 'every page of the sample is shown');
    expect(images, findsNWidgets(pages.length), reason: 'PDFium drew every page within 30 s');

    for (var i = 0; i < pages.length; i++) {
      final p = pages[i];
      final size = t.getSize(views.at(i));
      expect(size.height / size.width, closeTo(p.h / p.w, 0.01), reason: 'page ${i + 1} keeps its shape');
      // The first image of a page can be a blank one (seen on a cold first run: the centre was
      // 0, 0, 0); pdfrx swaps in PDFium's render when it is done, so wait up to 10 s for it.
      final image = find.descendant(of: views.at(i), matching: find.byType(RawImage));
      var (r, g, b) = await centre(t.widget<RawImage>(image).image!);
      for (var k = 0; k < 100 && !matches(p.rgb, (r, g, b)); k++) {
        await t.pump(const Duration(milliseconds: 100));
        (r, g, b) = await centre(t.widget<RawImage>(image).image!);
      }
      expect((r, g, b), (near(p.rgb.$1, r), near(p.rgb.$2, g), near(p.rgb.$3, b)), reason: 'page ${i + 1} is its colour');
    }
    await t.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(minutes: 2)));
}

/// The colour of an image's centre pixel.
Future<(int, int, int)> centre(ui.Image image) async {
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final at = ((image.height ~/ 2) * image.width + image.width ~/ 2) * 4;
  return (bytes.getUint8(at), bytes.getUint8(at + 1), bytes.getUint8(at + 2));
}

/// Every channel of [actual] is [near] the one of [want].
bool matches((int, int, int) want, (int, int, int) actual) =>
    near(want.$1, actual.$1) == actual.$1 && near(want.$2, actual.$2) == actual.$2 && near(want.$3, actual.$3) == actual.$3;

/// [actual] when it is within 40 of [want] (antialiasing, colour management), else [want], so a
/// mismatch prints both colours.
int near(int want, int actual) => (actual - want).abs() <= 40 ? actual : want;
