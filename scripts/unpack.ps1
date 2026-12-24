<#
.SYNOPSIS
  Unpack the verified CN installer into the ignored work/ directory using 7-Zip.
.DESCRIPTION
  Refuses to overwrite a non-empty output directory unless -Force is passed.
  The source installer is never modified.
#>
[CmdletBinding()]
param(
    [string]$Installer,
    [string]$OutDir = (Join-Path $PSScriptRoot '..\work\cn-7.2.1.0'),
    [string]$Manifest = (Join-Path $PSScriptRoot '..\slim\manifest.json'),
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'verify-installer.ps1') -Installer $Installer -Manifest $Manifest

if (-not $Installer) {
    $m = Get-Content -LiteralPath $Manifest -Raw -Encoding UTF8 | ConvertFrom-Json
    $Installer = Join-Path (Join-Path $PSScriptRoot '..') $m.source.installer
}
$Installer = (Resolve-Path -LiteralPath $Installer).Path
$OutDir = [System.IO.Path]::GetFullPath($OutDir)
if ((Test-Path -LiteralPath $OutDir) -and @(Get-ChildItem -LiteralPath $OutDir -Force).Count -gt 0) {
    if (-not $Force) {
        Write-Error "Output directory is not empty: $OutDir (use -Force to overwrite; this deletes the existing work copy)"
        exit 1
    }
    Write-Host "Removing previous work copy: $OutDir"
    Remove-Item -LiteralPath $OutDir -Recurse -Force
}

$sevenZip = (Get-Command 7z -ErrorAction SilentlyContinue).Source
if (-not $sevenZip) { throw '7z (7-Zip) was not found on PATH.' }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$log = Join-Path (Split-Path $OutDir -Parent) 'unpack.log'
& $sevenZip x -y "-o$OutDir" $Installer *> $log
if ($LASTEXITCODE -ne 0) {
    Get-Content -LiteralPath $log -Tail 20
    throw "7z extraction failed with exit code $LASTEXITCODE"
}
$meta = [ordered]@{
    installer = (Split-Path $Installer -Leaf)
    installerSha256 = (Get-FileHash -LiteralPath $Installer -Algorithm SHA256).Hash.ToLowerInvariant()
    extractedAtUtc = (Get-Date).ToUniversalTime().ToString('o')
    files = @(Get-ChildItem -LiteralPath $OutDir -Recurse -File).Count
}
$metaPath = Join-Path $OutDir '.unpacked.json'
$meta | ConvertTo-Json | Set-Content -LiteralPath $metaPath -Encoding UTF8
Write-Host "Unpacked $($meta.files) files -> $OutDir"
Write-Host "Metadata: $metaPath (ignored by git)"
