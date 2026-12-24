<#
.SYNOPSIS
  Build the rebuilt per-user NSIS installer from work/slim-final.
.DESCRIPTION
  Copies the slimmed tree into an ignored staging directory, runs makensis on
  installer/vivokit.nsi, and writes work/dist/vivokit-setup-<ver>-slim.exe.
  Existing generated stage/output require -Force.
#>
[CmdletBinding()]
param(
    [string]$InputDir = (Join-Path $PSScriptRoot '..\work\slim-final'),
    [string]$StageDir = (Join-Path $PSScriptRoot '..\work\nsis-stage'),
    [string]$OutFile = (Join-Path $PSScriptRoot '..\work\dist\vivokit-setup-7.2.1.0-slim.exe'),
    [string]$Nsi = (Join-Path $PSScriptRoot '..\installer\vivokit.nsi'),
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$InputDir = [System.IO.Path]::GetFullPath($InputDir)
$StageDir = [System.IO.Path]::GetFullPath($StageDir)
$OutFile = [System.IO.Path]::GetFullPath($OutFile)
$Nsi = [System.IO.Path]::GetFullPath($Nsi)

if (-not (Test-Path -LiteralPath $InputDir)) { throw "Input directory not found: $InputDir (run scripts/apply-slim.ps1 -Apply and scripts/repack-app.mjs first)" }
if (-not (Test-Path -LiteralPath (Join-Path $InputDir 'pcsuite.exe'))) { throw "pcsuite.exe missing in $InputDir" }
if (-not (Test-Path -LiteralPath (Join-Path $InputDir 'resources\app.asar'))) { throw "resources\app.asar missing in $InputDir" }
if (-not (Test-Path -LiteralPath $Nsi)) { throw "NSIS script not found: $Nsi" }

$node = (Get-Command node -ErrorAction Stop).Source
& $node (Join-Path $repo 'scripts\asar.mjs') verify (Join-Path $InputDir 'resources\app.asar')
if ($LASTEXITCODE -ne 0) { throw 'Repacked ASAR verification failed; refusing to build installer.' }

$makensis = (Get-Command makensis -ErrorAction SilentlyContinue).Source
if (-not $makensis) { throw 'makensis (NSIS 3.x) not found on PATH. Install with: scoop install nsis' }

if (Test-Path -LiteralPath $StageDir) {
    if (@(Get-ChildItem -LiteralPath $StageDir -Force).Count -gt 0) {
        if (-not $Force) { throw "Stage dir is not empty: $StageDir (use -Force to replace generated stage)" }
        Write-Host "Removing previous generated NSIS stage: $StageDir"
        Remove-Item -LiteralPath $StageDir -Recurse -Force
    }
}
New-Item -ItemType Directory -Force -Path $StageDir | Out-Null
Copy-Item -Path (Join-Path $InputDir '*') -Destination $StageDir -Recurse -Force

if (Test-Path -LiteralPath $OutFile) {
    if (-not $Force) { throw "Output exists: $OutFile (use -Force to overwrite)" }
    Remove-Item -LiteralPath $OutFile -Force
}
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $OutFile) | Out-Null

# Ensure the NSIS source is UTF-8 with BOM for Unicode True.
$nsiText = Get-Content -LiteralPath $Nsi -Raw -Encoding UTF8
$nsiBom = Join-Path $StageDir '..\vivokit-bom.nsi'
[System.IO.File]::WriteAllText($nsiBom, $nsiText, [System.Text.UTF8Encoding]::new($true))

$files = Get-ChildItem -LiteralPath $StageDir -Recurse -File
$bytes = ($files | Measure-Object Length -Sum).Sum
Write-Host ("Packaging {0} files, {1:N1} MiB from {2}" -f $files.Count, ($bytes / 1MB), $InputDir)

& $makensis /V2 "/DSRC_DIR=$StageDir" "/DOUT_FILE=$OutFile" $nsiBom
if ($LASTEXITCODE -ne 0) { throw "makensis failed with exit code $LASTEXITCODE" }

$out = Get-Item -LiteralPath $OutFile
$hash = (Get-FileHash -LiteralPath $OutFile -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host ("Built installer: {0} ({1:N1} MiB)" -f $out.FullName, ($out.Length / 1MB))
Write-Host "SHA-256: $hash"
