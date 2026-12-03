import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/prefs.dart';

import 'support/temp_dirs.dart';

void main() {
  setUp(() {
    final base = keepForCleanup(Directory.systemTemp.createTempSync('nvimos_scoped_'));
    Prefs.baseOverride = base.path;
    addTearDown(() => Prefs.baseOverride = null);
  });

  test('a repository follows the global value until it has its own; clearing drops the override', () {
    final prefs = Prefs.load();
    expect(prefs.scopedFlag('autoFetch', repo: '/a', fallback: true), isTrue);
    expect(prefs.scopedValue('autoFetch'), isNull);

    prefs.setGlobalValue('autoFetch', false);
    expect(prefs.scopedFlag('autoFetch', repo: '/a', fallback: true), isFalse);
    expect(prefs.scopedFlag('autoFetch', fallback: true), isFalse);

    prefs.setRepoValue('autoFetch', '/a', true);
    expect(prefs.hasRepoValue('autoFetch', '/a'), isTrue);
    expect(prefs.scopedFlag('autoFetch', repo: '/a', fallback: false), isTrue);
    expect(prefs.scopedFlag('autoFetch', repo: '/b', fallback: true), isFalse, reason: 'another repo: global');
    expect(prefs.scopedFlag('autoFetch', fallback: true), isFalse, reason: 'no repo: global');

    prefs.setGlobalValue('autoFetch', true); // a global change leaves the override alone
    expect(prefs.scopedFlag('autoFetch', repo: '/a', fallback: false), isTrue);

    prefs.clearRepoValue('autoFetch', '/a');
    expect(prefs.hasRepoValue('autoFetch', '/a'), isFalse);
    prefs.setGlobalValue('autoFetch', false);
    expect(prefs.scopedFlag('autoFetch', repo: '/a', fallback: true), isFalse, reason: 'back to the global value');
    prefs.clearRepoValue('autoFetch', '/never'); // nothing to drop: no error
  });

  test('text and string lists, saved and read back by a fresh load; keys stay apart', () {
    final prefs = Prefs.load();
    prefs.setGlobalValue('remote', 'origin');
    prefs.setRepoValue('remote', 'C:/work/app', 'upstream');
    prefs.setRepoValue('hidden', 'C:/work/app', ['m1', 'm2']);
    prefs.setGlobalValue('flag', true);

    final again = Prefs.load();
    expect(again.scopedText('remote', repo: 'C:/work/app'), 'upstream');
    expect(again.scopedText('remote', repo: 'C:/work/other'), 'origin');
    expect(again.scopedStrings('hidden', repo: 'C:/work/app'), ['m1', 'm2']);
    expect(again.scopedStrings('hidden', repo: 'C:/work/other'), isNull);
    expect(again.scopedText('flag'), isNull, reason: 'a bool is not text');

    again.clearRepoValue('hidden', 'C:/work/app');
    expect(Prefs.load().scopedStrings('hidden', repo: 'C:/work/app'), isNull);
    expect(Prefs.load().scopedText('remote', repo: 'C:/work/app'), 'upstream', reason: 'other keys stay');
  });
}
