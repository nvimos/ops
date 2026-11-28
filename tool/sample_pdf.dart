import 'dart:convert';
import 'dart:io';

/// Writes `test/fixtures/sample.pdf`, the sample of the PDF render check
/// (`integration_test/pdf_preview_test.dart`, OpenSpec change `ops-pdf-preview`):
/// `C:/tools/flutter/bin/dart.bat run tool/sample_pdf.dart`.
///
/// Three pages, each its own size and colour with its number in big type, so later page features
/// (a page count, paging, thumbnails) have something to tell apart:
/// - 1: A4 portrait (595 x 842 pt), red
/// - 2: A4 landscape (842 x 595 pt), green
/// - 3: A5 portrait (420 x 595 pt), blue
///
/// The colour fills the page but a 40 pt white margin, so the page's centre pixel tells which page
/// was drawn. Plain PDF 1.4, one Helvetica font, no compression: about 1.2 KB.
void main() {
  final out = File('test/fixtures/sample.pdf');
  out.writeAsBytesSync(samplePdf());
  stdout.writeln('wrote ${out.path} (${out.lengthSync()} bytes)');
}

const pages = [
  (w: 595, h: 842, rgb: '1 0 0'),
  (w: 842, h: 595, rgb: '0 0.6 0'),
  (w: 420, h: 595, rgb: '0 0 1'),
];

List<int> samplePdf() {
  // Objects: 1 catalog, 2 pages, 3 font, then per page a page object and its content stream.
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [${[for (var i = 0; i < pages.length; i++) '${4 + 2 * i} 0 R'].join(' ')}] '
        '/Count ${pages.length} >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  for (var i = 0; i < pages.length; i++) {
    final p = pages[i];
    final content = '${p.rgb} rg 40 40 ${p.w - 80} ${p.h - 80} re f\n'
        '1 1 1 rg BT /F1 160 Tf 70 70 Td (${i + 1}) Tj ET\n';
    objects
      ..add('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${p.w} ${p.h}] '
          '/Resources << /Font << /F1 3 0 R >> >> /Contents ${5 + 2 * i} 0 R >>')
      ..add('<< /Length ${content.length} >>\nstream\n${content}endstream');
  }
  final pdf = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(pdf.length);
    pdf.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
  }
  final xref = pdf.length;
  pdf
    ..write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n')
    ..writeAll([for (final o in offsets) '${o.toString().padLeft(10, '0')} 00000 n \n'])
    ..write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return ascii.encode(pdf.toString());
}
