<#
.SYNOPSIS
  Preview or stage a slimmed copy of an unpacked CN 7.2.1.0 tree.
.DESCRIPTION
  Never modifies the source tree. Without -Apply it is a read-only preview.
  With -Apply it copies all kept files to -OutDir and never deletes from the
  source. Overwriting a non-empty -OutDir additionally requires -Force.
  Only rules with status "approved" are applied; "pending" rules are reported
  for an explicit decision and are never applied automatically.
#>
[CmdletBinding()]
param(
    [string]$Root = (Join-Path $PSScriptRoot '..\work\cn-7.2.1.0'),
    [string]$Manifest = (Join-Path $PSScriptRoot '..\slim\manifest.json'),
    [string]$OutDir = (Join-Path $PSScriptRoot '..\work\build'),
    [switch]$Apply,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

function Convert-GlobToRegex([string]$glob) {
    $g = $glob -replace '\\', '/'
    $sb = [System.Text.StringBuilder]::new('^')
    $i = 0
    while ($i -lt $g.Length) {
        $c = $g[$i]
        if ($c -eq '*') {
            if ($i + 1 -lt $g.Length -and $g[$i + 1] -eq '*') {
                if ($i + 2 -lt $g.Length -and $g[$i + 2] -eq '/') {
                    [void]$sb.Append('(?:.*/)?'); $i += 3; continue
                }
                [void]$sb.Append('.*'); $i += 2; continue
            }
            [void]$sb.Append('[^/]*'); $i++; continue
        }
        if ($c -eq '?') { [void]$sb.Append('[^/]'); $i++; continue }
        [void]$sb.Append([regex]::Escape([string]$c)); $i++
    }
    [void]$sb.Append('$')
    return [regex]::new($sb.ToString(), [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
}

function Format-MiB([long]$bytes) { return ('{0:N1} MiB' -f ($bytes / 1MB)) }

if (-not (Test-Path -LiteralPath $Manifest)) { throw "Manifest not found: $Manifest" }
if (-not (Test-Path -LiteralPath $Root)) { throw "Unpacked root not found: $Root (run scripts/unpack.ps1 first)" }
$rootFull = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\', '/')
$m = Get-Content -LiteralPath $Manifest -Raw -Encoding UTF8 | ConvertFrom-Json

$allFiles = [System.Collections.Generic.List[object]]::new()
foreach ($f in Get-ChildItem -LiteralPath $rootFull -Recurse -File -Force) {
    $rel = $f.FullName.Substring($rootFull.Length + 1).Replace('\', '/')
    $allFiles.Add([pscustomobject]@{ Rel = $rel; Full = $f.FullName; Size = [long]$f.Length })
}
$sourceBytes = ($allFiles | Measure-Object Size -Sum).Sum

function Resolve-RuleMatches($rule) {
    $matched = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $target = $rule.target.Replace('\', '/').TrimEnd('/')
    if ($rule.action -eq 'remove') {
        if ($target -match '[*?]') {
            $rx = Convert-GlobToRegex $target
            foreach ($f in $allFiles) { if ($rx.IsMatch($f.Rel)) { [void]$matched.Add($f.Rel) } }
        } else {
            $abs = Join-Path $rootFull ($target.Replace('/', '\'))
            if (Test-Path -LiteralPath $abs -PathType Container) {
                $prefix = "$target/"
                foreach ($f in $allFiles) { if ($f.Rel.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { [void]$matched.Add($f.Rel) } }
            } elseif (Test-Path -LiteralPath $abs -PathType Leaf) {
                foreach ($f in $allFiles) { if ($f.Rel.Equals($target, [System.StringComparison]::OrdinalIgnoreCase)) { [void]$matched.Add($f.Rel) } }
            } else {
                return @{ Missing = $true; Files = $matched }
            }
        }
    } elseif ($rule.action -eq 'keep-only') {
        $abs = Join-Path $rootFull ($target.Replace('/', '\'))
        if (-not (Test-Path -LiteralPath $abs -PathType Container)) { return @{ Missing = $true; Files = $matched } }
        $prefix = "$target/"
        $keep = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($k in @($rule.keep)) { [void]$keep.Add([string]$k) }
        foreach ($f in $allFiles) {
            if ($f.Rel.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                $leaf = $f.Rel.Substring($prefix.Length)
                if (-not $leaf.Contains('/') -and -not $keep.Contains($leaf)) { [void]$matched.Add($f.Rel) }
            }
        }
    } else {
        throw "Unsupported rule action '$($rule.action)' in rule $($rule.id)"
    }
    return @{ Missing = $false; Files = $matched }
}

$approvedRemove = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$pendingRemove = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$rows = [System.Collections.Generic.List[object]]::new()
$missing = [System.Collections.Generic.List[string]]::new()

foreach ($rule in @($m.rules)) {
    $r = Resolve-RuleMatches $rule
    if ($r.Missing) {
        if ($rule.status -eq 'approved') { $missing.Add("$($rule.id) -> $($rule.target)") }
        $rows.Add([pscustomobject]@{ Id = $rule.id; Status = $rule.status; Action = $rule.action; Target = $rule.target; Count = 0; Bytes = 0; Missing = $true })
        continue
    }
    $bytes = 0L
    $targetSet = $null
    if ($rule.status -eq 'approved') { $targetSet = $approvedRemove }
    elseif ($rule.status -eq 'pending') { $targetSet = $pendingRemove }
    foreach ($rel in $r.Files) {
        if ($rel -eq '.unpacked.json') { continue }
        if ($null -ne $targetSet) {
            if ($targetSet.Add($rel)) {
                $f = $allFiles | Where-Object { $_.Rel -eq $rel } | Select-Object -First 1
                if ($f) { $bytes += $f.Size }
            }
        } else {
            $f = $allFiles | Where-Object { $_.Rel -eq $rel } | Select-Object -First 1
            if ($f) { $bytes += $f.Size }
        }
    }
    $rows.Add([pscustomobject]@{ Id = $rule.id; Status = $rule.status; Action = $rule.action; Target = $rule.target; Count = $r.Files.Count; Bytes = $bytes; Missing = $false })
}

if ($missing.Count -gt 0) {
    throw "Approved rules referenced missing paths (aborting instead of assuming empty):`n  $($missing -join "`n  ")"
}

$approvedBytes = 0L
foreach ($rel in $approvedRemove) { $approvedBytes += ($allFiles | Where-Object { $_.Rel -eq $rel } | Select-Object -First 1).Size }
$pendingBytes = 0L
foreach ($rel in $pendingRemove) { if (-not $approvedRemove.Contains($rel)) { $pendingBytes += ($allFiles | Where-Object { $_.Rel -eq $rel } | Select-Object -First 1).Size } }

Write-Host "Root    : $rootFull"
Write-Host "Manifest: $Manifest"
Write-Host ("Source  : {0} files, {1}" -f $allFiles.Count, (Format-MiB $sourceBytes))
Write-Host ''
Write-Host ('{0,-8} {1,-10} {2,-12} {3,8} {4,11}  {5}' -f 'STATUS', 'ACTION', 'TARGET', 'FILES', 'SIZE', 'ID')
foreach ($row in $rows) {
    $flag = if ($row.Missing) { ' (missing)' } else { '' }
    Write-Host ('{0,-8} {1,-10} {2,-12} {3,8} {4,11}  {5}{6}' -f $row.Status, $row.Action, $row.Target, $row.Count, (Format-MiB $row.Bytes), $row.Id, $flag)
}
Write-Host ''
Write-Host ("Approved removal: {0} files, {1} ({2:P1} of source)" -f $approvedRemove.Count, (Format-MiB $approvedBytes), ($approvedBytes / [math]::Max(1, $sourceBytes)))
Write-Host ("Pending (not applied): {0} files, {1}" -f @($pendingRemove | Where-Object { -not $approvedRemove.Contains($_) }).Count, (Format-MiB $pendingBytes))
Write-Host ("Estimated kept size after approved rules: {0}" -f (Format-MiB ($sourceBytes - $approvedBytes)))

if (-not $Apply) {
    Write-Host ''
    Write-Host 'PREVIEW ONLY. Re-run with -Apply to copy the kept tree into -OutDir.'
    Write-Host "Target output: $([System.IO.Path]::GetFullPath($OutDir))"
    exit 0
}

$outFull = [System.IO.Path]::GetFullPath($OutDir)
if ($outFull.Equals($rootFull, [System.StringComparison]::OrdinalIgnoreCase)) { throw 'OutDir must differ from Root.' }
if (Test-Path -LiteralPath $outFull) {
    $existing = @(Get-ChildItem -LiteralPath $outFull -Force)
    if ($existing.Count -gt 0) {
        if (-not $Force) { throw "Output directory is not empty: $outFull (pass -Force to replace the generated build copy)" }
        Write-Host "Removing previous generated build copy: $outFull"
        Remove-Item -LiteralPath $outFull -Recurse -Force
    }
}
New-Item -ItemType Directory -Force -Path $outFull | Out-Null

$copied = 0
$copiedBytes = 0L
foreach ($f in $allFiles) {
    if ($f.Rel -eq '.unpacked.json') { continue }
    if ($approvedRemove.Contains($f.Rel)) { continue }
    $dest = Join-Path $outFull ($f.Rel.Replace('/', '\'))
    $destDir = Split-Path -Parent $dest
    if (-not (Test-Path -LiteralPath $destDir)) { New-Item -ItemType Directory -Force -Path $destDir | Out-Null }
    Copy-Item -LiteralPath $f.Full -Destination $dest
    if ((Get-Item -LiteralPath $dest).Length -ne $f.Size) { throw "Size mismatch after copy: $($f.Rel)" }
    $copied++
    $copiedBytes += $f.Size
}
$report = [ordered]@{
    schema = 1
    generatedAtUtc = (Get-Date).ToUniversalTime().ToString('o')
    sourceRoot = $rootFull
    sourceFiles = $allFiles.Count
    sourceBytes = $sourceBytes
    copiedFiles = $copied
    copiedBytes = $copiedBytes
    removedApproved = @($approvedRemove | Sort-Object)
    pendingNotApplied = @($pendingRemove | Where-Object { -not $approvedRemove.Contains($_) } | Sort-Object)
}
$reportPath = "$outFull.slim-report.json"
$report | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $reportPath -Encoding UTF8
Write-Host ''
Write-Host ("APPLIED: copied {0} files, {1} -> {2}" -f $copied, (Format-MiB $copiedBytes), $outFull)
Write-Host "Report : $reportPath"
