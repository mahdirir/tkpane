# tm installer for Windows
# Usage:
#   powershell -c "irm https://raw.githubusercontent.com/mahdirir/tm/main/install.ps1 | iex"
#   $env:TM_VERSION = 'v0.1.0'; irm ... | iex
#   $env:TM_INSTALL = 'C:\tools\tm'; irm ... | iex

$ErrorActionPreference = 'Stop'

$arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
if ($arch -eq 'arm64') {
    throw 'tm: Windows arm64 is not shipped as a prebuilt binary yet; build from source.'
}

$version = if ($env:TM_VERSION) { $env:TM_VERSION } else { 'latest' }
if ($version -eq 'latest') {
    $url = "https://github.com/mahdirir/tm/releases/latest/download/tm-windows-$arch.exe"
} else {
    $url = "https://github.com/mahdirir/tm/releases/download/$version/tm-windows-$arch.exe"
}

$installDir = if ($env:TM_INSTALL) { $env:TM_INSTALL } else { Join-Path $env:USERPROFILE '.tm\bin' }
New-Item -ItemType Directory -Force -Path $installDir | Out-Null
$dest = Join-Path $installDir 'tm.exe'

Write-Host "Downloading tm from $url..."
Invoke-WebRequest -Uri $url -OutFile $dest

Write-Host "Installed tm to $dest"
if (-not (($env:PATH -split ';') -contains $installDir)) {
    Write-Host "Add it to your PATH:  `$env:PATH = `"$installDir;`$env:PATH`""
}
