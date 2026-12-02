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
    Pop-Location
} else {
    Write-Host "[1/3] Skipping Flutter build (-SkipBuild specified)..." -ForegroundColor Yellow
}

# Produce a single canonical SmartPOS.exe binary (avoid bundling 3 duplicate .exe copies)
if (Test-Path $StarterExe) {
    $now = Get-Date
    Move-Item -Path $StarterExe -Destination $SmartPosExe -Force
    (Get-Item $SmartPosExe).LastWriteTime = $now
}
if (Test-Path $PosExe) {
    Remove-Item $PosExe -Force
}
if (-not (Test-Path $SmartPosExe)) {
    Write-Error "Expected release binary not found at $SmartPosExe"
    exit 1
}

# Compile and ensure SmartPicker.exe is present in Release & Runner
$PickerCs = Join-Path $PSScriptRoot "tools\SmartPicker.cs"
$CscExe = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if ((Test-Path $PickerCs) -and (Test-Path $CscExe)) {
    $ToolsPicker = Join-Path $PSScriptRoot "tools\SmartPicker.exe"
    & $CscExe /nologo /target:winexe /out:$ToolsPicker /reference:System.Windows.Forms.dll /reference:System.dll $PickerCs
    if (Test-Path $ToolsPicker) {
        Copy-Item $ToolsPicker (Join-Path $ReleaseDir "SmartPicker.exe") -Force
        Copy-Item $ToolsPicker (Join-Path $ProjectRoot "windows\runner\SmartPicker.exe") -Force
    }
}

# Bundle Microsoft Visual C++ Runtime DLLs (App-Local Deployment for 100% portable zero-dependency setup)
$VcDlls = @("msvcp140.dll", "msvcp140_1.dll", "msvcp140_2.dll", "vcruntime140.dll", "vcruntime140_1.dll")
foreach ($dll in $VcDlls) {
    $sysPath = "C:\Windows\System32\$dll"
    if (Test-Path $sysPath) {
        Copy-Item $sysPath (Join-Path $ReleaseDir $dll) -Force
    }
}

# Ensure Embedded Database Engine is prepared in Release/engine/mysql
$EmbeddedEngineDir = Join-Path $ReleaseDir "engine\mysql"
if (-not (Test-Path (Join-Path $EmbeddedEngineDir "bin\mysqld.exe"))) {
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
Write-Host "[2/3] Creating Portable Distribution Zip: $ZipPath..." -ForegroundColor Yellow
if (Test-Path $ZipPath) {
    Remove-Item $ZipPath -Force
}
Compress-Archive -Path "$ReleaseDir\*" -DestinationPath $ZipPath -CompressionLevel Optimal
$ZipSizeMB = [math]::Round((Get-Item $ZipPath).Length / 1MB, 2)
Write-Host "       Portable ZIP ready! ($ZipSizeMB MB)" -ForegroundColor Green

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
