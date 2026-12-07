import 'package:nvimos_poc/ui/help_view.dart';

/// Chord tokens from Help [keyTable] and PLAN.md `### Keys`, for drift checks.
///
/// Notation differs on purpose (vim `M-]` vs Help `Alt+]`); [aliases] maps each
/// spelling to one canonical token. Expand pairs (`Alt+[]`) before aliasing so a
/// half-removal still fails. Groups that are not keyboard chords (Security) are
/// skipped. Known one-sided docs go in [allowHelpOnly] / [allowPlanOnly] with a
/// reason — never a silent drop inside the tokenizer.

/// Help groups that document policy, not chords.
const skipHelpGroups = {'Security'};

/// Canonical form for each known spelling. Keys are already tokenized (one chord).
/// Every entry needs a why-comment beside it (or the block above a cluster).
const aliases = <String, String>{
  // Meta vs Alt: PLAN uses vim M-; Help shows the Windows key name.
  'M-]': 'Alt+]',
  'M-[': 'Alt+[',
  'M-1': 'Alt+1',
  'M-9': 'Alt+9',
  'M-1…M-9': 'Alt+1…9',

  // Shift chord spellings.
  'S-Tab': 'Shift+Tab',
  'S-Up': 'Shift+Up',
  'S-Down': 'Shift+Down',
  // Help brace form uses lowercase direction names.
  'Shift+up': 'Shift+Up',
  'Shift+down': 'Shift+Down',
  // Tasks filter: PLAN writes the shifted letter; Help writes Shift+A.
  'Shift+A': 'A',

  // Page keys: Help brace form vs PLAN short names.
  'Pageup': 'PgUp',
  'Pagedown': 'PgDn',
  'PageUp': 'PgUp',
  'PageDown': 'PgDn',

  // Arrow / direction names → Title case used in PLAN tables.
  'up': 'Up',
  'down': 'Down',
  'left': 'Left',
  'right': 'Right',
  '{up}': 'Up',
  '{down}': 'Down',
  '{left}': 'Left',
  '{right}': 'Right',

  // Ctrl+Arrow cluster: Help expands directions; PLAN writes one cell.
  'Ctrl+Up': 'Ctrl+Arrow',
  'Ctrl+Down': 'Ctrl+Arrow',
  'Ctrl+Left': 'Ctrl+Arrow',
  'Ctrl+Right': 'Ctrl+Arrow',
  'Ctrl+up': 'Ctrl+Arrow',
  'Ctrl+down': 'Ctrl+Arrow',
  'Ctrl+left': 'Ctrl+Arrow',
  'Ctrl+right': 'Ctrl+Arrow',

  // Mouse / chrome wording (Help title-cases the click/back labels).
  'Middle click': 'middle click',
  'Back': 'back button',
  'Forward': 'forward button',
};

/// Help labels that expand to more than a flat split (pair / brace packs).
const helpPairExpand = <String, List<String>>{
  'Alt+[]': ['Alt+]', 'Alt+['],
  'Ctrl+DU': ['Ctrl+D', 'Ctrl+U'],
  '{ }': ['{', '}'],
};

/// PLAN cells that name a range as two backticks (M-1 … M-9).
const planRangeAlias = <String, String>{
  'M-1…M-9': 'Alt+1…9',
};

/// Documented on Help only: motion aliases PLAN Keys never lists, mouse chrome,
/// or Help-table navigation that is not a product chord. Keep reasons short.
const allowHelpOnly = <String>{
  // WASD and the ad/sw pairs: Help documents them; PLAN Keys sticks to hjkl + arrows.
  // (Uppercase A matches PLAN's Tasks `A` / Help Shift+A, so it is not listed here.)
  'W', 'S', 'D', 'w', 's', 'a', 'd',
  // Mouse / rail chrome Help lists; PLAN covers back/forward and wheel only briefly.
  'Click',
  'Right click',
  'Click a markdown or HTML link',
  'Drag a rail icon',
  'Right click a rail icon',
};

