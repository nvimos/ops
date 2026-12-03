#!/usr/bin/env bash
# Local models on the Mac runner: Ollama as a boot service, the models, their context variants, the
# names cli and code, and OpenCode on them. Run again, it does nothing. From Windows: make mac-ollama,
# which installs tool/mac/bin first (ollama-ctx is used here) and pipes this file to
# `ssh <host> bash -s -- [<user>]`. Needs passwordless sudo for the service.
#   <user>   the account the service runs as; its ~/.ollama holds the models. Default: the user the
#            installed service already runs as, else the SSH user
# Prints one line per thing it changed.
set -euo pipefail
export PATH=$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH

models=(gemma4:e4b qwen3.5:9b gemma4:12b)
aliases=(cli=gemma4:e4b-64k code=qwen3.5:9b-64k)  # name=model; macOS's bash 3.2 has no maps
default=ollama/cli
label=com.ollama.serve
plist=/Library/LaunchDaemons/$label.plist
log=/Library/Logs/ollama.log

say() { printf '%9s %s\n' "$1" "$2"; }

if ! command -v ollama >/dev/null; then
  brew install -q ollama </dev/null >/dev/null
  say installed "ollama $(ollama --version </dev/null 2>/dev/null | awk '{print $NF}')"
fi
bin=$(command -v ollama)

user=${1:-}
if [ -z "$user" ] && [ -e "$plist" ]; then
  user=$(plutil -extract UserName raw "$plist" 2>/dev/null || true)
fi
user=${user:-$(id -un)}
home=$(dscl . -read "/Users/$user" NFSHomeDirectory | awk '{print $2}')

# The service: at boot, before anyone logs in, restarted when it stops. The same settings as
# Homebrew's own agent (flash attention, a q8 KV cache), which it replaces.
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
cat > "$tmp" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array><string>$bin</string><string>serve</string></array>
  <key>UserName</key><string>$user</string>
  <key>GroupName</key><string>staff</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>HOME</key><string>$home</string>
    <key>OLLAMA_HOST</key><string>127.0.0.1:11434</string>
    <key>OLLAMA_FLASH_ATTENTION</key><string>1</string>
    <key>OLLAMA_KV_CACHE_TYPE</key><string>q8_0</string>
  </dict>
  <key>WorkingDirectory</key><string>$home</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$log</string>
  <key>StandardErrorPath</key><string>$log</string>
</dict>
</plist>
EOF

agent=$home/Library/LaunchAgents/homebrew.mxcl.ollama.plist
for a in "$home/Library/LaunchAgents/sh.brew.ollama.plist" "$agent"; do
  if sudo test -e "$a"; then
    sudo launchctl bootout "gui/$(id -u "$user")/$(basename "$a" .plist)" 2>/dev/null || true
    sudo mv "$a" "$a.disabled-by-launchdaemon"
    say disabled "Homebrew's agent $(basename "$a")"
  fi
done

changed=0
if ! sudo cmp -s "$tmp" "$plist"; then
  sudo install -m 644 -o root -g wheel "$tmp" "$plist"
  sudo touch "$log" && sudo chown "$user:staff" "$log"
  changed=1
fi
if ! sudo launchctl print "system/$label" >/dev/null 2>&1; then
  sudo launchctl bootstrap system "$plist"
  say started "ollama serve as $user"
elif [ $changed = 1 ]; then
  sudo launchctl bootout "system/$label" 2>/dev/null || true
  sleep 1
  sudo launchctl bootstrap system "$plist"
  say restarted "ollama serve as $user"
fi
for _ in $(seq 30); do curl -sf -m 2 localhost:11434/api/version >/dev/null && break; sleep 1; done
curl -sf -m 2 localhost:11434/api/version >/dev/null || { echo "ollama does not answer on :11434" >&2; exit 1; }

have() { ollama list </dev/null | awk 'NR > 1 { print $1, $2 }'; }
id_of() { have | awk -v m="$1" '$1 == m || $1 == m ":latest" { print $2 }'; }

for m in "${models[@]}"; do
  if [ -z "$(id_of "$m")" ]; then
    ollama pull "$m" </dev/null >/dev/null 2>&1
    say pulled "$m"
  fi
done

ollama-ctx

for pair in "${aliases[@]}"; do
  a=${pair%%=*} src=${pair#*=}
  if [ "$(id_of "$a")" != "$(id_of "$src")" ]; then
    ollama cp "$src" "$a" </dev/null >/dev/null
    say copied "$src to $a"
  fi
done

if [ ! -x "$HOME/.local/bin/opencode" ]; then
  command -v npm >/dev/null || brew install -q node </dev/null >/dev/null
  npm install -g -s --prefix "$HOME/.local" opencode-ai </dev/null >/dev/null 2>&1
  say installed "opencode $(opencode --version </dev/null 2>/dev/null)"
fi

# OpenCode's config: every context variant and the two names, cli the default.
conf=$HOME/.config/opencode/opencode.json
mkdir -p "$(dirname "$conf")"
have | awk '{print $1}' | /usr/bin/python3 -c '
import json, re, sys
default, conf = sys.argv[1], sys.argv[2]
names = {"gemma4:12b": "Gemma 4 12B", "gemma4:e4b": "Gemma 4 E4B", "qwen3.5:9b": "Qwen3.5 9B"}
aliases = dict(a.split("=") for a in sys.argv[3:])
models = {}
for n in sorted(l.strip().removesuffix(":latest") for l in sys.stdin if l.strip()):
    if n in aliases:
        base, k = aliases[n].rsplit("-", 1)
        models[n] = {"name": f"{n}: {names.get(base, base)}, {k} context"}
    elif re.search(r"-\d+k$", n):
        base, k = n.rsplit("-", 1)
        models[n] = {"name": f"{names.get(base, base)}, {k} context (local)"}
cfg = {
    "$schema": "https://opencode.ai/config.json",
    "provider": {"ollama": {
        "npm": "@ai-sdk/openai-compatible",
        "name": "Ollama (local)",
        "options": {"baseURL": "http://localhost:11434/v1"},
        "models": models,
    }},
    "model": default,
}
new = json.dumps(cfg, indent=2) + "\n"
try:
    old = open(conf).read()
except FileNotFoundError:
    old = None
if old != new:
    open(conf, "w").write(new)
    print("%9s %s" % ("wrote", conf))
' "$default" "$conf" "${aliases[@]}"
