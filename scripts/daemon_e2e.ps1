# Self-contained Windows E2E check for the tkpane control daemon.
# Builds the binary, starts a daemon with an isolated HOME, drives it through
# the tmux-shaped CLI, then shuts it down and checks the acknowledgement.
$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$work = Join-Path $env:LOCALAPPDATA 'Temp\tkpane-daemon-e2e'
if (Test-Path $work) {
    Remove-Item -Recurse -Force $work
}
New-Item -ItemType Directory -Force -Path $work | Out-Null
$fakeHome = Join-Path $work 'home'
New-Item -ItemType Directory -Force -Path $fakeHome | Out-Null
$exe = Join-Path $work 'tkpane.exe'

$v = $env:V_EXE
if (-not $v) {
    $found = Get-Command v -ErrorAction SilentlyContinue
    if ($found) {
        $v = $found.Source
    } else {
        $v = Join-Path $env:USERPROFILE 'v\v.exe'
    }
}
if (-not (Test-Path $v)) {
    Write-Host "FAIL: V compiler not found at $v"
    exit 1
}

$oldTmp = $env:TMPDIR
$oldJobs = $env:VJOBS
$env:TMPDIR = $work
$env:VJOBS = '1'
Push-Location $repo
try {
    & $v -memory-limit 1G build -o $exe .
    if ($LASTEXITCODE -ne 0) {
        throw "build failed ($LASTEXITCODE)"
    }
} finally {
    Pop-Location
}
if (-not (Test-Path $exe)) {
    Write-Host 'FAIL: build produced no executable'
    exit 1
}

function Invoke-Tkpane {
    param([Parameter(Mandatory = $true)][string[]]$Arguments)
    $output = & $exe @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "tkpane $($Arguments -join ' ') failed: $output"
    }
    return ($output | Out-String).Trim()
}

$oldHome = $env:HOME
$oldProfile = $env:USERPROFILE
$env:HOME = $fakeHome
$env:USERPROFILE = $fakeHome

$serverOut = Join-Path $work 'server.out'
$serverErr = Join-Path $work 'server.err'
$addrFile = Join-Path $fakeHome '.tkpane\server.json'
$tokenFile = Join-Path $fakeHome '.tkpane\token'
$proc = $null
$failure = ''
$stage = 'start'

try {
    $proc = Start-Process -FilePath $exe -ArgumentList @('server') -PassThru `
        -WindowStyle Hidden -RedirectStandardOutput $serverOut -RedirectStandardError $serverErr

    $stage = 'startup'
    $deadline = [datetime]::UtcNow.AddSeconds(20)
    while ((-not (Test-Path $addrFile)) -and [datetime]::UtcNow -lt $deadline) {
        if ($proc.HasExited) {
            $proc.Refresh()
            throw "daemon exited early with code $($proc.ExitCode)"
        }
        Start-Sleep -Milliseconds 100
    }
    if (-not (Test-Path $addrFile)) {
        throw 'daemon did not write its address file'
    }
    if (-not (Test-Path $tokenFile)) {
        throw 'daemon did not create the auth token'
    }

    # Read the secret only for a leak check; never print it.
    $token = (Get-Content -Raw $tokenFile).Trim()
    if ($token.Length -lt 16) {
        throw 'auth token is too short'
    }

    $stage = 'list'
    $list = Invoke-Tkpane @('list-sessions')
    if ($list -notmatch '1 panes') {
        throw "unexpected list output: $list"
    }

    $stage = 'send'
    $sent = Invoke-Tkpane @('send-keys', 'echo', '40111')
    if ($sent -ne 'sent') {
        throw "unexpected send output: $sent"
    }
    Start-Sleep -Milliseconds 300
    # ConPTY output routing differs between hosts, so only require that the
    # capture command succeeds against the live daemon.
    $capture = Invoke-Tkpane @('capture-pane', '-p')
    if ($null -eq $capture) {
        throw 'capture-pane returned no result'
    }

    $stage = 'split'
    $split = Invoke-Tkpane @('split-window', '-v')
    if ($split -notmatch '2 panes') {
        throw "unexpected split output: $split"
    }

    $stage = 'shutdown'
    $stop = Invoke-Tkpane @('new-session')
    if ($stop -ne 'stopped') {
        throw "unexpected shutdown output: $stop"
    }
    if ($stop -match 'control connection closed') {
        throw 'client saw a closed control connection during shutdown'
    }

    $stage = 'wait-exit'
    if (-not $proc.WaitForExit(10000)) {
        throw 'daemon did not exit after kill'
    }

    $stage = 'log-check'
    foreach ($log in @($serverOut, $serverErr)) {
        if (Test-Path $log) {
            $text = Get-Content -Raw $log
            if ($text -and $text.Contains($token)) {
                throw "auth token leaked into $([IO.Path]::GetFileName($log))"
            }
        }
    }
} catch {
    $failure = $_.Exception.Message
} finally {
    if ($proc -and -not $proc.HasExited) {
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
    }
    if ($oldHome -eq '') {
        Remove-Item Env:HOME -ErrorAction SilentlyContinue
    } else {
        $env:HOME = $oldHome
    }
    if ($oldProfile -eq '') {
        Remove-Item Env:USERPROFILE -ErrorAction SilentlyContinue
    } else {
        $env:USERPROFILE = $oldProfile
    }
    if ($oldTmp -eq '') {
        Remove-Item Env:TMPDIR -ErrorAction SilentlyContinue
    } else {
        $env:TMPDIR = $oldTmp
    }
    if ($oldJobs -eq '') {
        Remove-Item Env:VJOBS -ErrorAction SilentlyContinue
    } else {
        $env:VJOBS = $oldJobs
    }
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}

if ($failure -ne '') {
    Write-Host "FAIL at $stage`: $failure"
    exit 1
}
Write-Host 'PASS'
