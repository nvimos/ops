# The Mac runner (TASK-255, OpenSpec change ops-mac-runner): tests and builds on a Mac over SSH while
# work goes on here. bootstrap sets the Mac up (tool/mac/bootstrap.sh) and installs the Mac's own
# commands (tool/mac/bin) in ~/.local/bin; a run pushes the commit to the bare repository there
# (remote `m1`), the relay beside this checkout to the Mac's relay clone (remote `m1` there too), and
# runs tool/mac/run.sh on them. -Dirty takes the uncommitted changes of both too, as temporary commits
# made with a scratch index: the checkouts and the indexes stay as they are.
# Each local branch has its own place on the Mac: main runs in ~/<dir>/ops and ~/<dir>/relay, any
# other branch in ~/<dir>/wt/<branch>/{ops,relay} (worktrees made on its first run), so runs from
# two worktrees here don't step on each other. prune removes the places and mac-run refs of branches
# that are gone here. A run's output is printed and saved to out/mac/<yyyy-mm-dd-HHMM>-<what>.txt.
param(
  [Parameter(Mandatory)][ValidateSet('bootstrap', 'ollama', 'ngrok', 'ngrok-url', 'snappy', 'test', 'prune')][string]$What,
  [switch]$Dirty,
  [string]$Files = '',
  [string]$Timeout = '55s',
  [int]$Concurrency = 0, # 0: the Mac's physical cores (tool/mac/run.sh)
  [string]$OllamaUser = '',
  [string]$MacHost = 'm1',
  [string]$Dir = 'ts',
  [string]$Remote = 'm1',
  [string]$Relay = '../nvimos-relay'
)
$ErrorActionPreference = 'Stop'

# The scripts go over stdin. pwsh ends piped text with CRLF, and bash on the Mac would run the CR as
# a command, so the Mac strips CRs before bash reads the script.
function Invoke-MacScript([string]$Path, [string[]]$ScriptArgs) {
  Get-Content -Raw $Path | ssh -o BatchMode=yes $MacHost "tr -d '\r' | bash -s -- $ScriptArgs"
}

# The Mac's own commands (tool/mac/bin: the Ollama helpers, cli and code) go to ~/.local/bin, which
# .zprofile puts on the PATH. A file is written only when it differs, and a line printed only then.
function Install-MacTools {
  foreach ($f in Get-ChildItem tool/mac/bin -File) {
    $dest = '~/.local/bin/{0}' -f $f.Name
    $cmd = "mkdir -p ~/.local/bin; t=`$(mktemp); tr -d '\r' > `$t; " +
      "if cmp -s `$t $dest; then rm `$t; else mv `$t $dest; chmod 755 $dest; printf '%9s %s\n' installed $dest; fi"
    Get-Content -Raw $f.FullName | ssh -o BatchMode=yes $MacHost $cmd
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
  }
  $line = 'export PATH="$HOME/.local/bin:$PATH"'
  ssh -o BatchMode=yes $MacHost "grep -qxF '$line' ~/.zprofile 2>/dev/null || { echo '$line' >> ~/.zprofile; printf '%9s %s\n' added '~/.local/bin to .zprofile'; }"
}

function Set-MacRemote([string]$Repo = '.', [string]$Path = 'ops.git') {
  $url = "${MacHost}:$Dir/$Path"
  $now = git -C $Repo remote get-url $Remote 2>$null
  if (-not $now) { git -C $Repo remote add $Remote $url; '    added remote {0} {1}' -f $Remote, $url }
  elseif ($now -ne $url) { git -C $Repo remote set-url $Remote $url; '      set remote {0} {1}' -f $Remote, $url }
}

# HEAD, or with -Dirty a commit of the working tree on top of it, built in a scratch index.
function Get-RunCommit([string]$Repo = '.') {
  $head = git -C $Repo rev-parse HEAD
  if (-not $Dirty -or -not (git -C $Repo status --porcelain)) { return $head }
  $index = New-TemporaryFile
  try {
    Copy-Item (git -C $Repo rev-parse --path-format=absolute --git-path index) $index -Force
    $env:GIT_INDEX_FILE = $index
    git -C $Repo add -A
    $tree = git -C $Repo write-tree
  } finally {
    Remove-Item Env:GIT_INDEX_FILE -ErrorAction Ignore
    Remove-Item $index -ErrorAction Ignore
  }
  git -C $Repo commit-tree $tree -p $head -m 'mac-run: uncommitted changes'
}

