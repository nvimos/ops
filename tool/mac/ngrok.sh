#!/usr/bin/env bash
# SSH into the Mac from anywhere: an ngrok TCP endpoint to port 22, run at boot as a LaunchDaemon,
# like sshd. The address (tcp://N.tcp.<region>.ngrok.io:<port>) is temporary: it changes whenever
# the service restarts. Run again, it does nothing but print the address. From Windows:
# make mac-ngrok, which installs tool/mac/bin first (ngrok-url is used here) and pipes this file to
# `ssh <host> bash -s -- [<authtoken>]`. Needs passwordless sudo for the service.
#   <authtoken>  the ngrok account's authtoken; needed once, kept in the config below (mode 600)
# A TCP endpoint on ngrok's free plan needs a payment method on the account (no charge).
# Prints one line per thing it changed, then the ssh command for the current address.
set -euo pipefail
export PATH=$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH

label=com.ngrok.ssh
plist=/Library/LaunchDaemons/$label.plist
log=/Library/Logs/ngrok-ssh.log
conf=$HOME/.config/ngrok/ssh.yml
user=$(id -un)

say() { printf '%9s %s\n' "$1" "$2"; }

if ! command -v ngrok >/dev/null; then
  brew install -q --cask ngrok </dev/null >/dev/null
  say installed "ngrok $(ngrok version </dev/null | awk '{print $NF}')"
fi
bin=$(command -v ngrok)

token=${1:-}
if [ -z "$token" ] && [ -e "$conf" ]; then
  token=$(awk '$1 == "authtoken:" { print $2 }' "$conf")
fi
if [ -z "$token" ]; then
  echo "no ngrok authtoken: make mac-ngrok with NGROK_AUTHTOKEN set (dashboard.ngrok.com, Your Authtoken)" >&2
  exit 2
fi

# The endpoint: a random TCP address in front of the local sshd. The web inspector on :4040 stays
# local; ngrok-url reads the address from its API.
mkdir -p "$(dirname "$conf")"
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
cat > "$tmp" <<EOF
version: "3"
agent:
  authtoken: $token
  web_addr: 127.0.0.1:4040
endpoints:
  - name: ssh
    url: tcp://
    upstream:
      url: 22
EOF
"$bin" config check --config "$tmp" >/dev/null
changed=0
if ! cmp -s "$tmp" "$conf"; then
  install -m 600 "$tmp" "$conf"
  say wrote "$conf"
  changed=1
fi

# The service: at boot, before anyone logs in, restarted when it stops (ngrok reconnects itself
# when the network drops; a restart gets a new address).
cat > "$tmp" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>$bin</string><string>start</string><string>--all</string>
    <string>--config</string><string>$conf</string>
    <string>--log</string><string>stdout</string><string>--log-format</string><string>logfmt</string>
  </array>
  <key>UserName</key><string>$user</string>
  <key>GroupName</key><string>staff</string>
  <key>EnvironmentVariables</key>
  <dict><key>HOME</key><string>$HOME</string></dict>
  <key>WorkingDirectory</key><string>$HOME</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>30</integer>
  <key>StandardOutPath</key><string>$log</string>
  <key>StandardErrorPath</key><string>$log</string>
</dict>
</plist>
EOF
if ! sudo cmp -s "$tmp" "$plist"; then
  sudo install -m 644 -o root -g wheel "$tmp" "$plist"
  sudo touch "$log" && sudo chown "$user:staff" "$log"
  changed=1
fi
if ! sudo launchctl print "system/$label" >/dev/null 2>&1; then
  sudo launchctl bootstrap system "$plist"
  say started "ngrok ssh endpoint as $user"
elif [ $changed = 1 ]; then
  sudo launchctl bootout "system/$label" 2>/dev/null || true
  sleep 1
  sudo launchctl bootstrap system "$plist"
  say restarted "ngrok ssh endpoint as $user"
fi

for _ in $(seq 20); do ngrok-url >/dev/null 2>&1 && break; sleep 1; done
if ! addr=$(ngrok-url 2>/dev/null); then
  echo "ngrok has no endpoint yet; last log lines ($log):" >&2
  tail -5 "$log" >&2
  exit 1
fi
say address "$addr"