/// Documented on PLAN only: contextual prose-keys, Help-mode nav, or chords Help
/// still omits. Prefer fixing a typo in Help/PLAN over growing this set.
const allowPlanOnly = <String>{
  // Global jumps Help does not put in keyTable yet (handlers exist).
  'Shift+P',
  // "gi while the rail has focus" — PLAN Global; Help only lists mode-local gi.
  'gi (rail)',
  // Behaviour prose, not a distinct chord.
  'Down past last',
  // Contextual Enter rows (same Enter chord Help already lists in those modes).
  'Enter on commit',
  'Enter on remote',
  // Add and Ignore mark-extend; Help lists e / Ctrl+A only.
  'Shift+Up',
  'Shift+Down',
  // Help mode's own table navigation (arrows / letters), not app chords.
  'arrows',
  'letters',
  // Start screen / Settings: Left to the rail (Help folds this into list nav).
  'Left (rail)',
};

/// One chord label from Help → raw tokens (before [canonicalize]).
List<String> tokensFromHelpLabel(String label) {
  final out = <String>[];
  void add(String t) {
    final s = t.trim();
    if (s.isNotEmpty) out.add(s);
  }

  if (helpPairExpand.containsKey(label)) {
    return List.of(helpPairExpand[label]!);
  }

  // Ctrl+{up}{down}{left}{right} or Page{up}{down} or Shift+{up}{down}.
  final bracedMod = RegExp(r'^((?:Ctrl\+|Shift\+|Alt\+|Page)?)\{([^{}]+)\}((?:\{[^{}]+\})*)$');
  final bm = bracedMod.firstMatch(label);
  if (bm != null && (bm.group(1)!.isNotEmpty || label.startsWith('{'))) {
    final mod = bm.group(1)!;
    final dirs = [bm.group(2)!, ...RegExp(r'\{([^{}]+)\}').allMatches(bm.group(3)!).map((m) => m.group(1)!)];
    if (mod == 'Page') {
      return [for (final d in dirs) 'Page$d'];
    }
    if (mod.isNotEmpty) {
      return [for (final d in dirs) '$mod$d'];
    }
  }

  // Comma-separated clusters: "jk, sw, {up}{down}" / "Shift+{up}{down}, JK".
  for (final cluster in label.split(',')) {
    final c = cluster.trim();
    if (c.isEmpty) continue;

    if (helpPairExpand.containsKey(c)) {
      out.addAll(helpPairExpand[c]!);
      continue;
    }

    final braceOnly = RegExp(r'^((?:Ctrl\+|Shift\+|Alt\+)?)((?:\{[^{}]+\})+)$').firstMatch(c);
    if (braceOnly != null) {
      final mod = braceOnly.group(1)!;
      final dirs = RegExp(r'\{([^{}]+)\}').allMatches(braceOnly.group(2)!).map((m) => m.group(1)!);
      for (final d in dirs) {
        add(mod.isEmpty ? d : '$mod$d');
      }
      continue;
    }

    // Double-space or multi-space separated chords: "gg  G", "[f  ]f", "1 2 3  f x d".
    if (c.contains('  ')) {
      for (final part in c.split(RegExp(r'\s{2,}'))) {
        out.addAll(tokensFromHelpLabel(part));
      }
      continue;
    }

    // Single spaces between already-atomic chords: "t u", "c t p", "f x d", "y r".
    if (c.contains(' ') && !_looksLikeSingleChord(c)) {
      for (final part in c.split(RegExp(r'\s+'))) {
        if (_isNavLetterPack(part)) {
          for (final ch in part.split('')) {
            add(ch);
          }
        } else {
          add(part);
        }
      }
      continue;
    }

    if (_isNavLetterPack(c)) {
      for (final ch in c.split('')) {
        add(ch);
      }
      continue;
    }

    add(c);
  }
  return out;
}

