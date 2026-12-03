# The Mac runner (TASK-255, OpenSpec change ops-mac-runner): tests and builds on a Mac over SSH while
# work goes on here. bootstrap sets the Mac up (tool/mac/bootstrap.sh); a run pushes the commit to
# the bare repository there (remote `m1`) and runs tool/mac/run.sh on it. -Dirty takes the
# uncommitted changes too, as a temporary commit made with a scratch index: the checkout and the
# index stay as they are. A run's output is printed and saved to out/mac/<yyyy-mm-dd-HHMM>-<what>.txt.
param(
  [Parameter(Mandatory)][ValidateSet('bootstrap', 'snappy')][string]$What,
  [switch]$Dirty,
  [string]$MacHost = 'm1',
  [string]$Dir = 'ts',
  [string]$Remote = 'm1'
)
$ErrorActionPreference = 'Stop'

# The scripts go over stdin. pwsh ends piped text with CRLF, and bash on the Mac would run the CR as
# a command, so the Mac strips CRs before bash reads the script.
function Invoke-MacScript([string]$Path, [string[]]$ScriptArgs) {
  Get-Content -Raw $Path | ssh -o BatchMode=yes $MacHost "tr -d '\r' | bash -s -- $ScriptArgs"
}

function Set-MacRemote {
  $url = "${MacHost}:$Dir/ops.git"
  $now = git remote get-url $Remote 2>$null
  if (-not $now) { git remote add $Remote $url; '    added remote {0} {1}' -f $Remote, $url }
  elseif ($now -ne $url) { git remote set-url $Remote $url; '      set remote {0} {1}' -f $Remote, $url }
}

# HEAD, or with -Dirty a commit of the working tree on top of it, built in a scratch index.
function Get-RunCommit {
  $head = git rev-parse HEAD
  if (-not $Dirty) { return $head }
  $index = New-TemporaryFile
  try {
    Copy-Item (git rev-parse --git-path index) $index -Force
    $env:GIT_INDEX_FILE = $index
    git add -A
    $tree = git write-tree
  } finally {
    Remove-Item Env:GIT_INDEX_FILE -ErrorAction Ignore
    Remove-Item $index -ErrorAction Ignore
  }
  git commit-tree $tree -p $head -m 'mac-run: uncommitted changes'
}

if ($What -eq 'bootstrap') {
  Invoke-MacScript tool/mac/bootstrap.sh @($Dir)
  if ($LASTEXITCODE) { exit $LASTEXITCODE }
  Set-MacRemote
  exit 0
}

Set-MacRemote
$commit = Get-RunCommit
$branch = git rev-parse --abbrev-ref HEAD
$ref = "refs/heads/mac-run/$branch$(if ($Dirty) { '-dirty' })"
git push -q --force $Remote "${commit}:$ref"
if ($LASTEXITCODE) { exit $LASTEXITCODE }

New-Item -ItemType Directory -Force out/mac | Out-Null
$log = 'out/mac/{0}-{1}.txt' -f (Get-Date -Format 'yyyy-MM-dd-HHmm'), $What
Invoke-MacScript tool/mac/run.sh @($commit, $What, $Dir) 2>&1 | Tee-Object -FilePath $log
$code = $LASTEXITCODE
'   saved {0}' -f $log
exit $code
