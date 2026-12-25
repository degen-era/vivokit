param(
    [string]$Subject = 'CN=vivokit local self-signed',
    [string]$OutDir = (Join-Path $PSScriptRoot '..\work\certs'),
    [int]$ValidYears = 3
)

$ErrorActionPreference = 'Stop'
$OutDir = [System.IO.Path]::GetFullPath($OutDir)
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$cert = Get-ChildItem Cert:\CurrentUser\My |
    Where-Object { $_.Subject -eq $Subject -and $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date).AddDays(30) } |
    Sort-Object NotAfter -Descending |
    Select-Object -First 1

if (-not $cert) {
    $cert = New-SelfSignedCertificate `
        -Type CodeSigningCert `
        -Subject $Subject `
        -FriendlyName 'vivokit local self-signed code signing' `
        -CertStoreLocation 'Cert:\CurrentUser\My' `
        -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 `
        -NotAfter (Get-Date).AddYears($ValidYears) `
        -KeyExportPolicy Exportable
    Write-Host "Created self-signed code-signing certificate: $($cert.Thumbprint)"
} else {
    Write-Host "Reusing self-signed code-signing certificate: $($cert.Thumbprint)"
}

$cerPath = Join-Path $OutDir 'vivokit-codesign.cer'
Export-Certificate -Cert $cert -FilePath $cerPath -Force | Out-Null
$thumbPath = Join-Path $OutDir 'thumbprint.txt'
Set-Content -LiteralPath $thumbPath -Value $cert.Thumbprint -Encoding ASCII
Write-Output $cert.Thumbprint
