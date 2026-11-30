import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/preview_items.dart';
import 'package:nvimos_poc/state/preview_adapters.dart';
import 'package:nvimos_poc/state/preview_links.dart';
import 'package:ops_asciidoc/ops_asciidoc.dart' show asciidocBuiltIn, asciidocToHtml;

void main() {
  group('AsciiDoc to HTML', skip: !asciidocBuiltIn, () {
    String html(String source) => asciidocToHtml(source);

    test('sections become headings, an anchor above one gives it an id', () {
      expect(html('= Title'), '<h1>Title</h1>');
      expect(html('====== Deep'), '<h6>Deep</h6>');
      expect(html('[[part]]\n== Part'), '<h2 id="part">Part</h2>');
      expect(html('[#intro]\n= Intro'), '<h1 id="intro">Intro</h1>');
      expect(html('== *Bold* title'), '<h2><strong>Bold</strong> title</h2>');
    });

    test('a paragraph joins its lines with a space; a line ending in + breaks hard', () {
      expect(html('one\ntwo'), '<p>one two</p>');
      expect(html('one +\ntwo'), '<p>one<br>two</p>');
      expect(html('text\n\n* item'), '<p>text</p><ul><li>item</li></ul>', reason: 'a list starts a block');
    });

    test('comments, attribute entries and attribute lines of other blocks are not text', () {
      expect(html('// a note\nbody'), '<p>body</p>');
      expect(html(':toc:\nbody'), '<p>body</p>');
      expect(html("'''"), '<hr>');
    });

    test('lists nest by marker, and unordered and ordered runs stay apart', () {
      expect(html('* one\n* two'), '<ul><li>one</li><li>two</li></ul>');
      expect(html('* one\n** two\n* three'), '<ul><li>one<ul><li>two</li></ul></li><li>three</li></ul>');
      expect(html('. first\n. second'), '<ol><li>first</li><li>second</li></ol>');
      expect(html('1. first\n2. second'), '<ol><li>first</li><li>second</li></ol>');
      expect(html('* a\n. b'), '<ul><li>a</li></ul><ol><li>b</li></ol>');
      expect(html('. one\n.. two'), '<ol><li>one<ol><li>two</li></ol></li></ol>');
    });

    test('a source block keeps its text, escapes it, and names its language', () {
      expect(
        html('[source,python]\n----\ndef f():\n    return a < b\n----'),
        '<pre><code class="language-python">def f():\n    return a &lt; b</code></pre>',
      );
      expect(html('....\nplain <text>\n....'), '<pre><code>plain &lt;text&gt;</code></pre>', reason: 'literal');
      expect(html('++++\n<b>raw</b>\n++++'), '<pre><code>&lt;b&gt;raw&lt;/b&gt;</code></pre>', reason: 'pass');
    });

    test('admonitions read as a paragraph or as a block', () {
      expect(
        html('NOTE: Check this.'),
        '<div class="admonition"><p><strong>Note:</strong></p><p>Check this.</p></div>',
      );
      expect(
        html('[IMPORTANT]\n====\nBack up first.\n===='),
        '<div class="admonition"><p><strong>Important:</strong></p><p>Back up first.</p></div>',
      );
    });

    test('quote, example, sidebar and open blocks hold their own HTML', () {
      expect(html('____\nQuoted.\n____'), '<blockquote><p>Quoted.</p></blockquote>');
      expect(html('====\nExample.\n===='), '<div class="example"><p>Example.</p></div>');
      expect(html('****\nAside.\n****'), '<div class="sidebar"><p>Aside.</p></div>');
      expect(html('--\nText.\n--'), '<div><p>Text.</p></div>');
    });

    test('a table reads its rows, and takes a header row when asked for one', () {
      expect(
        html('|===\n|Name |Year\n|Ann |1999\n|==='),
        '<table><tbody><tr><td>Name</td><td>Year</td></tr><tr><td>Ann</td><td>1999</td></tr></tbody></table>',
      );
      expect(
        html('[cols="1,1",options="header"]\n|===\n|Name |Year\n|Ann |1999\n|==='),
        '<table><thead><tr><th>Name</th><th>Year</th></tr></thead><tbody>'
            '<tr><td>Ann</td><td>1999</td></tr></tbody></table>',
      );
    });

    test('a picture is a picture, and include:: says it was not followed', () {
      expect(html('image::pic.png[Alt text]'), '<p><img src="pic.png" alt="Alt text"></p>');
      expect(
        html('include::other.adoc[]'),
        '<p><em>include::other.adoc[] is not followed by the preview</em></p>',
      );
    });

    test('the inline marks are bold, italic and mono, each read again inside the others', () {
      expect(html('*bold* _italic_ `mono`'), '<p><strong>bold</strong> <em>italic</em> <code>mono</code></p>');
      expect(html('**bold** __italic__'), '<p><strong>bold</strong> <em>italic</em></p>');
      expect(html('`a < b`'), '<p><code>a &lt; b</code></p>');
      expect(html('*a `b` c*'), '<p><strong>a <code>b</code> c</strong></p>');
      expect(html('a ** b'), '<p>a ** b</p>', reason: 'an empty span is no mark');
    });

    test('links keep their target as an href: the macros, the cross reference and a bare address', () {
      expect(html('link:https://example.com[the site]'), '<p><a href="https://example.com">the site</a></p>');
      expect(html('xref:guide.adoc#part[the guide]'), '<p><a href="guide.adoc#part">the guide</a></p>');
      expect(html('<<guide.adoc,next>>'), '<p><a href="guide.adoc">next</a></p>');
      expect(
        html('see https://example.com/docs.'),
        '<p>see <a href="https://example.com/docs">https://example.com/docs</a>.</p>',
        reason: 'the full stop stays text',
      );
      expect(html('https://x.test[a]'), '<p><a href="https://x.test">a</a></p>');
      expect(html('mailto:a@b.no[mail me]'), '<p><a href="mailto:a@b.no">mail me</a></p>');
    });

    test('a link that stays in the same file is its words only', () {
      expect(html('<<part,Part>>'), '<p>Part</p>');
      expect(html('xref:#part[Part]'), '<p>Part</p>');
      expect(html('xref:other.adoc[]'), '<p><a href="other.adoc">other.adoc</a></p>', reason: 'target as words');
    });

    test('text and attribute values are escaped', () {
      expect(html('a & b < c'), '<p>a &amp; b &lt; c</p>');
      expect(html('image::a"b.png[x]'), '<p><img src="a&quot;b.png" alt="x"></p>');
    });

    test('a line break of either kind makes the same blocks', () {
      expect(html('= One\r\n\r\nBody\r\n'), '<h1>One</h1><p>Body</p>');
      expect(html('= One\r\rBody\r'), '<h1>One</h1><p>Body</p>');
    });

    test('a line this converter does not know is a paragraph', () {
      expect(html('just words'), '<p>just words</p>');
      expect(html('|not a table line'), '<p>|not a table line</p>');
    });
  });

  group('AsciiDoc in the preview', () {
    test('.adoc and .asciidoc are documents', () {
      expect(DocumentAdapter.kindOf('docs/guide.adoc'), DocKind.asciidoc);
      expect(DocumentAdapter.kindOf('docs/GUIDE.ASCIIDOC'), DocKind.asciidoc);
      expect(DocumentAdapter.kindOf('docs/guide.md'), DocKind.markdown, reason: 'the others are untouched');
      expect(DocumentAdapter.kindOf('docs/guide.txt'), isNull);
    });

    test('an xref resolves like any other document link', () {
      const root = 'C:/repo';
      const from = 'C:/repo/docs/guide.adoc';
      expect((resolveLink('other.adoc#part', from: from, root: root) as DocumentLink).path, 'docs/other.adoc');
      expect((resolveLink('../README.adoc', from: from, root: root) as DocumentLink).path, 'README.adoc');
      expect(resolveLink('#part', from: from, root: root), isNull, reason: 'in the same file');
    });
  });
}
