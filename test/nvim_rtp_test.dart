// The relay checkout goes onto Neovim's runtimepath with `:set`, whose value ends at a space: a real
// headless Neovim loads a stand-in plugin from such folders.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/state/nvim_launcher.dart';

import 'support/temp_dirs.dart';

void main() {
  test('optionValue escapes what ends or splits a :set value', () {
    expect(optionValue('C:/b/relay'), 'C:/b/relay');
    expect(optionValue('C:/a b/relay'), r'C:/a\ b/relay');
    expect(optionValue('C:/a,b/relay'), r'C:/a\\,b/relay');
  });

  test('nvimArgs loads the plugin from a path with spaces, a comma and other signs', () async {
    final root = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_rtp_'));
    for (final name in ['Program Files (x86)', 'a  b', 'a,b & c', "it's #1 100% ^ ;"]) {
      final relay = '${root.absolute.path}/$name/relay'.replaceAll(r'\', '/');
      await File('$relay/lua/standin.lua').create(recursive: true);
      await File('$relay/lua/standin.lua').writeAsString('return "loaded"\n');
      await File('$relay/plugin/nvimos.lua').create(recursive: true);
      await File('$relay/plugin/nvimos.lua').writeAsString('vim.g.standin = require("standin")\n');
      final p = await Process.start('nvim', [
        '--headless',
        '--clean',
        '-n',
        '-i',
        'NONE',
        ...nvimArgs('127.0.0.1:0', relay),
        '-c',
        'lua io.stdout:write(tostring(vim.g.standin))',
        '-c',
        'qa!',
      ], workingDirectory: root.path);
      addTearDown(p.kill);
      final out = p.stdout.transform(systemEncoding.decoder).join();
      final err = p.stderr.transform(systemEncoding.decoder).join();
      await p.exitCode.timeout(const Duration(seconds: 10));
      expect(await out, 'loaded', reason: '$name: ${await err}');
    }
  });
}
