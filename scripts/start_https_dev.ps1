param(
    [string]$LanIp = $env:PLANTDOC_LAN_IP
)

$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot
$python = Join-Path $projectRoot ".venv\Scripts\python.exe"

if (-not (Test-Path -LiteralPath $python -PathType Leaf)) {
    throw "Project Python was not found at $python. Create the project .venv first."
}

if (-not $LanIp) {
    $network = Get-NetIPConfiguration |
        Where-Object { $_.NetAdapter.Status -eq "Up" -and $_.IPv4DefaultGateway -and $_.IPv4Address } |
        Sort-Object @{ Expression = { if ($_.InterfaceAlias -match "Wi-?Fi|WLAN") { 0 } else { 1 } } } |
        Select-Object -First 1
    if (-not $network) {
        throw "Could not detect the LAN IPv4 address. Rerun with -LanIp <phone-reachable-computer-IP>."
    }
    $LanIp = $network.IPv4Address[0].IPAddress
}

if ($LanIp -notmatch '^\d{1,3}(\.\d{1,3}){3}$') {
    throw "LanIp must be an IPv4 address, received '$LanIp'."
}

$certDirectory = Join-Path $projectRoot ".local-https"
New-Item -ItemType Directory -Path $certDirectory -Force | Out-Null
$certPath = Join-Path $certDirectory "plantdoc-local.pem"
$keyPath = Join-Path $certDirectory "plantdoc-local-key.pem"
$phoneRootCertificate = Join-Path $certDirectory "plantdoc-rootCA.pem"

if ((Test-Path -LiteralPath $certPath -PathType Leaf) -xor (Test-Path -LiteralPath $keyPath -PathType Leaf)) {
    throw "The HTTPS certificate and key must both exist: $certPath and $keyPath."
}

# Reuse the existing certificate/key. Generate only when this is a fresh setup.
if (-not (Test-Path -LiteralPath $certPath -PathType Leaf)) {
    $mkcertCommand = Get-Command mkcert -ErrorAction SilentlyContinue
    if (-not $mkcertCommand) {
        throw "No local HTTPS certificate was found. Install mkcert with 'winget install --id FiloSottile.mkcert -e' or provide the certificate and key in .local-https."
    }
    & $mkcertCommand.Source -install
    if ($LASTEXITCODE -ne 0) { throw "mkcert could not install its local development CA." }
    & $mkcertCommand.Source -cert-file $certPath -key-file $keyPath localhost 127.0.0.1 ::1 $LanIp
    if ($LASTEXITCODE -ne 0) { throw "mkcert could not issue the local HTTPS certificate." }
    $caRoot = (& $mkcertCommand.Source -CAROOT | Out-String).Trim()
    $caRootCertificate = Join-Path $caRoot "rootCA.pem"
    if (Test-Path -LiteralPath $caRootCertificate -PathType Leaf) {
        Copy-Item -LiteralPath $caRootCertificate -Destination $phoneRootCertificate -Force
    }
}

$previous = @{
    PLANTDOC_HOST = $env:PLANTDOC_HOST
    PLANTDOC_PORT = $env:PLANTDOC_PORT
    PLANTDOC_TLS_CERT = $env:PLANTDOC_TLS_CERT
    PLANTDOC_TLS_KEY = $env:PLANTDOC_TLS_KEY
}
$env:PLANTDOC_HOST = "0.0.0.0"
$env:PLANTDOC_PORT = "8000"
$env:PLANTDOC_TLS_CERT = $certPath
$env:PLANTDOC_TLS_KEY = $keyPath

Write-Host "PlantDoc AI HTTPS development server"
Write-Host "On this PC: https://localhost:8000"
Write-Host "On this Wi-Fi network: https://${LanIp}:8000"
if (Test-Path -LiteralPath $phoneRootCertificate -PathType Leaf) {
    Write-Host "For phone trust, copy this public certificate to the phone: $phoneRootCertificate"
}
Write-Host "Never share mkcert's rootCA-key.pem. Press Ctrl+C to stop the server."

try {
    & $python -B (Join-Path $projectRoot "backend\app.py")
    $serverExitCode = $LASTEXITCODE
}
finally {
    foreach ($name in $previous.Keys) {
        [Environment]::SetEnvironmentVariable($name, $previous[$name], "Process")
    }
}
exit $serverExitCode
