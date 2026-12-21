# Task mode input filter

The filter box at the top of the Tasks mode list (`TaskBrowser.query`, set via
`TaskBrowser.setQuery`) narrows every view in the mode: tasks, changes, specs,
milestones, inbox and deadlines. Matching is case-insensitive and runs against
the item's search text (task: `id title labels`; change: `id title`; deadline:
`id title`; milestone: its name; spec: `capability requirement text`; inbox: task
/ change title plus reason).

The same matcher backs every mode's text filter (History, Settings, Add and Ignore,
Repos, Browse, the branch picker); only the text each mode searches differs.

## Where it lives

- `lib/tasks/browser.dart` — `TaskBrowser.query`, `_q`, `_matcher`, `setQuery`,
  `_matches`, `_matchesLower`.
- `lib/query_filter.dart` — the shared parser and matcher (`compileQueryMatcher`,
  `_QueryParser`, `_Or` / `_And` / `_Not` / `_Atom`, `_expandBraces`), used by every
  mode's text filter.

`setQuery` compiles the input once into `_matcher` and notifies listeners so the
cached rows rebuild. `compileQueryMatcher` trims and lowercases the query; items are
tested through `_matcher(text)` where `text` is already lowercased (by `_matches`, or
it is a `searchText`, which is built lowercased).

## Supported syntax

An empty query matches everything.

### Plain text

Any text without special syntax is a case-insensitive substring match:

```
bra
task-410
ops tasks
```

### Regular expressions

An atom that contains regex metacharacters (`[ ] { } | ^ $ + * ? \`) is compiled as a
case-insensitive `RegExp` and tested with `hasMatch` (so it matches anywhere in the
search text). Parentheses are boolean grouping (below), not regex: wrap a regex that
uses them in slashes.

```
TASK-40[7-9]
/TASK-41[0-3]/
foo|bar
```

Slashes delimit a regex literal and may contain spaces or parentheses; the closing
slash must end the atom (only flag letters may follow it), so `/a/b` stays a path:

```
/TASK-4(0[7-9]|1[0-3])/
```

### Brace ranges

Bash-style numeric ranges inside braces expand to an alternation:

```
TASK-{407..413}
```

becomes `TASK-(?:407|408|...|413)`. Numbers are zero-padded only when an endpoint is
zero-padded, to the widest padded endpoint's width (`{08..10}` -> `08|09|10`;
`{98..102}` stays unpadded). Descending and negative ranges work. Comma lists also
work: `{foo,bar}`. Non-numeric braces are left untouched and treated as regex.

A range with more than 10000 entries falls back to `\d+`; the span is checked before
anything is expanded, so a huge range returns at once.

### Glob wildcards

If a query contains `*` or `?` and no other regex metacharacters, it is treated
as a shell-style glob (`*` -> `.*`, `?` -> `.`); every other character is
escaped, so dots stay literal:

```
TASK-4*
*.md
task-?0?
```

A query that mixes wildcards with regex metacharacters (other than `.`) is
treated as a regex instead.

### Literal paths

An atom that reads as a path is a plain substring, never a pattern: a leading `/` that
does not close a regex (`/a/b`, `//srv/share`), a drive path (`c:/a/b`), or an atom with
two or more backslashes (`a\b\c`). So a path filter typed into Dirs, Repos or Add and
Ignore is not hijacked by its separators. A bare regex with two or more backslashes
needs the `/.../` form instead.

### Boolean composition

The keywords `OR`, `AND` and `NOT` (case-insensitive) and parentheses combine
sub-queries. Spaces inside one atom are part of the phrase searched as a substring
(`task 410` looks for those two words in that order); a keyword or a parenthesis
ends the phrase, and the pieces combine: `open task` is the phrase, `open AND task`
(or `open (task)`) finds both words in any order.

```
(TASK-40[7-9] OR TASK-41[0-3])
(TASK-407 AND open)
NOT done
(foo|bar)
(foo OR bar)
(foo AND bar)
```

Precedence, highest first: `NOT`, then `AND` (implicit AND between adjacent atoms is
also accepted), then `OR`. Parentheses override precedence. A dangling `OR` or `NOT`
(at the end, or before `)`) keeps the rest: `foo OR` is `foo`, `foo NOT` is `foo`.
Unbalanced parentheses are tolerated the same way.

## Fallback

Compiling is eager: an atom whose regex does not compile falls back to a literal
substring of that atom, and if compiling the query as a whole fails, the filter falls
back to a plain substring test on the trimmed, lowercased query — never throwing on
the first match. An empty query always matches everything.

## Examples for the reported case

To show tasks TASK-407 through TASK-413:

```
TASK-{407..413}
(TASK-40[7-9] OR TASK-41[0-3])
/TASK-4(0[7-9]|1[0-3])/
```