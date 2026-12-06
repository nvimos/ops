import 'system.dart';

/// What the repository walk skips, decided without any call of its own: by a
/// folder's name and place (before it is opened), or by the names and types in
/// its listing (once it is open anyway).
///
/// Missing a repository is worse than walking a cache, so names people give
/// their own folders (`build`, `out`, `target`, `tmp`) are not on the lists; a
/// cache under such a name is caught by its layout instead. `bin` (programs)
/// and `vendor` (other people's packages) are the exceptions.
class CrawlRules {
  const CrawlRules._();

  /// Why the folder [path] is not walked, or null to walk it. [path] is
  /// canonical (forward slashes); the comparison ignores case.
  static String? byName(String path, {required bool windows}) {
    final lower = path.toLowerCase();
    final cut = lower.lastIndexOf('/');
    final name = cut < 0 ? lower : lower.substring(cut + 1);
    // Game saves, which games keep under Documents (`Documents/My Games/<game>/Saves`).
    if (_saveNames.contains(name) && lower.contains('/documents/')) return 'game saves';
    if (name != 'worktrees' && cut > 0) {
      // A coding tool's state folder (settings, plugins, history) holds nothing of the user's, apart
      // from the worktrees the tool makes for its jobs.
      final up = lower.lastIndexOf('/', cut - 1);
      final owner = lower.substring(up + 1, cut);
      if (owner == '.claude' || owner == '.grok') return 'tool state';
    }
    for (final rule in _byName[name] ?? const <_Rule>[]) {
      if (rule.matches(lower, windows: windows)) return rule.reason;
    }
    return null;
  }

  /// Why a folder whose listing is [children] holds no checkout, or null.
  static String? byLayout(List<DirEntry> children) => _Contents(children).cache();

  static const _saveNames = {'saves', 'game save', 'game saves'};

  static final Map<String, List<_Rule>> _byName = _build();

  static Map<String, List<_Rule>> _build() {
    final rules = <String, List<_Rule>>{};
    void add(String path, _Rule Function(String tail) rule) {
      final cut = path.lastIndexOf('/');
      final name = cut < 0 ? path : path.substring(cut + 1);
      (rules[name] ??= []).add(rule(path));
    }

    for (final (reason, list) in _names) {
      for (final path in list.split('|')) {
        add(path, (tail) => _Rule(reason, tail));
      }
    }
    for (final path in _windowsRoots.split('|')) {
      add(path, (tail) => _Rule('system', tail, root: true, windows: true));
    }
    for (final path in _posixRoots.split('|')) {
      add(path, (tail) => _Rule('system', tail, root: true, windows: false));
    }
    return rules;
  }

  /// Names, or the last parts of a path, that hold no checkout of the user's.
  static const _names = [
    (
      'packages',
      'node_modules|bower_components|.npm|.yarn|.pnpm-store|.node-gyp|site-packages|dist-packages|'
          '.eggs|.tox|.nox|.venv|venv|.virtualenvs|.nuget|.m2|.ivy2|.gradle|.cpan|.cpanm|.gem|.bundle|'
          '.luarocks|.pub-cache|pub-cache|flutter-pub-cache|.cabal|.stack|.opam|.terraform|pods|vendor|'
          'go/pkg/mod|go/pkg/sumdb|'
          'appdata/local/npm-cache|appdata/local/pip|appdata/local/yarn|appdata/local/pnpm|'
          'appdata/local/nuget'
    ),
    // WordPress's own code; its `wp-content` (plugins, themes) is the user's and stays walked.
    ('wordpress core', 'wp-includes|wp-admin'),
    // `bin` anywhere: `/bin`, `/usr/bin`, `/usr/local/bin`, `.local/bin`, a project's output.
    ('programs', 'bin'),
    ('bytecode', '__pycache__|.mypy_cache|.pytest_cache|.ruff_cache|.ipynb_checkpoints'),
    ('build cache', '.ccache|.sccache|.next|.nuxt|.parcel-cache|.turbo|.svelte-kit|.angular|.dart_tool'),
    (
      'browser cache',
      'cache2|cache_data|startupcache|cachestorage|gpucache|shadercache|grshadercache|graphitedawncache|'
          'dawncache|dawngraphitecache|dawnwebgpucache|code cache|service worker|inetcache'
    ),
    ('cache', '.cache|.thumbnails|library/caches|library/logs'),
    ('temporary files', 'appdata/local/temp|appdata/local/crashdumps'),
    (
      'app data',
      'appdata/locallow|appdata/local/microsoft|appdata/local/packages|appdata/roaming/microsoft|'
          'library/containers|library/developer'
    ),
    ('trash', r'$recycle.bin|.trash|.trash-1000|.local/share/trash'),
    ('version control data', '.git|.hg|.svn|.bzr'),
    ('editor settings', '.idea|.vscode'),
    (
      'tool',
      '.rustup|.cargo|.nvm|.pyenv|.rbenv|.asdf|.sdkman|.deno|.bun|.conda|.linuxbrew|miniconda3|anaconda3|'
          'miniforge3|.oh-my-zsh|.tmux/plugins|.vim/plugged|.vim/bundle|.local/share/nvim|'
          '.local/share/containers|.local/share/docker|appdata/local/nvim-data|.vscode-server|'
          '.cursor/extensions|.cursor-server|scoop/buckets|scoop/apps'
    ),
  ];

