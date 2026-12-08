import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/local/git_command.dart';
import 'package:nvimos_poc/local/system.dart';

import 'fake_system.dart';
import 'nvim.dart';
import 'remote_repo.dart';
import 'temp_dirs.dart';

/// Git's answers, saved: for tests of what the app makes of them. Not for tests of what git does or
/// of what happens to files; those stay on real git. A file per test in `test/fixtures/git_tapes/`.
///
/// `NVIMOS_GIT_TAPES` says where the answers come from:
/// - unset: the saved file, no git process and no repository. A call it has no answer for, and an
///   answer nobody asked for, fail the test.
/// - `verify`: a real repository and real git; the test also fails when the answers differ from the
///   saved ones (hashes and dates aside). Run it after changing a test's [setup] or updating git:
///   nothing else notices either.
/// - `record`: the same, and the file is written.
class GitTape implements ProcessRunner {
  GitTape._(this.name, this._mode, this.work, this.origin, this.m1, this._saved);

  /// [setup] brings the real repository into the state the test is about and returns what git says
  /// there that the test compares with ([facts]). It does not run when the answers are replayed.
  /// Without [remotes] the repository is [makeRepo]'s.
  static Future<GitTape> open(
    String name, {
    bool remotes = true,
    Future<Map<String, String>> Function(RemoteRepo? repo)? setup,
  }) async {
    final mode = Platform.environment['NVIMOS_GIT_TAPES'];
    final GitTape tape;
    if (mode == null || mode.isEmpty) {
      final root = keepForCleanup(await Directory.systemTemp.createTemp('nvimos_tape_')).path;
      final s = Platform.pathSeparator;
      Directory('$root${s}work$s.git').createSync(recursive: true);
      final saved = jsonDecode(_file(name).readAsStringSync()) as Map<String, Object?>;
      tape = GitTape._(name, null, '$root${s}work', '$root${s}origin', '$root${s}m1', saved);
      tape.facts.addAll((saved['facts'] as Map).cast());
    } else {
      if (mode != 'record' && mode != 'verify') throw StateError('NVIMOS_GIT_TAPES is record or verify: $mode');
      final repo = remotes ? await RemoteRepo.make() : null;
      final work = repo?.work ?? await makeRepo();
      tape = GitTape._(name, mode, work.path, repo?.origin.path ?? '', repo?.m1.path ?? '', null);
      tape.facts.addAll(await setup?.call(repo) ?? const {});
    }
    addTearDown(tape._finish);
    return tape;
  }

  final String name;
  final String? _mode;

  /// The folders of the checkout and its two remotes; in a replay only [work] exists.
  final String work, origin, m1;

  final facts = <String, String>{};
  final Map<String, Object?>? _saved;

  /// What the app asked for, as [FakeRunner] keeps it.
  final calls = <RunCall>[];

  final _answers = <String, List<Map<String, Object?>>>{};
  final _served = <String, int>{};

  /// Neither the user's nor the machine's git configuration: it must not end up in a saved answer.
  static const _noOwnConfig = {'GIT_CONFIG_NOSYSTEM': '1', 'GIT_CONFIG_GLOBAL': '/dev/null'};

  static File _file(String name) => File('test/fixtures/git_tapes/$name.json');

  /// Paths differ from run to run and machine to machine; a saved answer has these names for them.
  Map<String, String> get _places => {
    for (final (name, path) in [('work', work), ('origin', origin), ('m1', m1), ('hooks', GitCommand.hooksDir)])
      if (path.isNotEmpty) ...{
        '{$name}': path,
        '{$name/}': path.replaceAll(r'\', '/'),
      },
  };

  String _toSaved(String text) => _places.entries.fold(text, (t, e) => t.replaceAll(e.value, e.key));
  String _fromSaved(String text) => _places.entries.fold(text, (t, e) => t.replaceAll(e.key, e.value));

  @override
  Future<ProcessOutput> run(
    String exe,
    List<String> args, {
    String? cwd,
    String? stdin,
    Encoding encoding = systemEncoding,
    Map<String, String>? environment,
    Duration? timeout,
  }) async {
    final call = RunCall(exe, args, cwd: cwd, stdin: stdin, environment: environment);
    calls.add(call);
    final key = _toSaved(call.git.join(' '));
    if (_mode == null) return _replay(key);
    final out = await const SystemProcessRunner().run(
      exe,
      args,
      cwd: cwd,
      stdin: stdin,
      encoding: encoding,
      environment: {...?environment, ..._noOwnConfig},
      timeout: timeout,
    );
    (_answers[key] ??= []).add({'exit': out.exitCode, 'out': _toSaved(out.stdout), 'err': _toSaved(out.stderr)});
    return out;
  }

  ProcessOutput _replay(String key) {
    final saved = (_saved!['calls'] as Map)[key] as List? ?? const [];
    final i = _served[key] ?? 0;
    if (i >= saved.length) throw StateError('no saved answer in $name for: git $key (see test/support/git_tape.dart)');
    _served[key] = i + 1;
    final a = saved[i] as Map;
    return ProcessOutput(a['exit'] as int, stdout: _fromSaved(a['out'] as String), stderr: _fromSaved(a['err'] as String));
  }

  @override
  Future<void> startDetached(String exe, List<String> args, {String? cwd}) async =>
      throw StateError('a git tape starts nothing: $exe');

  void _finish() {
    if (_mode == null) {
      final unused = [
        for (final e in (_saved!['calls'] as Map).entries)
          if ((_served[e.key] ?? 0) < (e.value as List).length) e.key,
      ];
      expect(unused, isEmpty, reason: 'saved answers of $name nobody asked for');
      return;
    }
    final taped = {
      'facts': facts,
      'calls': {for (final key in _answers.keys.toList()..sort()) key: _answers[key]},
    };
    final text = '${const JsonEncoder.withIndent(' ').convert(taped)}\n';
    final home = Env.system().home;
    if (home != null && [home, home.replaceAll(r'\', '/'), home.replaceAll(r'\', r'\\')].any(text.contains)) {
      throw StateError('the home folder is in the answers of $name, nothing written');
    }
    if (_mode == 'record') {
      _file(name)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
    } else {
      expect(_stable(text), _stable(_file(name).readAsStringSync().replaceAll('\r\n', '\n')),
          reason: 'git answers differently from what $name has saved');
    }
  }

  /// Without what a new run of the same steps changes: full hashes (numbered as they come, so which
  /// is which still counts), short ones and commit times.
  static String _stable(String text) {
    final hashes = <String>[];
    return text
        // the JSON escapes of the separators would run into the hash or time that follows
        .replaceAll(RegExp(r'\\(u[0-9a-f]{4}|n)'), ' ')
        .replaceAllMapped(RegExp(r'\b[0-9a-f]{40}\b'), (m) {
          if (!hashes.contains(m[0])) hashes.add(m[0]!);
          return '<sha${hashes.indexOf(m[0]!)}>';
        })
        .replaceAll(RegExp(r'\b[0-9a-f]{7,12}\.\.\.?[0-9a-f]{7,12}\b'), '<range>')
        .replaceAll(RegExp(r'\b1\d{9}\b'), '<time>');
  }
}