bool _looksLikeSingleChord(String c) {
  // Modifier chords with spaces are rare; "Shift+Space" has no space around +.
  if (c.contains('+')) return !c.contains('  ');
  // "Right click" / long mouse labels.
  if (c.contains('click') || c.contains('Click') || c.contains('wheel') || c.contains('button')) {
    return true;
  }
  if (c.startsWith('Click ') || c.startsWith('Drag ') || c.startsWith('Right click')) return true;
  return false;
}

/// hjkl / wasd packs Help writes without separators. Not vim chords (gg, gs, zh, …).
bool _isNavLetterPack(String s) {
  const packs = {'jk', 'sw', 'ws', 'hl', 'ad', 'JK', 'WASD'};
  return packs.contains(s);
}

/// Tokens from one PLAN Key-column cell (may span continued rows — pass the joined cell).
List<String> tokensFromPlanCell(String cell) {
  var text = cell.trim();
  if (text.isEmpty || text == 'Key' || RegExp(r'^-+$').hasMatch(text)) return const [];

  // Drop parenthetical notes: (rail), (Shift+C), (Shift+[ / Shift+]).
  final railGi = RegExp(r'^`gi`\s*\(rail focused\)').hasMatch(text);
  text = text.replaceAll(RegExp(r'\([^)]*\)'), ' ');

  // `Shift`+wheel → Shift+wheel
  text = text.replaceAllMapped(RegExp(r'`([^`]+)`\s*\+\s*(\w+)'), (m) => '`${m[1]}+${m[2]}`');

  // Collect backtick chords and a few bare words PLAN leaves unquoted.
  final raw = <String>[];
  final tick = RegExp(r'`([^`]+)`');
  var covered = false;
  for (final m in tick.allMatches(text)) {
    covered = true;
    raw.add(m.group(1)!.trim());
  }

  // Range written as `M-1` … `M-9` (ellipsis or ASCII ...).
  if (raw.length == 2 &&
      RegExp(r'^M-1$').hasMatch(raw[0]) &&
      RegExp(r'^M-9$').hasMatch(raw[1])) {
    return ['Alt+1…9'];
  }

  if (!covered) {
    final bare = text.trim();
    if (bare.isEmpty) return const [];
    // "middle click", "back button", "forward button", "arrows", "letters, `/`"
    if (bare.startsWith('letters')) return ['letters'];
    if (bare == 'arrows') return ['arrows'];
    if (bare.toLowerCase().contains('middle click')) return ['middle click'];
    if (bare.toLowerCase().contains('back button')) return ['back button'];
    if (bare.toLowerCase().contains('forward button')) return ['forward button'];
    // "Down past the last item" — behaviour, allowlisted.
    if (bare.startsWith('Down past')) return ['Down past last'];
    // "Ctrl+click a file"
    if (bare.toLowerCase().startsWith('ctrl+click')) return ['Ctrl+click'];
    return [bare];
  }

  // Contextual rows kept distinct so they can be allowlisted without hiding Enter.
  if (cell.contains('on a commit')) return ['Enter on commit'];
  if (cell.contains('on a remote') || cell.trimLeft().startsWith('branch in the list')) {
    return cell.contains('Enter') || cell.contains('`Enter`') ? ['Enter on remote'] : const [];
  }
  if (railGi) return ['gi (rail)'];

  // `Left` alone on Start screen / Settings page → rail (allowlist).
  // Detected by caller via section if needed; here mark bare Left after Tab rows? Skip — use allow.

  final out = <String>[];
  for (final r in raw) {
    if (r == 'Shift+Up/Down') {
      out.addAll(['Shift+Up', 'Shift+Down']);
      continue;
    }
    // `1 2 3` / `f x d` style inside one tick.
    if (r.contains(' ') && !r.contains('+') && RegExp(r'^[0-9A-Za-z ]+$').hasMatch(r)) {
      out.addAll(r.split(RegExp(r'\s+')).where((s) => s.isNotEmpty));
      continue;
    }
    out.add(r);
  }
  return out;
}

