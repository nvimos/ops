// The interactive harness's command file: a new id runs once, an old or half-written one does not,
// and a reset that is not ready is asked again.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/interactive_control.dart';

import 'support/temp_dirs.dart';

void main() {
  late String path;
  var runs = 0;
  var ready = true;

  setUp(() {
    path = '${keepForCleanup(Directory.systemTemp.createTempSync('nvimos_interactive_')).path}/command.json';
    runs = 0;
    ready = true;
  });

  InteractiveControl control() => InteractiveControl(
        commandPath: path,
        reset: () => () async {
          if (ready) runs++;
          return ready;
        },
      );

  void write(String body) => File(path).writeAsStringSync(body);

  test('a reset runs once per id', () async {
    final c = control();
    expect(await c.poll(), isFalse, reason: 'no file yet');
    write('{"op":"reset","id":1}');
    expect(await c.poll(), isTrue);
    expect(await c.poll(), isFalse);
    write('{"op":"reset","id":2}');
    expect(await c.poll(), isTrue);
    expect((runs, c.done, c.error), (2, 2, ''));
  });

  test('half a file is left for the next look', () async {
    final c = control();
    write('{"op":"res');
    expect(await c.poll(), isFalse);
    expect(c.done, 0);
  });

  test('not ready: no answer, and the same id runs later', () async {
    final c = control();
    ready = false;
    write('{"op":"reset","id":1}');
    expect(await c.poll(), isFalse);
    ready = true;
    expect(await c.poll(), isTrue);
    expect((runs, c.done), (1, 1));
  });

  test('no window yet: the command waits', () async {
    final c = InteractiveControl(commandPath: path, reset: () => null);
    write('{"op":"reset","id":1}');
    expect(await c.poll(), isFalse);
    expect(c.done, 0);
  });

  test('an unknown op is answered with an error', () async {
    final c = control();
    write('{"op":"reboot","id":1}');
    expect(await c.poll(), isTrue);
    expect((runs, c.done, c.error), (0, 1, 'unknown op "reboot"'));
  });
}
