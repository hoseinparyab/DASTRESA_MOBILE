# Builds a signed Android release artifact with R8 minification/shrinking and
# Dart symbol obfuscation (`--obfuscate --split-debug-info`).
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File tool/build_release.ps1
#   powershell -ExecutionPolicy Bypass -File tool/build_release.ps1 -Target appbundle

param(
    [ValidateSet("apk", "appbundle")]
    [string]$Target = "apk",
    [string]$Flutter = "D:\flutter-sdk\flutter\bin\flutter.bat",
    [string]$SymbolsDir = "build/app/outputs/symbols"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root

try {
    $hasEnv =
        -not [string]::IsNullOrWhiteSpace($env:DASTRESA_KEYSTORE_PATH) -and
        -not [string]::IsNullOrWhiteSpace($env:DASTRESA_KEYSTORE_PASSWORD) -and
        -not [string]::IsNullOrWhiteSpace($env:DASTRESA_KEY_ALIAS) -and
        -not [string]::IsNullOrWhiteSpace($env:DASTRESA_KEY_PASSWORD)
    $keyProps = Join-Path $root "android\key.properties"

    if (-not $hasEnv -and -not (Test-Path $keyProps)) {
        throw "Missing android/key.properties or DASTRESA_KEYSTORE_* environment variables."
    }

    if ([string]::IsNullOrWhiteSpace($env:JAVA_HOME)) {
        $bundledJdk = "D:\flutter-sdk\dastresa-tools\jdk-17.0.21.1+2"
        if (Test-Path $bundledJdk) {
            $env:JAVA_HOME = $bundledJdk
            $env:PATH = "$bundledJdk\bin;$env:PATH"
        }
    }

    if (-not (Test-Path $SymbolsDir)) {
        New-Item -ItemType Directory -Force -Path $SymbolsDir | Out-Null
    }

    Write-Host "Building signed & obfuscated release ($Target)..."
    & $Flutter build $Target --release --obfuscate "--split-debug-info=$SymbolsDir"
    exit $LASTEXITCODE
}
finally {
    Pop-Location
}
