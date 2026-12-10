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
  meld('meld', [
    ToolPlace('ProgramFiles', 'Meld.exe', prefix: 'Meld'),
    ToolPlace('ProgramFiles(x86)', 'Meld.exe', prefix: 'Meld'),
    ToolPlace('LOCALAPPDATA', 'Meld.exe', under: 'Programs', prefix: 'Meld'),
  ]),
  mergiraf('mergiraf', [
    ToolPlace('USERPROFILE', '.cargo/bin/mergiraf.exe'),
    ToolPlace('USERPROFILE', 'scoop/shims/mergiraf.exe'),
    ToolPlace('LOCALAPPDATA', 'Microsoft/WinGet/Links/mergiraf.exe'),
    ToolPlace('LOCALAPPDATA', 'mergiraf.exe', under: 'Microsoft/WinGet/Packages', prefix: 'mergiraf'),
  ]);

  const Tool(this.exe, this.places);

  /// The name looked up on `PATH`.
  final String exe;
  final List<ToolPlace> places;

  /// What a search looks through, for Settings' "not found".
  String get searched => ['PATH ($exe)', for (final p in places) p.describe].join(', ');
}

/// Finds a program: `PATH` first, then its known install places, with one level of folder walk
/// (no glob package, no deep crawl). Answers are kept for the session; [rescan] forgets them.
class ToolFinder {
  ToolFinder({Env? env, DirectoryLister lister = const SystemDirectoryLister(), Future<String?> Function(String exe)? which})
    : _env = env ?? Env.system(),
      _lister = lister,
      _which = which;

  /// The finder of the running app.
  static final ToolFinder instance = ToolFinder();

  final Env _env;
  final DirectoryLister _lister;
  final Future<String?> Function(String exe)? _which;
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
    final path = await (_which ?? (e) => onPath(e, _env))(tool.exe) ?? await _installed(tool);
    return _found[tool] = path;
  }

  /// Forget every answer: the next [find] looks again (Settings' refresh).
  void rescan() => _found.clear();

  Future<String?> _installed(Tool tool) async {
    for (final c in await candidates(tool)) {
      if (await _lister.exists(c)) return c;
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
        for (final entry in await _lister.list(base)) {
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
