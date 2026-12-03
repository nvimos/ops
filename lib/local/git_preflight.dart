/// The check before git writes: a repository whose own configuration names a program gets a refusal
/// instead of the command (OpenSpec change `ops-security-posture`, S3). Pure, so it is unit tested.
library;

/// One entry of `git config --list --show-scope --show-origin -z`.
class ConfigEntry {
  const ConfigEntry(this.scope, this.origin, this.key, this.value);

  /// `system`, `global`, `local`, `worktree` or `command`; a file a config includes has the scope
  /// of the file that includes it.
  final String scope;

  /// `file:.git/config`, `command line:` and so on.
  final String origin;

  /// As git prints it: section and name in lower case, the part between them as written.
  final String key;

  /// Null for a key without `=`, which git reads as true.
  final String? value;

  /// The file the entry is in, as git names it.
  String get file => origin.startsWith('file:') ? origin.substring(5) : origin;
}

/// Parse the NUL separated listing: scope, origin, then the key, a line feed and the value. A
/// record cut off at the end is left out.
List<ConfigEntry> parseConfigList(String out) {
  final fields = out.split('\u0000');
  return [
    for (var i = 0; i + 3 < fields.length; i += 3) _entry(fields[i], fields[i + 1], fields[i + 2]),
  ];
}

ConfigEntry _entry(String scope, String origin, String pair) {
  final at = pair.indexOf('\n');
  return at < 0
      ? ConfigEntry(scope, origin, pair, null)
      : ConfigEntry(scope, origin, pair.substring(0, at), pair.substring(at + 1));
}

/// The keys that name a program git runs. `merge.*.driver`, `gpg*.program` and `hook.*.command`
/// run on a merge or a commit just as the filters do.
final _programKeys = RegExp(
  r'^(filter\..+\.(clean|smudge|process)'
  r'|core\.(fsmonitor|hookspath|sshcommand)'
  r'|credential\.(.+\.)?helper'
  r'|merge\..+\.driver'
  r'|gpg\.(.+\.)?program'
  r'|gpg\.ssh\.defaultkeycommand'
  r'|hook\..+\.command)$',
  caseSensitive: false,
  dotAll: true,
);

const _booleans = {'', 'true', 'false', 'yes', 'no', 'on', 'off', '1', '0'};

/// The repository's own entries (its config, its worktree config and what they include) that name
/// a program. What the user set for the machine is theirs and stays. `core.fsmonitor` as a boolean
/// switches git's built-in monitor and names no program.
List<ConfigEntry> refusedEntries(Iterable<ConfigEntry> entries) => [
  for (final e in entries)
    if ((e.scope == 'local' || e.scope == 'worktree') && _programKeys.hasMatch(e.key))
      if (e.key.toLowerCase() != 'core.fsmonitor' || !_booleans.contains((e.value ?? '').toLowerCase())) e,
];

/// The keys that decide what a fetch runs or where it logs in: the ssh program, a credential
/// helper, the program on the far side (`remote.<name>.uploadpack`) and the allowed transports.
final _fetchKeys = RegExp(
  r'^(core\.sshcommand|credential\.(.+\.)?helper|remote\..+\.uploadpack|protocol\.(.+\.)?allow)$',
  caseSensitive: false,
  dotAll: true,
);

/// The repository's own entries that make a fetch of [remote] refuse (ops-remote-branches). What
/// the user set for the machine stays; `remote.<name>.uploadpack` counts only for its own remote.
List<ConfigEntry> refusedFetchEntries(Iterable<ConfigEntry> entries, String remote) => [
  for (final e in entries)
    if ((e.scope == 'local' || e.scope == 'worktree') && _fetchKeys.hasMatch(e.key))
      if (!e.key.toLowerCase().endsWith('.uploadpack') || e.key == 'remote.$remote.uploadpack') e,
];

/// One sentence naming each file and its keys.
String refusalMessage(String command, List<ConfigEntry> refused) {
  final byFile = <String, Set<String>>{};
  for (final e in refused) {
    byFile.putIfAbsent(e.file, () => {}).add(e.key);
  }
  final named = [for (final MapEntry(:key, :value) in byFile.entries) '$key sets ${value.join(', ')}'].join('; ');
  return 'nvimos: git $command refused: $named, which can run a program; '
      'if you trust this repository, run git $command in a terminal';
}