  /// System folders at the root of any drive.
  static const _windowsRoots = r'windows|windows.old|program files|program files (x86)|programdata|recovery|'
      r'perflogs|system volume information|$winreagent|$windows.~bt|$windows.~ws|$getcurrent|$sysreset|'
      r'config.msi|msocache|documents and settings';

  /// System folders at `/` on Linux and macOS.
  static const _posixRoots = 'proc|sys|dev|run|usr|bin|sbin|lib|lib32|lib64|libx32|boot|snap|lost+found|'
      'nix/store|gnu/store|var/lib|var/cache|var/log|var/spool|var/tmp|system|private|cores|opt/homebrew';
}

class _Rule {
  const _Rule(this.reason, this.tail, {this.root = false, this.windows});

  final String reason;

  /// The end of the path, lower case: a name, or names joined by `/`.
  final String tail;

  /// [tail] must be the whole path below a drive root (`C:/`) or `/`.
  final bool root;

  /// Only on this kind of host; null for both.
  final bool? windows;

  bool matches(String lower, {required bool windows}) {
    if (this.windows != null && this.windows != windows) return false;
    if (root) {
      if (windows) return lower.length == tail.length + 3 && lower[1] == ':' && lower.endsWith('/$tail');
      return lower == '/$tail';
    }
    return lower == tail || lower.endsWith('/$tail');
  }
}

/// A folder's listing, counted for the layout rules.
class _Contents {
  _Contents(List<DirEntry> children) {
    for (final child in children) {
      final path = child.path.replaceAll(r'\', '/');
      final name = path.substring(path.lastIndexOf('/') + 1);
      if (child.isLink) continue;
      final lower = name.toLowerCase();
      low.add(lower);
      if (child.isDirectory) {
        dirs++;
        seen.add(name);
        if (lower.endsWith('_data')) dataDir = true;
        if (name.length == 1 && _isCatalogueKey(name)) singles++;
        if (name.contains('.') && !name.startsWith('.')) hostDirs++;
        if (name.length <= 2 && _isHex(name)) {
          name.length == 1 ? hex1++ : hex2++;
          _allDigits(name) ? hexDigit++ : hexAlpha++;
        }
        if (_gibberish(name)) {
          gibberish++;
        } else if (!_housekeeping.contains(name.toLowerCase())) {
          plainDirs++;
        }
      } else {
        files++;
        seen.add(name);
        if (lower.endsWith('.dll')) dlls++;
        if (lower.endsWith('.exe')) exes++;
        if (_bytecode(name)) {
          bytecode++;
        } else if (_gibberish(name)) {
          gibberish++;
        }
      }
    }
  }

  int files = 0, dirs = 0, gibberish = 0, plainDirs = 0, bytecode = 0, hostDirs = 0;
  int hex1 = 0, hex2 = 0, hexDigit = 0, hexAlpha = 0;
  int dlls = 0, exes = 0, singles = 0;
  bool dataDir = false;
  final Set<String> seen = {};

  /// Every name in the listing, lower case.
  final Set<String> low = {};

  /// DLLs beside an executable: a program's folder, whatever it is called.
  static const _minDlls = 16;

  /// Folders named by one character (`A`-`Z`, `0`-`9`, `#`): a catalogue's index.
  static const _minCatalogue = 20;

  /// Names that say a program is installed here: Inno Setup's `unins000.exe`, an uninstaller, the
  /// Unity player, Steam's API library.
  static final _installed = RegExp(r'^(unins\d{3}\.exe|uninstall\.exe|unityplayer\.dll|steam_api(64)?\.dll)$');

  static const _minOdd = 8; // fewer odd names than this prove nothing
  static const _minFanout2 = 8; // of the 256 folders 00-ff
  static const _minFanout1 = 12; // of the 16 folders 0-f
  static const _mostly = 80; // percent
  static const _nearlyAll = 90; // percent

  static const _housekeeping = {'index-dir', 'tmp', 'temp', 'trash', 'doomed', 'lock', 'locks', 'log', 'logs'};

  bool _all(List<String> names) => names.every(seen.contains);

  String? cache() {
    if (_all(['HEAD', 'objects', 'refs'])) return 'bare repository';
    if (_all(['index', 'data_0', 'data_1']) || _all(['entries', 'doomed'])) return 'browser cache';
    if (_all(['Local State', 'Default']) || _all(['Local State', 'Local Storage']) ||
        _all(['Local State', 'Crashpad']) || _all(['prefs.js', 'places.sqlite'])) {
      return 'browser profile';
    }
    if (seen.contains('pyvenv.cfg') || _all(['Scripts', 'Lib', 'Include']) && dirs <= 6) return 'python environment';
    if (_all(['deps', 'incremental', 'build', 'examples'])) return 'build cache';
    // Composer's vendor folder, whatever `vendor-dir` renamed it to.
    if (_all(['autoload.php', 'composer'])) return 'php packages';
    // Go's vendor folder: `modules.txt` beside folders named after hosts (`golang.org`).
    if (files == 1 && seen.contains('modules.txt') && hostDirs == dirs) return 'go packages';
    if (_fanout()) return 'checksum folders';
    // A catalogue: most folders named `A`-`Z`, `0`-`9`, `#` (a collection sorted by first letter).
    if (singles >= _minCatalogue && singles * 100 >= dirs * _nearlyAll) return 'catalogue';
    // An installed program, from what it leaves behind or from its many libraries.
    if (low.any(_installed.hasMatch) || dataDir && exes > 0 || dlls >= _minDlls && exes > 0) {
      return 'installed program';
    }
    // An install prefix: `bin` and `lib` beside `share`, `include` or `etc`.
    if (low.contains('bin') && low.contains('lib') && (low.contains('share') || low.contains('include') || low.contains('etc'))) {
      return 'install prefix';
    }
    if (plainDirs > 0) return null;
    if (gibberish >= _minOdd && gibberish * 100 >= (files + dirs) * _mostly) return 'checksum names';
    if (bytecode >= _minOdd && bytecode * 100 >= files * _nearlyAll) return 'bytecode';
    return null;
  }

  /// Most folders named `00`-`ff` or `0`-`f`, a mix of digits and letters: a store keyed by checksum.
  bool _fanout() {
    final n = hex1 + hex2;
    if (hex1 < _minFanout1 && hex2 < _minFanout2 || n * 100 < dirs * _nearlyAll) return false;
    return hexDigit * 100 >= n * 10 && hexAlpha * 100 >= n * 25;
  }
}

bool _isCatalogueKey(String c) {
  final unit = c.codeUnitAt(0);
  return c == '#' || unit >= 0x30 && unit <= 0x39 || unit >= 0x41 && unit <= 0x5a || unit >= 0x61 && unit <= 0x7a;
}

bool _bytecode(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0) return false;
  return const {'.class', '.pyc', '.pyo', '.luac', '.o', '.obj'}.contains(name.substring(dot));
}

