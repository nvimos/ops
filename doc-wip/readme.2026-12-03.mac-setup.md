# The Mac (`ssh m1`): Homebrew packages and sudo

Read from the Mac on 2026-12-03: macOS 27.2.1, Homebrew 7.0.19, user `jaro`, host `fhmb02-4`.

## Install

Everything installed on purpose, formulae and casks, latest versions (`brew install` takes casks by
name too):

```sh
brew install btop duf fd gh git jq mint neovide node ollama powershell ripgrep speedtest-go tmux tree tree-sitter-cli font-jetbrains-mono-nerd-font font-terminess-ttf-nerd-font ngrok
```

## Homebrew

Installed on purpose (`brew leaves`), with versions:

| formula         | version |
|-----------------|---------|
| btop            | 1.4.8   |
| duf             | 0.9.1   |
| fd              | 10.5.2  |
| gh              | 2.106.0 |
| git             | 2.56.1  |
| jq              | 1.8.2   |
| mint            | 0.18.0  |
| neovide         | 0.17.6  |
| node            | 26.14.0 |
| ollama          | 0.40.18 |
| powershell      | 7.7.0   |
| ripgrep         | 16.0.0  |
| speedtest-go    | 1.8.3   |
| tmux            | 3.8     |
| tree            | 2.3.2   |
| tree-sitter-cli | 0.27.2  |

Casks:

| cask                          | version |
|-------------------------------|---------|
| font-jetbrains-mono-nerd-font | 3.5.1   |
| font-terminess-ttf-nerd-font  | 3.5.1   |
| ngrok                         | 3.39.13 |

No extra taps.

All 60 formulae, dependencies included:

abseil ada-url brotli btop c-ares ca-certificates dotnet duf fd fmt gettext gh git hdrhistogram_c
highway icu4c@79 jemalloc jq json-c libevent libffi libnghttp2 libunistring libuv llhttp lpeg luajit
luv lz4 merve mint mlx mlx-c mpdecimal nbytes ncurses neovide neovim node ollama oniguruma openssl@4
pcre2 powershell python@3.15 readline ripgrep simdjson simdutf speedtest-go sqlite tmux tree
tree-sitter tree-sitter-cli unibilium utf8proc uvwasi xz zstd

- Homebrew's `neovim` is only there as a dependency of `neovide`. The tests use `~/tools/nvim`
  (`make mac-bootstrap`), not this one.
- `ollama` is the formula, run as the boot LaunchDaemon `com.ollama.serve` (`make mac-ollama`).
- `ngrok` is the cask, run as `com.ngrok.ssh` (`make mac-ngrok`).

## sudo for `jaro`

`/etc/sudoers.d/jaro` (root:wheel, 0644, written 2026-12-03 13:48), one line:

```
jaro ALL=(ALL) NOPASSWD: ALL
```

- `/etc/sudoers` reads that folder (`#includedir /private/etc/sudoers.d`, line 64).
- `sudo -l` shows both rules for `jaro`: `(ALL) ALL` (admin group, password) and
  `(ALL) NOPASSWD: ALL` (the file above).
- `make mac-ollama` needs the passwordless one.

Recreating it on a reset Mac (asks for the password once; `visudo -c` checks the file):

```sh
echo 'jaro ALL=(ALL) NOPASSWD: ALL' | sudo tee /etc/sudoers.d/jaro >/dev/null
sudo chmod 0440 /etc/sudoers.d/jaro
sudo visudo -c
```

macOS doesn't insist on 0440 (today's file is 0644), but 0440 is sudo's usual mode.