String canonicalize(String token) {
  final t = token.trim();
  if (planRangeAlias.containsKey(t)) return planRangeAlias[t]!;
  return aliases[t] ?? t;
}

/// Every Help chord, canonicalized (Security skipped).
Set<String> helpChords() {
  final out = <String>{};
  for (final (group, rows) in keyTable) {
    if (skipHelpGroups.contains(group)) continue;
    for (final (label, _) in rows) {
      for (final tok in tokensFromHelpLabel(label)) {
        out.add(canonicalize(tok));
      }
    }
  }
  return out;
}

/// Key cells under `### Keys` until the fold close (or next `###`).
Iterable<String> planKeyCells(String planMd) {
  final start = planMd.indexOf('### Keys');
  if (start < 0) {
    throw StateError('PLAN.md: ### Keys not found');
  }
  var end = planMd.indexOf('<!-- }}} -->', start);
  final next = planMd.indexOf('\n### ', start + 1);
  if (end < 0 || (next >= 0 && next < end)) end = next < 0 ? planMd.length : next;
  final section = planMd.substring(start, end);

  // Join continued table rows: a Key cell may be blank on wrap lines.
  final lines = section.split('\n');
  final cells = <String>[];
  final rowRe = RegExp(r'^\|\s*([^|]*)\|');
  String? pending;
  for (final line in lines) {
    final m = rowRe.firstMatch(line);
    if (m == null) continue;
    final cell = m.group(1)!.trimRight();
    final trimmed = cell.trim();
    if (trimmed == 'Key' || RegExp(r'^-+$').hasMatch(trimmed)) continue;
    if (trimmed.isEmpty) {
      // Continuation of the previous action column — ignore empty key cells.
      continue;
    }
    // "branch in the list" continues the Enter-on-remote row.
    if (pending != null && !trimmed.contains('`') && trimmed.startsWith('branch ')) {
      cells.add('$pending $trimmed');
      pending = null;
      continue;
    }
    if (trimmed.contains('`Enter`') && trimmed.contains('on a remote')) {
      pending = trimmed;
      continue;
    }
    pending = null;
    cells.add(trimmed);
  }
  return cells;
}

Set<String> planChords(String planMd) {
  final out = <String>{};
  for (final cell in planKeyCells(planMd)) {
    for (final tok in tokensFromPlanCell(cell)) {
      out.add(canonicalize(tok));
    }
  }
  // Bare Left to the rail appears twice; map extras for allowlist clarity.
  if (out.contains('Left') && planMd.contains('from the list, or the start of a field: the mode rail')) {
    out.add('Left (rail)');
  }
  return out;
}

class KeyDrift {
  KeyDrift({required this.helpOnly, required this.planOnly});

  final Set<String> helpOnly;
  final Set<String> planOnly;

  bool get isClean => helpOnly.isEmpty && planOnly.isEmpty;

  String message() {
    final buf = StringBuffer('Help keyTable vs PLAN.md Keys drift:');
    if (helpOnly.isNotEmpty) {
      buf.writeln();
      buf.writeln('  only in Help (${helpOnly.length}): ${helpOnly.toList()..sort()}');
    }
    if (planOnly.isNotEmpty) {
      buf.writeln();
      buf.writeln('  only in PLAN (${planOnly.length}): ${planOnly.toList()..sort()}');
    }
    return buf.toString();
  }
}

KeyDrift compareKeyDrift(String planMd) {
  final help = helpChords();
  final plan = planChords(planMd);
  return KeyDrift(
    helpOnly: help.difference(plan).difference(allowHelpOnly),
    planOnly: plan.difference(help).difference(allowPlanOnly),
  );
}