/// A name that looks like a checksum or an id rather than a word.
bool _gibberish(String name) {
  if (name.length < 8) return false;
  if (name.length == 8 && name.startsWith('f_') && _isHex(name.substring(2))) return true;
  final dot = name.lastIndexOf('.');
  if (dot > 0 && name.length - dot <= 6) name = name.substring(0, dot);
  final n = name.length;
  if (n > 2 && name[n - 2] == '_') name = name.substring(0, n - 2);
  if (_isUuid(name)) return true;
  if (name.length < 12) return false;
  if (_isHex(name)) return !_allDigits(name);
  return name.length >= 16 && _scrambled(name);
}

/// Letters and digits switching back and forth, as in a random id.
bool _scrambled(String s) {
  var digits = 0, switches = 0;
  String? previous;
  for (final unit in s.codeUnits) {
    String? current;
    if (unit >= 0x30 && unit <= 0x39) {
      current = 'd';
      digits++;
    } else if (unit >= 0x61 && unit <= 0x7a || unit >= 0x41 && unit <= 0x5a) {
      current = 'a';
    } else if (unit != 0x2d && unit != 0x5f) {
      return false;
    }
    if (current != null && previous != null && current != previous) switches++;
    previous = current;
  }
  return switches >= 4 && switches * 8 >= s.length && digits * 2 <= s.length;
}

bool _isUuid(String s) =>
    s.length == 36 &&
    s[8] == '-' &&
    s[13] == '-' &&
    s[18] == '-' &&
    s[23] == '-' &&
    _isHex(s.substring(0, 8)) &&
    _isHex(s.substring(9, 13)) &&
    _isHex(s.substring(14, 18)) &&
    _isHex(s.substring(19, 23)) &&
    _isHex(s.substring(24));

final _hex = RegExp(r'^[0-9a-fA-F]+$');
final _digits = RegExp(r'^[0-9]+$');
bool _isHex(String s) => _hex.hasMatch(s);
bool _allDigits(String s) => _digits.hasMatch(s);
