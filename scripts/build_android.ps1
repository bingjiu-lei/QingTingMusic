param(
    [ValidateSet('android-arm64', 'android-arm', 'android-x64', 'all')]
    [string]$TargetPlatform = 'android-arm64',
    [switch]$DebugBuild,
    [switch]$SkipPubGet,
    [switch]$Install
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
Set-Location -Path $repoRoot

Write-Host "[QINGTING_ANDROID_BUILD] STATUS=started PROJECT=$repoRoot TARGET=$TargetPlatform"

if (-not (Test-Path (Join-Path $repoRoot 'android'))) {
    Write-Host "[QINGTING_ANDROID_BUILD] STATUS=failed REASON=missing_android_dir"
    Write-Error "Missing android directory. Make sure you are on the feat/android-mobile branch."
    exit 1
}

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Host "[QINGTING_ANDROID_BUILD] STATUS=failed REASON=missing_flutter"
    Write-Error "flutter command not found in PATH."
    exit 1
}

$sdkRoot = $env:ANDROID_HOME
if ([string]::IsNullOrWhiteSpace($sdkRoot)) {
    $sdkRoot = $env:ANDROID_SDK_ROOT
}
if ([string]::IsNullOrWhiteSpace($sdkRoot)) {
    Write-Warning "ANDROID_HOME / ANDROID_SDK_ROOT is not set. Run 'flutter doctor' to verify Android SDK detection."
} elseif (-not (Test-Path $sdkRoot)) {
    Write-Warning "Configured Android SDK path does not exist: $sdkRoot"
}

$modeFlag = if ($DebugBuild) { '--debug' } else { '--release' }
$apkName = if ($DebugBuild) { 'app-debug.apk' } else { 'app-release.apk' }

$buildArgs = @('build', 'apk', $modeFlag)
if ($TargetPlatform -ne 'all') {
    $buildArgs += @('--target-platform', $TargetPlatform)
}
if ($SkipPubGet) {
    $buildArgs += '--no-pub'
}

Write-Host "Running: flutter $($buildArgs -join ' ')"
& flutter @buildArgs
if ($LASTEXITCODE -ne 0) {
    Write-Host "[QINGTING_ANDROID_BUILD] STATUS=failed EXIT_CODE=$LASTEXITCODE"
    exit $LASTEXITCODE
}

$apkPath = Join-Path $repoRoot "build\app\outputs\flutter-apk\$apkName"
if (-not (Test-Path $apkPath)) {
    Write-Host "[QINGTING_ANDROID_BUILD] STATUS=failed REASON=apk_not_found EXPECTED=$apkPath"
    Write-Error "Build finished but APK was not found at: $apkPath"
    exit 1
}

$apkItem = Get-Item $apkPath
$sizeMB = [math]::Round($apkItem.Length / 1MB, 2)
$sha256 = (Get-FileHash -Path $apkPath -Algorithm SHA256).Hash

Write-Host ""
Write-Host "Build completed:"
Write-Host "  APK    : $($apkItem.FullName)"
Write-Host "  Size   : $sizeMB MB ($($apkItem.Length) bytes)"
Write-Host "  SHA256 : $sha256"
Write-Host "[QINGTING_ANDROID_BUILD] STATUS=success EXIT_CODE=0 ARTIFACT=$($apkItem.FullName) SIZE_MB=$sizeMB SHA256=$sha256"

if ($Install) {
    if (-not (Get-Command adb -ErrorAction SilentlyContinue)) {
        Write-Warning "adb command not found in PATH; skipping auto-install."
        exit 1
    }

    $deviceLines = & adb devices | Select-String -Pattern '\tdevice$'
    if (-not $deviceLines -or $deviceLines.Count -eq 0) {
        Write-Warning "No online Android device detected via adb devices; skipping auto-install."
        exit 1
    }

    Write-Host "Installing APK via adb install -r ..."
    & adb install -r $apkItem.FullName
    if ($LASTEXITCODE -ne 0) {
        Write-Error "adb install failed with exit code $LASTEXITCODE"
        exit $LASTEXITCODE
    }
    Write-Host "APK installed successfully."
}
