import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/safe_write.dart';

import 'support/temp_dirs.dart';

Future<Directory> makeTemp() async => keepForCleanup(await Directory.systemTemp.createTemp('nvimos_safe_write_'));

/// A target whose rename always fails (it is a folder), while the in-place write goes to [file].
class _WriteThrough implements File {
  _WriteThrough(this.path, this.file);

  @override
  final String path;
  final File file;

  @override
  Future<File> writeAsString(String contents, {FileMode mode = FileMode.write, Encoding encoding = utf8, bool flush = false}) async {
    await file.writeAsString(contents, mode: mode, encoding: encoding, flush: flush);
    return this;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDownAll(removeTempDirs);

  test('oneAtATime queues one file under different separators and casing', () async {
    final dir = await makeTemp();
    final file = File('${dir.path}/tasks.md');
    await file.writeAsString('old');
    final real = file.path;
    final alias = real.replaceAll('/', r'\').toUpperCase();

    final order = <String>[];
    await Future.wait([
      oneAtATime(real, () async {
        order.add('first start');
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await file.writeAsString('first');
        order.add('first end');
      }),
      oneAtATime(alias, () async {
        order.add('second start');
        await file.writeAsString('second');
        order.add('second end');
      }),
    ]);

    expect(order, ['first start', 'first end', 'second start', 'second end']);
    expect(await file.readAsString(), 'second');
  }, skip: Platform.isWindows ? false : 'case and separator aliases are Windows-only');

  test('replaceFile removes its temp file', () async {
    final dir = await makeTemp();
    final file = File('${dir.path}/tasks.md');
    await file.writeAsString('old');

    await replaceFile(file, 'new');

    expect(await file.readAsString(), 'new');
    expect(File('${file.path}$tempFileSuffix').existsSync(), isFalse);
    expect(dir.listSync().map((e) => e.path).where((p) => p.endsWith(tempFileSuffix)), isEmpty);
  });

  test('a failed rename still writes in place and removes the temp file', () async {
    final dir = await makeTemp();
    final blocked = Directory('${dir.path}/blocked');
    await blocked.create();
    final file = File('${dir.path}/tasks.md');
    await file.writeAsString('old');
    final target = _WriteThrough(blocked.path, file);

    await replaceFile(target, 'new');

    expect(await file.readAsString(), 'new');
    expect(File('${blocked.path}$tempFileSuffix').existsSync(), isFalse);
    expect(blocked.existsSync(), isTrue);
  });

  test('a user file ending in the reserved suffix is rewritten, not deleted as a temp file', () async {
    final dir = await makeTemp();
    final file = File('${dir.path}/notes$tempFileSuffix');
    await file.writeAsString('old');

    await replaceFile(file, 'new');

    expect(file.existsSync(), isTrue);
    expect(await file.readAsString(), 'new');
    expect(File('${file.path}$tempFileSuffix').existsSync(), isFalse);
  });
}
