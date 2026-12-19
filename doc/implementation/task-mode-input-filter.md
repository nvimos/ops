# Task mode input filter

The filter box at the top of the Tasks mode list (`TaskBrowser.query`, set via
`TaskBrowser.setQuery`) narrows every view in the mode: tasks, changes, specs,
milestones, inbox and deadlines. Matching is case-insensitive and runs against
the item's search text (task: `id title labels`; change: `id title`; deadline:
`id title`; milestone: its name; spec: `capability requirement text`; inbox: task
/ change title plus reason).

## Where it lives

- `lib/tasks/browser.dart` — `TaskBrowser.query`, `_q`, `_matcher`, `setQuery`,
  `_matches`, `_matchesLower`.
- `lib/tasks/browser_query.dart` — the parser and matcher (`compileTaskQueryMatcher`,
  `_TaskQueryParser`, `_TqOr` / `_TqAnd` / `_TqNot` / `_TqAtom`,
  `_expandTaskBraces`).

`setQuery` lowercases the input, compiles it once into `_matcher`, and notifies
listeners so the cached rows rebuild. Items are tested through `_matcher(text)`
where `text` is already lowercased.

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

A query that contains regex metacharacters (`[ ] ( ) { } | ^ $ + * ? \`) or is
wrapped in slashes is compiled as a case-insensitive `RegExp` and tested with
`hasMatch` (so it matches anywhere in the search text):

```
TASK-40[7-9]
/TASK-41[0-3]/
TASK-4(0[7-9]|1[0-3])
foo|bar
```

Slashes delimit a regex literal and may contain spaces or parentheses:

```
/TASK-4(0[7-9]|1[0-3])/
```

### Brace ranges

Bash-style numeric ranges inside braces expand to an alternation:

```
TASK-{407..413}
```

becomes `TASK-(?:407|408|...|413)`. Width is preserved from the endpoints
(`{08..10}` -> `08|09|10`). Comma lists also work: `{foo,bar}`. Non-numeric
braces are left untouched and treated as regex.

Ranges larger than 10000 entries fall back to `\d+`.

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

### Boolean composition

The keywords `OR`, `AND` and `NOT` (case-insensitive) and parentheses combine
sub-queries. Whitespace separates an atom from a keyword; a multi-word phrase
such as `task 410` stays one atom unless a keyword or parenthesis follows:

```
(TASK-40[7-9] OR TASK-41[0-3])
(TASK-407 AND open)
NOT done
(foo|bar)
(foo OR bar)
(foo AND bar)
```

Precedence, highest first: `NOT`, then `AND` (implicit AND between adjacent
atoms is also accepted), then `OR`. Parentheses override precedence.

## Fallback

If a query cannot be compiled (for example an invalid regular expression), the
filter falls back to a plain case-insensitive substring contains test on the
lowercased query. An empty query always matches everything.

## Examples for the reported case

To show tasks TASK-407 through TASK-413:

```
TASK-{407..413}
(TASK-40[7-9] OR TASK-41[0-3])
TASK-4(0[7-9]|1[0-3])
```