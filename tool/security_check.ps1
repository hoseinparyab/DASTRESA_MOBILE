# Automated AppSec SAST, Secret Scan, and Android Hardening Policy Gate
# Usage: powershell -ExecutionPolicy Bypass -File tool/security_check.ps1

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root

$failures = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]

function Add-Failure([string]$msg) {
    $script:failures.Add("FAIL: $msg")
}

function Add-Warning([string]$msg) {
    $script:warnings.Add("WARN: $msg")
}

try {
    $dartFiles = Get-ChildItem -Path "lib" -Filter "*.dart" -Recurse

    # 1. Hardcoded secret / private key / Google API key detection
    $keyMatches = Get-ChildItem -Path "lib","android" -File -Recurse |
        Select-String -Pattern "-----BEGIN ([A-Z ]+)?PRIVATE KEY-----|AIza[0-9A-Za-z_\-]{20,}|AQ\.[0-9A-Za-z_\-]{20,}"
    if ($keyMatches) {
        Add-Failure "Private key or hardcoded Google API key detected in repository files."
    }

    # 2. Untracked / non-committed keystore, local defines & properties verification
    $trackedSecrets = & git ls-files "android/key.properties" "*.jks" "*.keystore" ".env" ".env.*" "dart_defines.json" "dart_defines.*.json" "secrets.json" 2>$null
    if ($trackedSecrets) {
        Add-Failure "Secret files tracked in git: $($trackedSecrets -join ', ')"
    }

    # 2b. Verify AppConfig.geminiApiKey never hardcodes a default value
    $appConfigSrc = Get-Content "lib/core/config/app_config.dart" -Raw
    if ($appConfigSrc -notmatch "String\.fromEnvironment\(\s*'GEMINI_API_KEY'\s*,\s*defaultValue:\s*''\s*\)") {
        Add-Failure "AppConfig.geminiApiKey must default to empty string via String.fromEnvironment."
    }

    # 3. Android Release build & R8 checks
    $appGradle = Get-Content "android/app/build.gradle.kts" -Raw
    if ($appGradle -match 'release\s*\{[\s\S]*signingConfigs\.getByName\("debug"\)') {
        Add-Failure "Release buildType still uses debug signingConfig."
    }
    if ($appGradle -notmatch "isMinifyEnabled\s*=\s*true") {
        Add-Failure "R8 minification (isMinifyEnabled = true) is missing in android/app/build.gradle.kts."
    }
    if ($appGradle -notmatch "isShrinkResources\s*=\s*true") {
        Add-Failure "Resource shrinking (isShrinkResources = true) is missing in android/app/build.gradle.kts."
    }

    # 4. AndroidManifest security hardening flags
    $manifest = Get-Content "android/app/src/main/AndroidManifest.xml" -Raw
    foreach ($requiredFlag in @(
        'android:allowBackup="false"',
        'android:fullBackupContent="false"',
        'android:usesCleartextTraffic="false"',
        'android:dataExtractionRules="@xml/data_extraction_rules"',
        'android:networkSecurityConfig="@xml/network_security_config"'
    )) {
        if (-not $manifest.Contains($requiredFlag)) {
            Add-Failure "AndroidManifest.xml missing $requiredFlag"
        }
    }
    if ($manifest -notmatch 'RECORD_AUDIO[\s\S]{0,80}tools:node="remove"') {
        Add-Failure "AndroidManifest.xml must remove unused RECORD_AUDIO permission injected by camera plugin."
    }

    # 4b. Verify backup/data extraction rules and network security config XML
    $dataRulesPath = "android/app/src/main/res/xml/data_extraction_rules.xml"
    if (-not (Test-Path $dataRulesPath)) {
        Add-Failure "Missing $dataRulesPath"
    } else {
        $dataRules = Get-Content $dataRulesPath -Raw
        if ($dataRules -notmatch "<cloud-backup>" -or $dataRules -notmatch "<device-transfer>") {
            Add-Failure "$dataRulesPath must explicitly configure both <cloud-backup> and <device-transfer>."
        }
    }

    $netSecPath = "android/app/src/main/res/xml/network_security_config.xml"
    if (-not (Test-Path $netSecPath)) {
        Add-Failure "Missing $netSecPath"
    } else {
        $netSec = Get-Content $netSecPath -Raw
        if ($netSec -notmatch 'cleartextTrafficPermitted="false"') {
            Add-Failure "$netSecPath must set cleartextTrafficPermitted=""false""."
        }
        if ($netSec -match 'src="user"') {
            Add-Failure "$netSecPath must not trust user-installed CAs in release base-config."
        }
    }

    # 5. Cleartext HTTP URL scan in runtime Dart sources
    $httpMatches = $dartFiles | Select-String -Pattern "http://"
    foreach ($m in $httpMatches) {
        $line = $m.Line.Trim()
        if ($line.StartsWith("//") -or $line.StartsWith("///")) { continue }
        Add-Failure "Cleartext HTTP literal found at $($m.Path):$($m.LineNumber): $line"
    }

    # 6. Network redirect guard check
    $networkFactory = Get-Content "lib/core/network/network_factory.dart" -Raw
    if ($networkFactory -match "followRedirects\s*:\s*true") {
        Add-Failure "NetworkFactory enables HTTP redirects (followRedirects: true)."
    }

    # 7. Screen capture protection (FLAG_SECURE) on sensitive PIN screens
    $settingsSrc = Get-Content "lib/features/settings/settings_screen.dart" -Raw
    $onboardingSrc = Get-Content "lib/features/onboarding/onboarding_screen.dart" -Raw
    if (-not $settingsSrc.Contains("ScreenSecurityService.acquire()")) {
        Add-Failure "SettingsScreen missing ScreenSecurityService.acquire()."
    }
    if (-not $onboardingSrc.Contains("ScreenSecurityService.acquire()")) {
        Add-Failure "OnboardingScreen missing ScreenSecurityService.acquire() on PIN page."
    }

    # 8. Check direct SharedPreferences bypass in HomeScreen / HighlightsTab
    foreach ($uiFile in @("lib/features/home/home_screen.dart", "lib/features/home/highlights_tab.dart")) {
        $src = Get-Content $uiFile -Raw
        if ($src -match "SharedPreferences|PdfHighlightStore|RegionQuoteStore") {
            Add-Warning "$uiFile references storage directly instead of repository provider."
        }
    }

    foreach ($w in $warnings) { Write-Output $w }
    foreach ($f in $failures) { Write-Output $f }
    Write-Output "Security gate summary: $($failures.Count) failures, $($warnings.Count) warnings across $($dartFiles.Count) Dart files."

    if ($failures.Count -gt 0) {
        exit 1
    }
    exit 0
}
finally {
    Pop-Location
}