# The local branch names, folder-safe: a slash in a branch name would nest the Mac's folders.
function Get-Slot([string]$Branch) { $Branch -replace '[/\\]', '-' }

if ($What -eq 'bootstrap') {
  Invoke-MacScript tool/mac/bootstrap.sh @($Dir)
  if ($LASTEXITCODE) { exit $LASTEXITCODE }
  Install-MacTools
  Set-MacRemote
  exit 0
}

if ($What -eq 'ollama') {
  Install-MacTools
  Invoke-MacScript tool/mac/ollama.sh @($OllamaUser)
  exit $LASTEXITCODE
}

# The authtoken comes from $env:NGROK_AUTHTOKEN, only needed on the first run (the Mac keeps it).
if ($What -eq 'ngrok') {
  Install-MacTools
  Invoke-MacScript tool/mac/ngrok.sh @($env:NGROK_AUTHTOKEN)
  exit $LASTEXITCODE
}

if ($What -eq 'ngrok-url') {
  ssh -o BatchMode=yes $MacHost '~/.local/bin/ngrok-url'
  exit $LASTEXITCODE
}

# Every local branch of ops (from any worktree here) keeps its place; the rest go.
if ($What -eq 'prune') {
  $keep = @(git for-each-ref --format='%(refname:short)' refs/heads | ForEach-Object { Get-Slot $_ })
  Invoke-MacScript tool/mac/prune.sh (@($Dir) + $keep)
  exit $LASTEXITCODE
}

Set-MacRemote
$branch = git rev-parse --abbrev-ref HEAD
$slot = if ($branch -eq 'HEAD') { 'detached' } else { Get-Slot $branch }
$ref = "refs/heads/mac-run/$slot"
$commit = Get-RunCommit
git push -q --force $Remote "${commit}:$ref"
if ($LASTEXITCODE) { exit $LASTEXITCODE }

# The relay beside this checkout, as the tests here use it (uncommitted work too with -Dirty).
$relayCommit = '-'
if (Test-Path "$Relay/.git") {
  Set-MacRemote $Relay 'relay'
  $relayCommit = Get-RunCommit $Relay
  git -C $Relay push -q --force $Remote "${relayCommit}:$ref"
  if ($LASTEXITCODE) { exit $LASTEXITCODE }
}

New-Item -ItemType Directory -Force out/mac | Out-Null
$log = 'out/mac/{0}-{1}-{2}.txt' -f (Get-Date -Format 'yyyy-MM-dd-HHmmss'), $slot, $What
$runArgs = @($What, $Dir, $slot, $commit, $relayCommit, $Timeout, $Concurrency) + @(-split $Files)

# One line per start and per result in the main checkout's out/mac/runs.log, shared by every
# worktree here, so the runs of parallel work can be watched in one place.
$main = Split-Path (git rev-parse --path-format=absolute --git-common-dir)
$runs = Join-Path $main 'out/mac/runs.log'
New-Item -ItemType Directory -Force (Split-Path $runs) | Out-Null
$label = if ($Files) { '{0} {1}' -f $What, (@(-split $Files | ForEach-Object { Split-Path -Leaf $_ }) -join ' ') } else { "$What (all)" }
Add-Content $runs ('{0}  start {1} {2}' -f (Get-Date -Format 'HH:mm:ss'), $slot, $label)
$clock = [Diagnostics.Stopwatch]::StartNew()

Invoke-MacScript tool/mac/run.sh $runArgs 2>&1 | Tee-Object -FilePath $log
$code = $LASTEXITCODE
$counts = (Select-String -Path $log -Pattern '^\d+:\d+ (\+\d+(?: ~\d+)?(?: -\d+)?):' | Select-Object -Last 1).Matches.Groups[1].Value
Add-Content $runs ('{0} {1} {2} {3} {4}s {5}' -f (Get-Date -Format 'HH:mm:ss'), $(if ($code) { ' FAIL' } else { '   ok' }),
  $slot, $label, [int]$clock.Elapsed.TotalSeconds, $counts)
'   saved {0}' -f $log
exit $code
