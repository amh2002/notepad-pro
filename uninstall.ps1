<#
.SYNOPSIS
    Removes the per-user Notepad Pro installation.

.DESCRIPTION
    Deletes the installed executable, Start Menu and desktop shortcuts,
    removes the installation directory from the user's PATH environment variable,
    and removes the per-user registration and uninstall entries. Settings, session,
    and recovery data are kept unless -PurgeData is specified.

.PARAMETER PurgeData
    Also delete %APPDATA%\NotepadPro (settings, session, recent files) and
    %LOCALAPPDATA%\NotepadPro (recovery snapshots, error log).

.PARAMETER Force
    Do not ask for confirmation when -PurgeData is used.

.PARAMETER Help
    Show this help message.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\uninstall.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\uninstall.ps1 -PurgeData

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\uninstall.ps1 -Help
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [switch]$PurgeData,
    [switch]$Force,
    [Alias('h', '?')]
    [switch]$Help
)

if ($Help) {
    Get-Help -Name $MyInvocation.MyCommand.Path -Detailed
    return
}

$ErrorActionPreference = 'Stop'
trap {
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Notepad Pro uninstaller', 'OK', 'Error') | Out-Null
    } catch {
        Write-Error $_
    }
    exit 1
}

$AppName = 'Notepad Pro'
$InstallDir = Join-Path $env:LOCALAPPDATA 'Programs\NotepadPro'
if ((Get-Location).Path.StartsWith($InstallDir, [System.StringComparison]::OrdinalIgnoreCase)) {
    Set-Location $env:TEMP
    [Environment]::CurrentDirectory = $env:TEMP
}
$StartMenuLink = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\$AppName.lnk"
$DesktopLink = Join-Path ([Environment]::GetFolderPath('Desktop')) "$AppName.lnk"
$ConfigDir = Join-Path $env:APPDATA 'NotepadPro'
$LocalDataDir = Join-Path $env:LOCALAPPDATA 'NotepadPro'
$hadInstallation = (Test-Path -LiteralPath $InstallDir) -or
    (Test-Path -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\NotepadPro')

if ($PurgeData -and -not $Force) {
    $answer = Read-Host "This deletes settings, session, and recovery data. Type YES to continue"
    if ($answer -ne 'YES') {
        Write-Host 'Cancelled.'
        exit 1
    }
}

$running = Get-Process -Name 'NotepadPro' -ErrorAction SilentlyContinue
if ($running) {
    throw 'Notepad Pro is running. Close all Notepad Pro windows and run the uninstaller again.'
}

Write-Host "Removing $AppName..." -ForegroundColor Cyan

if (Test-Path -LiteralPath $InstallDir) {
    try {
        Remove-Item -LiteralPath $InstallDir -Recurse -Force -ErrorAction Stop
        Write-Host "  Removed $InstallDir"
    } catch {
        throw "Could not remove '$InstallDir'. Close any program using files there and run the uninstaller again. Details: $($_.Exception.Message)"
    }
}

foreach ($link in @($StartMenuLink, $DesktopLink)) {
    if (Test-Path -LiteralPath $link) {
        Remove-Item -LiteralPath $link -Force
        Write-Host "  Removed $link"
    }
}

foreach ($key in @(
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\NotepadPro.exe',
    'HKCU:\Software\Classes\Applications\NotepadPro.exe'
)) {
    if (Test-Path -Path $key) {
        Remove-Item -Path $key -Recurse -Force
        Write-Host "  Removed registry key $key"
    }
}

# Remove from User PATH
$envKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
if ($envKey) {
    try {
        $rawPath = [string]$envKey.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        if (-not [string]::IsNullOrEmpty($rawPath)) {
            $pathKind = $envKey.GetValueKind('Path')
            $normalizedInstallDir = $InstallDir.TrimEnd('\', '/')
            $entries = @($rawPath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $filtered = @($entries | Where-Object {
                [Environment]::ExpandEnvironmentVariables($_.Trim()).TrimEnd('\', '/') -ine $normalizedInstallDir
            })
            if ($filtered.Count -ne $entries.Count) {
                $envKey.SetValue('Path', ($filtered -join ';'), $pathKind)
                Write-Host "  Removed $InstallDir from user PATH"
            }
        }
    } finally {
        $envKey.Close()
    }
}

try {
    # Broadcast WM_SETTINGCHANGE so Explorer and new terminals pick up the change
    [Environment]::SetEnvironmentVariable('NOTEPADPRO_REFRESH', '1', 'User')
    [Environment]::SetEnvironmentVariable('NOTEPADPRO_REFRESH', $null, 'User')
} catch { }

# Remove from current PowerShell session PATH
if ($env:PATH) {
    $normalizedInstallDir = $InstallDir.TrimEnd('\', '/')
    $sessionEntries = $env:PATH -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    $filteredSession = @($sessionEntries | Where-Object { $_.Trim().TrimEnd('\', '/') -ine $normalizedInstallDir })
    if ($filteredSession.Count -ne $sessionEntries.Count) {
        $env:PATH = $filteredSession -join ';'
    }
}

$uninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\NotepadPro'
if (Test-Path -LiteralPath $uninstallKey) {
    Remove-Item -LiteralPath $uninstallKey -Recurse -Force
    Write-Host "  Removed registry key $uninstallKey"
}

if ($PurgeData) {
    foreach ($directory in @($ConfigDir, $LocalDataDir)) {
        if (Test-Path -LiteralPath $directory) {
            Remove-Item -LiteralPath $directory -Recurse -Force
            Write-Host "  Removed $directory"
        }
    }
}
else {
    Write-Host "  Settings and recovery data kept in:"
    Write-Host "    $ConfigDir"
    Write-Host "    $LocalDataDir"
}

Write-Host ''
if ($hadInstallation) {
    Write-Host 'Notepad Pro has been removed.' -ForegroundColor Green
} else {
    Write-Host 'Notepad Pro was not installed; removed any leftover user data and registrations.' -ForegroundColor Green
}
