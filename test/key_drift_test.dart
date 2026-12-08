import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/ui/key_catalog.dart';

/// Where Help and PLAN (plan-md/keys.md) differ today, table by table: `+key` is only in Help,
/// `-key` only in PLAN.
/// This is an allowlist. The match is exact, so a new difference fails and so does one that is gone.
/// Most entries are a key filed under another table, written in prose on one side, or a WASD alias
/// PLAN leaves out. Fix the table or plan-md/keys.md before adding one.
const differences = {
  'Global': '-. -/ -Ctrl+K -Esc -gi -r',
  'Any list': '+A +D +S +W +a +d +s +w -zM -zR -zc -zo',
  'Pull request': '+Esc +zM +zR +zc +zo',
  'Changes': '+Esc +F5 +Left +Right',
  'Tasks': '+. +/ +Ctrl+K +Shift+A +r -A',
  'Repos': '+/ -gi',
  'Start screen': '+Esc +s +w -Left',
  'History': '+Down +Left +Right +Up +a +d +s +w',
  'Add and Ignore': '+Down +Left +Right +Up +a +s +w -/ -Ctrl+Down -Ctrl+Up -Shift+Down -Shift+Up -gi',
  'Settings': '+a +d +s +w -? -Shift+Tab -Tab',
  'Help': '-/',
};

/// Help group to PLAN table, where the names differ. `Mouse` and `Security` list no keys.
const _tables = {'Everywhere': 'Global', 'Ignore panes': 'Add and Ignore', 'Ignore dialog': 'Add and Ignore'};

/// Keys written without a space between them.
const _together = {'jk', 'JK', 'sw', 'ws', 'hl', 'ad', 'WASD', 'DU', '[]'};

/// The single chords of a Help label or of one PLAN backtick span, in Help's spelling. Mouse input
/// is not compared.
Iterable<String> chords(String label) sync* {
  if (label.contains(RegExp('click|wheel'))) return;
  for (final word in label.split(RegExp('[ ,]+'))) {
    final m = RegExp(r'^(Alt\+|M-|Ctrl\+|Shift\+|S-|Page|Pg)?(.+)$').firstMatch(word);
    if (m == null) continue;
    final modifier = const {'M-': 'Alt+', 'S-': 'Shift+', 'Pg': 'Page'}[m[1]] ?? m[1] ?? '';
    for (final key in _keys(m[2]!)) {
      yield '$modifier$key';
    }
  }
}

List<String> _keys(String text) {
  if (text == 'Arrow') return ['Up', 'Down', 'Left', 'Right'];
  if (text == 'Dn') return ['Down'];
  if (RegExp(r'^(\{(up|down|left|right)\})+$').hasMatch(text)) {
    return [for (final m in RegExp(r'\{(.)(\w+)\}').allMatches(text)) '${m[1]!.toUpperCase()}${m[2]}'];
  }
  if (_together.contains(text)) return text.split('');
  return text.length > 1 ? text.split('…') : [text];
}

Map<String, Set<String>> _helpKeys() {
  final out = <String, Set<String>>{};
  for (final (group, rows) in keyTable) {
    if (group == 'Mouse' || group == 'Security') continue;
    out.putIfAbsent(_tables[group] ?? group, () => {}).addAll([for (final (label, _) in rows) ...chords(label)]);
  }
  return out;
}

/// The backtick spans of the first column, under the table's title line.
Map<String, Set<String>> _planKeys(String plan) {
  final from = plan.substring(plan.indexOf('<!-- {{{ keys -->'));
  final out = <String, Set<String>>{};
  var table = '';
  for (final line in from.substring(0, from.indexOf('<!-- }}} -->')).split('\n')) {
    if (line.startsWith(RegExp('[A-Z]'))) table = line.split(' (').first.trim();
    if (!line.startsWith('|')) continue;
    for (final m in RegExp('`([^`]+)`').allMatches(line.split('|')[1])) {
      out.putIfAbsent(table, () => {}).addAll(chords(m[1]!));
    }
  }
  return out;
}

void main() {
  test('each Help group names the keys of its table in plan-md/keys.md', () {
    final help = _helpKeys(), plan = _planKeys(File('plan-md/keys.md').readAsStringSync());
    final found = <String, String>{};
    for (final table in {...help.keys, ...plan.keys}) {
      final h = help[table] ?? {}, p = plan[table] ?? {};
      final delta = [for (final k in h.difference(p)) '+$k', for (final k in p.difference(h)) '-$k']..sort();
      if (delta.isNotEmpty) found[table] = delta.join(' ');
    }
    expect(found, differences, reason: '+ only in Help (lib/ui/key_catalog.dart), - only in plan-md/keys.md');
  });
}
