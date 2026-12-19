#!/bin/sh
# Open, unblocked boxes at column 0 of away-tasks.md, as away reads them.
# usage: sh tool/away/remaining.sh [tasks file]
f=${1:-away-tasks.md}
[ -f "$f" ] || { echo "no $f" >&2; exit 1; }
n=$(grep '^- \[ \]' "$f" | grep -vc '(blocked:')
if [ "$n" -gt 0 ]; then echo "remaining work = yes [count=$n]"; else echo "remaining work = no [count=0]"; fi
