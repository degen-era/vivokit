<#
.SYNOPSIS
  Verify that a local installer matches the hash pinned in slim/manifest.json.
.DESCRIPTION
  Read-only. Does not modify the installer or any other file.
#>
[CmdletBinding()]
param(
    [string]$Installer,
    [string]$Manifest = (Join-Path $PSScriptRoot '..\slim\manifest.json')
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Manifest)) { throw "Manifest not found: $Manifest" }
$m = Get-Content -LiteralPath $Manifest -Raw -Encoding UTF8 | ConvertFrom-Json
if (-not $Installer) {
    $Installer = Join-Path (Join-Path $PSScriptRoot '..') $m.source.installer
}
if (-not (Test-Path -LiteralPath $Installer)) {
    throw "Installer not found: $Installer (place your legally obtained CN installer there)"
}
$item = Get-Item -LiteralPath $Installer
$hash = (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
$expected = $m.source.sha256.ToLowerInvariant()
Write-Host "Installer : $($item.FullName)"
Write-Host "Size      : $($item.Length) bytes"
Write-Host "SHA-256   : $hash"
Write-Host "Expected  : $expected"
if ($hash -ne $expected) {
    throw "Installer hash mismatch (got $hash, expected $expected). Refusing to continue."
}
Write-Host 'OK: installer matches the pinned CN 7.2.1.0 baseline.'
