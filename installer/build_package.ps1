<#
.SYNOPSIS
    Builds and packages Smart POS System for Windows release distribution.
.DESCRIPTION
    1. Compiles Flutter Windows Release binary if needed.
    2. Packages standalone portable zip to dist/SmartPOS_Portable_v1.0.zip
    3. Builds installer using Inno Setup (ISCC.exe) if available.
#>

param(
    [switch]$SkipBuild
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$ProjectRoot = Resolve-Path "$PSScriptRoot\.."
$ReleaseDir = Join-Path $ProjectRoot "build\windows\x64\runner\Release"
$DistDir = Join-Path $ProjectRoot "dist"
$IssFile = Join-Path $PSScriptRoot "smartpos_setup.iss"

# Read version dynamically from pubspec.yaml (e.g. version: 1.1.1+3 -> 1.1.1)
$PubspecPath = Join-Path $ProjectRoot "pubspec.yaml"
$AppVersion = "1.1.1"
if (Test-Path $PubspecPath) {
    $verLine = Select-String -Path $PubspecPath -Pattern '^\s*version:\s*([0-9]+\.[0-9]+\.[0-9]+)' | Select-Object -First 1
    if ($verLine) {
        $AppVersion = $verLine.Matches[0].Groups[1].Value
    }
}

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "   Smart POS System v$AppVersion - Release Packaging Pipeline" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

# 1. Compile or verify Release directory
$StarterExe = Join-Path $ReleaseDir "desktop_starter.exe"
$PosExe = Join-Path $ReleaseDir "pos.exe"
$SmartPosExe = Join-Path $ReleaseDir "SmartPOS.exe"

if (-not $SkipBuild) {
    Write-Host "[1/3] Building fresh Flutter Windows Release binary..." -ForegroundColor Yellow
    Push-Location $ProjectRoot
    flutter build windows --release
    $buildExit = $LASTEXITCODE
    Pop-Location
    if ($buildExit -ne 0) {
        Write-Error "flutter build windows --release failed with exit code $buildExit"
        exit $buildExit
    }
} else {
    Write-Host "[1/3] Skipping Flutter build (-SkipBuild specified)..." -ForegroundColor Yellow
}

# Produce a single canonical SmartPOS.exe binary (avoid bundling duplicate/stale .exe or dev manifests)
if (Test-Path $StarterExe) {
    $now = Get-Date
    Move-Item -Path $StarterExe -Destination $SmartPosExe -Force
    (Get-Item $SmartPosExe).LastWriteTime = $now
}
if (Test-Path $PosExe) {
    Remove-Item $PosExe -Force
}
$NativeAssetsJson = Join-Path $ReleaseDir "native_assets.json"
if (Test-Path $NativeAssetsJson) {
    Remove-Item $NativeAssetsJson -Force
}
if (-not (Test-Path $SmartPosExe)) {
    Write-Error "Expected release binary not found at $SmartPosExe"
    exit 1
}

# Compile and ensure 64-bit SmartPicker.exe is present in Release & Runner
$PickerCs = Join-Path $PSScriptRoot "tools\SmartPicker.cs"
$CscExe = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if ((Test-Path $PickerCs) -and (Test-Path $CscExe)) {
    $ToolsPicker = Join-Path $PSScriptRoot "tools\SmartPicker.exe"
    & $CscExe /nologo /platform:x64 /target:winexe /out:$ToolsPicker /reference:System.Windows.Forms.dll /reference:System.dll $PickerCs
    if ($LASTEXITCODE -ne 0) {
        Write-Error "SmartPicker.cs compilation failed with exit code $LASTEXITCODE"
        exit $LASTEXITCODE
    }
    if (Test-Path $ToolsPicker) {
        Copy-Item $ToolsPicker (Join-Path $ReleaseDir "SmartPicker.exe") -Force
        Copy-Item $ToolsPicker (Join-Path $ProjectRoot "windows\runner\SmartPicker.exe") -Force
    }
}

# Bundle Microsoft Visual C++ Runtime DLLs (App-Local Deployment for 100% portable zero-dependency setup)
$VcDlls = @(
    "msvcp140.dll",
    "msvcp140_1.dll",
    "msvcp140_2.dll",
    "msvcp140_atomic_wait.dll",
    "msvcp140_codecvt_ids.dll",
    "vcruntime140.dll",
    "vcruntime140_1.dll",
    "vcruntime140_threads.dll",
    "concrt140.dll"
)
foreach ($dll in $VcDlls) {
    $sysPath = "C:\Windows\System32\$dll"
    if (Test-Path $sysPath) {
        Copy-Item $sysPath (Join-Path $ReleaseDir $dll) -Force
    }
}

# Ensure Embedded Database Engine (including mysqldump.exe) is prepared in Release/engine/mysql
$EmbeddedEngineDir = Join-Path $ReleaseDir "engine\mysql"
$NeedEmbeddedSetup = -not (
    (Test-Path (Join-Path $EmbeddedEngineDir "bin\mysqld.exe")) -and
    (Test-Path (Join-Path $EmbeddedEngineDir "bin\mysqladmin.exe")) -and
    (Test-Path (Join-Path $EmbeddedEngineDir "bin\mysql.exe")) -and
    (Test-Path (Join-Path $EmbeddedEngineDir "bin\mysqldump.exe"))
)
if ($NeedEmbeddedSetup) {
    $SetupEmbeddedScript = Join-Path $PSScriptRoot "setup_embedded_db.ps1"
    if (Test-Path $SetupEmbeddedScript) {
        Write-Host "       Invoking Embedded Database Setup Script..." -ForegroundColor Cyan
        & powershell -ExecutionPolicy Bypass -File $SetupEmbeddedScript
        if ($LASTEXITCODE -ne 0) {
            Write-Error "Embedded database setup failed with exit code $LASTEXITCODE"
            exit $LASTEXITCODE
        }
    }
}
# Strip debug CRT DLLs from MySQL bin so customer installs stay lean and never reference debug CRTs
Get-ChildItem -Path (Join-Path $EmbeddedEngineDir "bin") -Filter "*-debug.dll" -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue

Write-Host "[1/3] Windows Release binary ready in build/windows/x64/runner/Release" -ForegroundColor Green

# 2. Prepare Dist directory
if (-not (Test-Path $DistDir)) {
    New-Item -ItemType Directory -Path $DistDir -Force | Out-Null
}

# 3. Create Start_SmartPOS.bat launcher in Release directory
$LauncherPath = Join-Path $ReleaseDir "Start_SmartPOS.bat"
$LauncherContent = @"
@echo off
title Smart POS System
cd /d "%~dp0"
start "" "%~dp0SmartPOS.exe"
exit
"@
Set-Content -Path $LauncherPath -Value $LauncherContent -Encoding ASCII

# 4. Create Standalone Portable Zip
$ZipPath = Join-Path $DistDir "SmartPOS_Portable_v$AppVersion.zip"
Write-Host "[2/4] Creating Portable Distribution Zip: $ZipPath..." -ForegroundColor Yellow
if (Test-Path $ZipPath) {
    Remove-Item $ZipPath -Force
}
Compress-Archive -Path "$ReleaseDir\*" -DestinationPath $ZipPath -CompressionLevel Optimal
$ZipSizeMB = [math]::Round((Get-Item $ZipPath).Length / 1MB, 2)
Write-Host "       Portable ZIP ready! ($ZipSizeMB MB)" -ForegroundColor Green

# 4b. Create Zero-Installer In-App Update Package (includes smartpos_update.json metadata)
$UpdateZipPath = Join-Path $DistDir "SmartPOS_Update_v$AppVersion.zip"
$UpdateStageDir = Join-Path $env:TEMP "smartpos_update_stage_$AppVersion"
Write-Host "[3/4] Creating Zero-Installer Update Package: $UpdateZipPath..." -ForegroundColor Yellow
if (Test-Path $UpdateStageDir) {
    Remove-Item $UpdateStageDir -Recurse -Force
}
New-Item -ItemType Directory -Path $UpdateStageDir -Force | Out-Null
Get-ChildItem -Path $ReleaseDir -Force | ForEach-Object {
    $n = $_.Name.ToLower()
    if ($n -notin @('backups', 'logs', 'smartposdata') -and $_.Extension -notin @('.db', '.sqlite', '.sqlite3')) {
        Copy-Item -Path $_.FullName -Destination (Join-Path $UpdateStageDir $_.Name) -Recurse -Force
    }
}
@{
    app_name     = "Smart POS Enterprise"
    version      = $AppVersion
    type         = "portable_zip_patch"
    generated_at = (Get-Date).ToString("o")
} | ConvertTo-Json | Set-Content -Path (Join-Path $UpdateStageDir "smartpos_update.json") -Encoding UTF8
if (Test-Path $UpdateZipPath) {
    Remove-Item $UpdateZipPath -Force
}
Compress-Archive -Path "$UpdateStageDir\*" -DestinationPath $UpdateZipPath -CompressionLevel Optimal
Remove-Item $UpdateStageDir -Recurse -Force -ErrorAction SilentlyContinue
$UpdateZipSizeMB = [math]::Round((Get-Item $UpdateZipPath).Length / 1MB, 2)
Write-Host "       Zero-Installer Update Package ready! ($UpdateZipSizeMB MB)" -ForegroundColor Green

# 5. Compile Inno Setup Installer if ISCC is installed
Write-Host "[3/3] Looking for Inno Setup Compiler (ISCC.exe)..." -ForegroundColor Yellow
$IsccPaths = @(
    "ISCC.exe",
    "${env:LOCALAPPDATA}\Programs\Inno Setup 6\ISCC.exe",
    "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
    "${env:ProgramFiles}\Inno Setup 6\ISCC.exe",
    "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
    "C:\Program Files\Inno Setup 6\ISCC.exe"
)

$IsccExe = $null
foreach ($path in $IsccPaths) {
    $found = Get-Command $path -ErrorAction SilentlyContinue
    if ($found) {
        $IsccExe = $found.Source
        break
    }
    if (Test-Path $path) {
        $IsccExe = $path
        break
    }
}

$SetupFilename = "SmartPOS_Enterprise_Setup_v$AppVersion.exe"
if ($IsccExe) {
    Write-Host "       Found Inno Setup at: $IsccExe" -ForegroundColor Cyan
    Write-Host "       Compiling Windows Installer ($SetupFilename)..." -ForegroundColor Yellow
    $TempOut = "$env:TEMP\smartpos_installer"
    if (-not (Test-Path $TempOut)) {
        New-Item -ItemType Directory -Path $TempOut -Force | Out-Null
    }
    & $IsccExe "/DMyAppVersion=$AppVersion" "/O$TempOut" $IssFile
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Inno Setup compiler failed with exit code $LASTEXITCODE"
        exit $LASTEXITCODE
    }
    $TempSetupExe = Join-Path $TempOut $SetupFilename
    $InstallerOutputDir = Join-Path $ProjectRoot "installer_output"
    if (-not (Test-Path $InstallerOutputDir)) {
        New-Item -ItemType Directory -Path $InstallerOutputDir -Force | Out-Null
    }
    if (Test-Path $TempSetupExe) {
        $DestSetup = Join-Path $InstallerOutputDir $SetupFilename
        Copy-Item $TempSetupExe $DestSetup -Force
        Copy-Item $TempSetupExe (Join-Path $DistDir $SetupFilename) -Force
        $SetupSizeMB = [math]::Round((Get-Item $DestSetup).Length / 1MB, 2)
        Write-Host "       Installer successfully generated! ($SetupSizeMB MB)" -ForegroundColor Green
    } else {
        Write-Error "Expected installer not found at $TempSetupExe"
        exit 1
    }
} else {
    Write-Host "       Inno Setup (ISCC.exe) not found on system PATH." -ForegroundColor DarkYellow
    Write-Host "       Skipping setup .exe compilation (Portable ZIP is fully functional)." -ForegroundColor Gray
    Write-Host "       To build installer, install Inno Setup 6 from https://jrsoftware.org/isdl.php and rerun." -ForegroundColor Gray
}

Write-Host "`nDistribution packages available at:" -ForegroundColor Cyan
Get-ChildItem $DistDir | Select-Object Name, @{Name="Size(MB)";Expression={[math]::Round($_.Length/1MB,2)}}, LastWriteTime | Format-Table -AutoSize
Write-Host "Packaging complete!" -ForegroundColor Green
