import 'dart:io';

import 'system.dart';

/// One place a program may be installed: under the folder an environment variable names, either
/// that folder itself or every folder one level down whose name starts with [prefix] (the
/// versioned install folders, `neovim-qt-0.2.18`, `Meld`), then [relative] inside it.
class ToolPlace {
  const ToolPlace(this.root, this.relative, {this.prefix, this.under = ''});

  /// The environment variable that names the root (`ProgramFiles`, `LOCALAPPDATA`, `USERPROFILE`).
  final String root;

  /// A path under the root before the one-level walk (`Programs`, `Microsoft/WinGet/Packages`).
  final String under;

  /// Walk one level and keep folders starting with this (case ignored); null: no walk.
  final String? prefix;

  /// The program inside the folder found.
  final String relative;

  /// Where this place looks, for "not found" texts: `%ProgramFiles%\Meld*\Meld.exe`.
  String get describe =>
      ['%$root%', if (under.isNotEmpty) under, if (prefix != null) '$prefix*', relative].join(r'\').replaceAll('/', r'\');
}

/// The programs Ops looks for besides editors and terminals (which look up their own names on
/// `PATH` through the same [ToolFinder.onPath]).
enum Tool {
  nvimQt('nvim-qt', [
    ToolPlace('ProgramFiles', 'bin/nvim-qt.exe', prefix: 'neovim-qt'),
    ToolPlace('ProgramFiles(x86)', 'bin/nvim-qt.exe', prefix: 'neovim-qt'),
  ]),
  // WinGet's places first: one stat each, and where `winget install` puts most programs now.
  meld('meld', [
    ToolPlace('LOCALAPPDATA', 'Microsoft/WinGet/Links/meld.exe'),
    ToolPlace('LOCALAPPDATA', 'Meld.exe', under: 'Programs', prefix: 'Meld'),
    ToolPlace('ProgramFiles', 'Meld.exe', prefix: 'Meld'),
    ToolPlace('ProgramFiles(x86)', 'Meld.exe', prefix: 'Meld'),
  ]),
  mergiraf('mergiraf', [
    ToolPlace('LOCALAPPDATA', 'Microsoft/WinGet/Links/mergiraf.exe'),
    ToolPlace('LOCALAPPDATA', 'mergiraf.exe', under: 'Microsoft/WinGet/Packages', prefix: 'mergiraf'),
    ToolPlace('USERPROFILE', '.cargo/bin/mergiraf.exe'),
    ToolPlace('USERPROFILE', 'scoop/shims/mergiraf.exe'),
  ]);

  const Tool(this.exe, this.places);

  /// The name looked up on `PATH`.
  final String exe;
  final List<ToolPlace> places;

  /// What a search looks through, for Settings' "not found".
  String get searched =>
      ['PATH ($exe)', for (final p in places) p.describe, 'Everything (es.exe), when installed'].join(', ');
}

/// Finds a program: `PATH` first, then its known install places, with one level of folder walk
/// (no glob package, no deep crawl). Answers are kept for the session; [rescan] forgets them.
class ToolFinder {
  ToolFinder({Env? env, this.lister = const SystemDirectoryLister(), this.which}) : _env = env ?? Env.system();

  /// The finder of the running app.
  static final ToolFinder instance = ToolFinder();

  final Env _env;

  /// Lists folders and checks files (tests pass a fake).
  final DirectoryLister lister;

  /// Looks a name up on `PATH` in place of [onPath] (tests); null: [onPath].
  final Future<String?> Function(String exe)? which;
  final _found = <Tool, String?>{};

  /// A program on `PATH`, never one of the working folder; a real `.exe` before a `.bat`/`.cmd`
  /// (they run in `cmd.exe`, with a console window).
  static Future<String?> onPath(String exe, Env env) async {
    final avoid = [Directory.current.path];
    return findOnPath(exe, env, avoid: avoid) ?? findOnPath(exe, env, extensions: programExtensions, avoid: avoid);
  }

  /// The full path of [tool], or null; asked once per session.
  Future<String?> find(Tool tool) async {
    if (_found.containsKey(tool)) return _found[tool];
    final path = await (which ?? (e) => onPath(e, _env))(tool.exe) ?? await _installed(tool) ?? await _indexed(tool);
    return _found[tool] = path;
  }

  /// Ask Everything's index (`es.exe`), the last resort: it finds an install anywhere at once,
  /// but only while Everything runs. No es.exe, an error or 3 s without an answer: null.
  Future<String?> _indexed(Tool tool) async {
    final es = await (which ?? (e) => onPath(e, _env))('es') ?? await _everythingCli();
    if (es == null) return null;
    try {
      final r = await Process.run(es, ['-n', '20', 'wfn:${tool.exe}.exe']).timeout(const Duration(seconds: 3));
      if (r.exitCode != 0) return null;
      for (final line in '${r.stdout}'.split(RegExp(r'\r?\n'))) {
        final p = line.trim();
        if (p.isEmpty || p.toLowerCase().contains(r'\windows\prefetch\')) continue;
        if (await lister.exists(p)) return p;
      }
    } on Exception {
      // Everything not running, or es.exe refused: not found this way
    }
    return null;
  }

  Future<String?> _everythingCli() async {
    for (final root in ['ProgramFiles', 'ProgramFiles(x86)']) {
      final dir = _env[root];
      if (dir == null || dir.isEmpty) continue;
      final p = '${dir.replaceAll(r'\', '/')}/Everything/es.exe';
      if (await lister.exists(p)) return p;
    }
    return null;
  }

  /// Forget every answer: the next [find] looks again (Settings' refresh).
  void rescan() => _found.clear();

  Future<String?> _installed(Tool tool) async {
    for (final c in await candidates(tool)) {
      if (await lister.exists(c)) return c;
    }
    return null;
  }

  /// The paths [tool]'s install places stand for, in order; an unreadable folder gives none.
  Future<List<String>> candidates(Tool tool) async {
    final out = <String>[];
    for (final p in tool.places) {
      final root = _env[p.root];
      if (root == null || root.isEmpty) continue;
      final base = [root.replaceAll(r'\', '/'), if (p.under.isNotEmpty) p.under].join('/');
      final prefix = p.prefix;
      if (prefix == null) {
        out.add('$base/${p.relative}');
        continue;
      }
      try {
        for (final entry in await lister.list(base)) {
          final name = entry.path.replaceAll(r'\', '/').split('/').lastWhere((s) => s.isNotEmpty, orElse: () => '');
          if (name.toLowerCase().startsWith(prefix.toLowerCase())) out.add('${entry.path.replaceAll(r'\', '/')}/${p.relative}');
        }
      } on FileSystemException {
        // no such folder, or not readable: no candidates there
      }
    }
    return out;
  }
}
