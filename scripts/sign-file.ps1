param(
    [Parameter(Mandatory = $true)][string]$File,
    [string]$Thumbprint,
    [string]$Subject = 'CN=vivokit local self-signed'
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $File)) { throw "File not found: $File" }

# Use .NET X509Store instead of the Cert: provider so this script also works
# when invoked from NSIS !uninstfinalize with a minimal PowerShell environment.
$store = [System.Security.Cryptography.X509Certificates.X509Store]::new('My', 'CurrentUser')
$store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadOnly)
try {
    $candidates = @($store.Certificates | Where-Object {
        $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date) -and
        (($Thumbprint -and $_.Thumbprint -eq $Thumbprint) -or (-not $Thumbprint -and $_.Subject -eq $Subject))
    } | Sort-Object NotAfter -Descending)
} finally {
    $store.Close()
}
if ($candidates.Count -eq 0) {
    throw 'Self-signed code-signing certificate not found. Run scripts/setup-signing-cert.ps1 first.'
}
$cert = $candidates[0]

$result = Set-AuthenticodeSignature -LiteralPath $File -Certificate $cert -HashAlgorithm SHA256
$check = Get-AuthenticodeSignature -LiteralPath $File
if (-not $check.SignerCertificate -or $check.SignerCertificate.Thumbprint -ne $cert.Thumbprint) {
    throw "Signing failed for $File : $($check.Status) $($check.StatusMessage)"
}
Write-Host "Signed: $File"
Write-Host "  status : $($check.Status)"
Write-Host "  signer : $($check.SignerCertificate.Subject)"
Write-Host "  thumb  : $($check.SignerCertificate.Thumbprint)"
