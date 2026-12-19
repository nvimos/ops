#!/bin/sh
# Record delegations as nvimos-away-team does: one prompt archive per spawn in .prompts/, one
# row per attempt in the delegation log (away-progress.md). The scripts write both, agents never
# do; archiving is automatic and unconditional.
#   . tool/away/record.sh
#   f=$(rec_prompt <role> <model> <slug> <prompt file>)      -> .prompts/<ymd-hm>-<model>-<slug>.md
#   rec_done "$f" <role> <model> <result> [final message file] [session]
rec_prompt() { # role model slug promptfile
  mkdir -p .prompts
  short=$(echo "$2" | sed 's#.*/##')
  f=.prompts/$(date +%Y-%m-%d-%H%M)-$short-$3.md
  n=1; while [ -e "$f" ]; do n=$((n+1)); f=.prompts/$(date +%Y-%m-%d-%H%M)-$short-$3-$n.md; done
  { printf '# Prompt: %s (%s, %s)\n\nSpawned %s by tool/away (away-resume), model `%s`.\n\n## Task prompt\n\n' \
      "$3" "$1" "$short" "$(date '+%F %H:%M')" "$2"
    cat "$4"; printf '\n'; } > "$f"
  echo "$f"
}
rec_done() { # file role model result [final message file] [session]
  f=$1
  if [ -n "$5" ] && [ -f "$5" ]; then
    { printf '\n## Final message\n\n'; sed 's/\x1b\[[0-9;]*m//g' "$5"; } >> "$f"
  fi
  [ -f away-progress.md ] || printf '# Away progress (Ops, release26-final-spring)\n\n## Delegation log\n\nEvery spawn and every failed attempt gets a row; the scripts in tool/away write it. A failed attempt\nis followed by the next model of the chain (own row).\n\n| When | Role | Model | Session | Result |\n|---|---|---|---|---|\n' > away-progress.md
  printf '| %s | %s | `%s` | %s | %s (`%s`) |\n' "$(date '+%F %H:%M')" "$2" "$3" "${6:-away-resume}" "$4" "$f" >> away-progress.md
}
