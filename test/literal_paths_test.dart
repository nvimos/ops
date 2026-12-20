@Tags(['integration'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/local_backend.dart';

import 'support/local_temp_repo.dart';

void main() {
  test('a name with [ ] is that file only, not a pattern', () async {
    final temp = await TempRepo.make();
    for (final name in ['report1.txt', 'report[1].txt']) {
      await temp.write(name, 'one\n');
    }
    await temp.git(['add', '.']);
    await temp.git(['commit', '-q', '-m', 'reports']);
    await temp.write('report1.txt', 'keep me\n');
    await temp.write('report[1].txt', 'drop me\n');
    final backend = await LocalBackend.open(temp.path);
    addTearDown(backend.close);

    final diff = await backend.diffFile('report[1].txt', staged: false);
    expect(diff!.path, 'report[1].txt');
    await backend.stage('report[1].txt');
    var cached = (await temp.git(['diff', '--cached', '--name-only'])).stdout as String;
    expect(cached.trim(), 'report[1].txt');
    await temp.git(['add', 'report1.txt']);
    await backend.unstage('report[1].txt');
    cached = (await temp.git(['diff', '--cached', '--name-only'])).stdout as String;
    expect(cached.trim(), 'report1.txt');
    await temp.git(['reset', '-q']);

    await backend.discard('report[1].txt');
    expect(File('${temp.path}/report[1].txt').readAsStringSync(), 'one\n');
    expect(File('${temp.path}/report1.txt').readAsStringSync(), 'keep me\n');

    await backend.repo.untrack(['report[1].txt']);
    final tracked = (await temp.git(['ls-files'])).stdout as String;
    expect(tracked, contains('report1.txt'));
    expect(tracked, isNot(contains('report[1].txt')));
  });
}
