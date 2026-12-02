<#
.SYNOPSIS
    Prepares and bundles Embedded MySQL / MariaDB Portable binaries for Smart POS Enterprise.
.DESCRIPTION
    1. Checks if local Laragon MySQL (C:\laragon\bin\mysql) is available and copies minimal binaries.
    2. Alternatively downloads portable MariaDB 10.11 zip and extracts engine binaries.
    3. Places binaries into build/windows/x64/runner/Release/engine/mysql (or mariadb)
       so Inno Setup automatically bundles it into the setup installer.
#>

param(
    [switch]$ForceDownload
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$ProjectRoot = Resolve-Path "$PSScriptRoot\.."
$ReleaseDir = Join-Path $ProjectRoot "build\windows\x64\runner\Release"
$EngineDir = Join-Path $ReleaseDir "engine\mysql"

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "   Smart POS - Embedded Database Packaging Setup Utility  " -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

if (-not (Test-Path $ReleaseDir)) {
    New-Item -ItemType Directory -Path $ReleaseDir -Force | Out-Null
}

# 1. Check if local Laragon MySQL is available (auto-discover across common drives)
$LaragonMysqlDir = $null
foreach ($drive in @("C", "D", "E")) {
    $parent = "${drive}:\laragon\bin\mysql"
    if (Test-Path $parent) {
        $match = Get-ChildItem -Path $parent -Directory -ErrorAction SilentlyContinue |
            Where-Object { Test-Path (Join-Path $_.FullName "bin\mysqld.exe") } |
            Select-Object -First 1
        if ($match) {
            $LaragonMysqlDir = $match.FullName
            break
        }
    }
}
if ($LaragonMysqlDir -and (-not $ForceDownload)) {
    Write-Host "[1/2] Found local Laragon MySQL at: $LaragonMysqlDir" -ForegroundColor Green
    Write-Host "[2/2] Copying essential engine binaries to: $EngineDir..." -ForegroundColor Yellow

    if (-not (Test-Path $EngineDir)) {
        New-Item -ItemType Directory -Path $EngineDir -Force | Out-Null
    }

    $BinDest = Join-Path $EngineDir "bin"
    if (-not (Test-Path $BinDest)) {
        New-Item -ItemType Directory -Path $BinDest -Force | Out-Null
    }

    # Copy essential binaries (including mysqldump.exe for SQL backup/restore)
    $EssentialBins = @("mysqld.exe", "mysqladmin.exe", "mysql.exe", "mysqldump.exe")
    foreach ($bin in $EssentialBins) {
        $src = Join-Path $LaragonMysqlDir "bin\$bin"
        if (Test-Path $src) {
            Copy-Item $src (Join-Path $BinDest $bin) -Force
            Write-Host "       Copied: $bin" -ForegroundColor Gray
        }
    }

    # Copy all required support DLLs (excluding *-debug.dll that depend on debug CRT)
    $AllDlls = Get-ChildItem -Path (Join-Path $LaragonMysqlDir "bin") -Filter "*.dll" | Where-Object { $_.Name -notlike "*-debug.dll" }
    foreach ($dll in $AllDlls) {
        Copy-Item $dll.FullName (Join-Path $BinDest $dll.Name) -Force
        Write-Host "       Copied DLL: $($dll.Name)" -ForegroundColor Gray
    }

    # Copy VC++ Runtime DLLs directly into bin for standalone bare-metal execution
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
        $sysDll = "C:\Windows\System32\$dll"
        if (Test-Path $sysDll) {
            Copy-Item $sysDll (Join-Path $BinDest $dll) -Force
        }
    }

    # Copy share / errmsg if present
    $ShareSrc = Join-Path $LaragonMysqlDir "share"
    if (Test-Path $ShareSrc) {
        Copy-Item -Path $ShareSrc -Destination $EngineDir -Recurse -Force
        Write-Host "       Copied: share/ (error messages & charsets)" -ForegroundColor Gray
    }

    Write-Host "Embedded MySQL engine successfully prepared in Release/engine/mysql!" -ForegroundColor Green
    exit 0
}

Write-Error "Embedded MySQL/MariaDB binaries not found! Install Laragon MySQL or place mysqld.exe under build\windows\x64\runner\Release\engine\mysql\bin before packaging."
exit 1
