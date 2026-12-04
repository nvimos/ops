// Which pictures a document may load. Pure: the links of the "disk" are a map.
// Shares and drive letters are Windows only: a `//host/share` path signs in to that machine there and
// is a plain local path on macOS and Linux, which mount shares as folders (TASK-245). The schemes are
// refused everywhere.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/picture_sources.dart';

void main() {
  String? check(String source, {String folder = r'C:\repo\docs', Map<String, String> links = const {}}) =>
      pictureRefusal(source, folder: folder, linkTarget: (path) => links[path]);

  test('files of this machine and bytes inside the page are loaded', testOn: 'windows', () {
    for (final source in [
      r'C:\repo\docs\a.png',
      'C:/repo/docs/../img/a b.png',
      'C:/repo/docs//host/share/a.png',
      'file:///C:/repo/docs/a%20b.png',
      r'D:\elsewhere\a.png',
      'data:image/png;base64,AA==',
    ]) {
      expect(check(source), isNull, reason: source);
    }
  });

  test('a network share or device path is refused, however it is written', testOn: 'windows', () {
    for (final source in [
      r'\\host\share\a.png',
      '//host/share/a.png',
      r'/\host\share\a.png',
      r'\\?\UNC\host\share\a.png',
      r'\\.\pipe\x',
      'file://host/share/a.png',
      'FILE://host/share/a.png',
      'file:////host/share/a.png',
      'file://localhost/share/a.png',
    ]) {
      expect(check(source), contains('network share'), reason: source);
    }
  });

  test('web, other schemes and unreadable addresses are refused with their reason', () {
    expect(check('https://example.com/a.png'), 'a web picture is not fetched');
    expect(check('HTTP://example.com/a.png'), 'a web picture is not fetched');
    expect(check('ftp://example.com/a.png'), 'ftp: pictures are not loaded');
    expect(check('smb://host/share/a.png'), 'smb: pictures are not loaded');
    expect(check('asset:x.png'), 'asset: pictures are not loaded');
    expect(check('file:%2F%2Fhost/a.png'), isNotNull);
    expect(check('file:///C:/a%2Fb.png'), 'not a readable file address');
  });

  test('a document on a share may load from that share, and no other', testOn: 'windows', () {
    const folder = r'\\nas\work\repo\docs';
    expect(check(r'\\nas\work\repo\docs\a.png', folder: folder), isNull);
    expect(check('file://nas/work/repo/a.png', folder: folder), isNull);
    expect(check(r'\\nas\other\a.png', folder: folder), contains('network share'));
    expect(check(r'\\nas\work\..\..\evil\share\a.png', folder: folder), isNull, reason: '.. stays on the share');
    expect(check(r'\\evil\work\a.png', folder: folder), contains('network share'));
  });

  test('a link that leads to a share is refused, wherever on the path it is', testOn: 'windows', () {
    for (final target in [r'\\host\share\a.png', r'\??\UNC\host\share\a.png', r'UNC\host\share\a.png']) {
      expect(check(r'C:\repo\docs\a.png', links: {r'C:\repo\docs\a.png': target}), contains('network share'),
          reason: target);
    }
    expect(check(r'C:\repo\docs\img\a.png', links: {r'C:\repo\docs\img': r'\\host\share'}), contains('network share'));
    final chain = {r'C:\repo\docs\one': 'two', r'C:\repo\docs\two': r'\\host\share'};
    expect(check(r'C:\repo\docs\one\a.png', links: chain), contains('network share'));
  });

  test('a link that stays on this machine is loaded; one that loops is not', testOn: 'windows', () {
    final junction = {r'C:\repo\docs\img': r'\??\C:\repo\pictures'};
    expect(check(r'C:\repo\docs\img\a.png', links: junction), isNull);
    final loop = {r'C:\repo\docs\a': 'b', r'C:\repo\docs\b': 'a'};
    expect(check(r'C:\repo\docs\a', links: loop), 'its links do not end');
  });
}
