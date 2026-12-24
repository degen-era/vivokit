<#
.SYNOPSIS
  Read-only size audit of an unpacked package (CN 7.2.1.0 baseline).
.DESCRIPTION
  Prints top-level directory sizes, largest files, unpacked extension totals and
  ASAR module size groups. Writes nothing unless -OutFile is given.
#>
[CmdletBinding()]
param(
    [string]$Root = (Join-Path $PSScriptRoot '..\work\cn-7.2.1.0'),
    [string]$OutFile
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Root)) { throw "Unpacked root not found: $Root (run scripts/unpack.ps1 first)" }
$rootFull = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\', '/')
$asarScript = Join-Path $PSScriptRoot 'asar.mjs'
$lines = [System.Collections.Generic.List[string]]::new()
function Out([string]$s = '') { $lines.Add($s) }

Out '# Audit: vivo办公套件 7.2.1.0-cn'
Out ''
Out '## Top-level directories'
Out ''
Out '| Directory | Size (MiB) | Files |'
Out '|---|---:|---:|'
$topDirs = Get-ChildItem -LiteralPath $rootFull -Directory | ForEach-Object {
    $m = Get-ChildItem -LiteralPath $_.FullName -Recurse -File -Force | Measure-Object Length -Sum
    [pscustomobject]@{ Name = $_.Name; MiB = [math]::Round($m.Sum / 1MB, 1); Count = $m.Count }
} | Sort-Object MiB -Descending
foreach ($d in $topDirs) { Out "| $($d.Name) | $($d.MiB) | $($d.Count) |" }

Out ''
Out '## Largest root files'
Out ''
Out '| File | Size (MiB) |'
Out '|---|---:|'
foreach ($f in Get-ChildItem -LiteralPath $rootFull -File | Sort-Object Length -Descending | Select-Object -First 15) {
    Out "| $($f.Name) | $([math]::Round($f.Length / 1MB, 1)) |"
}

Out ''
Out '## resources/app.asar.unpacked by extension'
Out ''
Out '| Extension | Size (MiB) | Files |'
Out '|---|---:|---:|'
$unpacked = Join-Path $rootFull 'resources\app.asar.unpacked'
if (Test-Path -LiteralPath $unpacked) {
    Get-ChildItem -LiteralPath $unpacked -Recurse -File | Group-Object Extension | ForEach-Object {
        [pscustomobject]@{ Ext = if ($_.Name) { $_.Name } else { '(none)' }; MiB = [math]::Round((($_.Group | Measure-Object Length -Sum).Sum) / 1MB, 1); Count = $_.Count }
    } | Sort-Object MiB -Descending | ForEach-Object { Out "| $($_.Ext) | $($_.MiB) | $($_.Count) |" }
}

foreach ($asarRel in @('resources\app.asar', 'vivoControl\resources\app.asar')) {
    $asar = Join-Path $rootFull $asarRel
    if (-not (Test-Path -LiteralPath $asar)) { continue }
    Out ''
    Out "## $asarRel (depth 2, header sizes include unpacked entries)"
    Out ''
    Out '```text'
    foreach ($l in (& node $asarScript stats $asar --depth 2)) { Out $l }
    Out '```'
}

$text = ($lines -join "`n") + "`n"
if ($OutFile) {
    $OutFile = [System.IO.Path]::GetFullPath($OutFile)
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $OutFile) | Out-Null
    Set-Content -LiteralPath $OutFile -Value $text -Encoding UTF8 -NoNewline
    Write-Host "Audit written to $OutFile"
} else {
    Write-Output $text
}
