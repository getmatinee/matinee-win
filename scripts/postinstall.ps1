# Copyright (C) 2024-2026 Swissmakers GmbH
# Author: Michael André Reber
# License: AGPL-3.0-or-later
# https://github.com/getmatinee/matinee
#
# Runs elevated at the end of the installer to render and start the WinSW services. Re-runs keep existing data and services

param(
    [Parameter(Mandatory)][string]$AppDir,
    [Parameter(Mandatory)][string]$DataDir,
    [Parameter(Mandatory)][string]$MediaDir
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'service-config.ps1')

function New-Secret([int]$bytes) {
    $buf = New-Object byte[] $bytes
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($buf)
    return ($buf | ForEach-Object { $_.ToString('x2') }) -join ''
}

foreach ($dir in 'metadata', 'hls-cache', 'branding', 'plugins', 'cuda-cache', 'logs') {
    New-Item -ItemType Directory -Force -Path (Join-Path $DataDir $dir) | Out-Null
}
Start-Transcript -Path (Join-Path $DataDir 'logs\install.log') -Append | Out-Null
New-Item -ItemType Directory -Force -Path $MediaDir | Out-Null

$credFile = Join-Path $DataDir 'credentials.json'
if (Test-Path $credFile) {
    $creds = Get-Content $credFile | ConvertFrom-Json
} else {
    $creds = [pscustomobject]@{}
}
if (-not $creds.jwtSecret) {
    $creds | Add-Member -NotePropertyName jwtSecret -NotePropertyValue (New-Secret 32) -Force
    $creds | ConvertTo-Json | Set-Content -Path $credFile -Encoding ascii
}
Invoke-InstallerCommand 'icacls.exe' @($credFile, '/inheritance:r', '/grant:r', '*S-1-5-32-544:F', '*S-1-5-18:F')

# The server parses DATABASE_URL as a URL, so the Windows path needs forward slashes
$tokens = @{
    '@APPDIR@'       = $AppDir
    '@DATADIR@'      = $DataDir
    '@MEDIADIR@'     = $MediaDir
    '@DATABASE_URL@' = 'sqlite:///' + ($DataDir -replace '\\', '/') + '/matinee.db'
    '@JWT_SECRET@'   = $creds.jwtSecret
}
$svcDir = Join-Path $AppDir 'svc'
Invoke-InstallerCommand 'icacls.exe' @($svcDir, '/inheritance:r', '/grant:r', '*S-1-5-32-544:(OI)(CI)F', '*S-1-5-18:(OI)(CI)F')
foreach ($svc in 'matinee-server', 'matinee-web') {
    $xml = Get-Content (Join-Path $svcDir "templates\$svc.xml") -Raw
    $xml = ConvertTo-ServiceXml $xml $tokens
    $config = Join-Path $svcDir "$svc.xml"
    Set-Content -Path $config -Value $xml -Encoding utf8
    Invoke-InstallerCommand 'icacls.exe' @($config, '/inheritance:r', '/grant:r', '*S-1-5-32-544:F', '*S-1-5-18:F')
    $wrapper = Join-Path $svcDir "$svc.exe"
    if (-not (Test-Path $wrapper)) {
        Copy-Item (Join-Path $svcDir 'WinSW.exe') $wrapper
    }
}

foreach ($svc in @{ name = 'MatineeServer'; xml = 'matinee-server' },
                 @{ name = 'MatineeWeb'; xml = 'matinee-web' }) {
    $wrapper = Join-Path $svcDir "$($svc.xml).exe"
    if (Get-Service $svc.name -ErrorAction SilentlyContinue) {
        Invoke-InstallerCommand $wrapper @('restart')
    } else {
        Invoke-InstallerCommand $wrapper @('install')
        Invoke-InstallerCommand $wrapper @('start')
    }
    (Get-Service $svc.name).WaitForStatus('Running', [TimeSpan]::FromSeconds(30))
}

foreach ($rule in @{ name = 'Matinee Server'; port = 8080 },
                  @{ name = 'Matinee Web'; port = 3000 }) {
    if (-not (Get-NetFirewallRule -DisplayName $rule.name -ErrorAction SilentlyContinue)) {
        New-NetFirewallRule -DisplayName $rule.name -Direction Inbound `
            -Protocol TCP -LocalPort $rule.port -Action Allow | Out-Null
    }
}

Write-Output "Matinee is running: http://localhost:3000 (media folder: $MediaDir)"
Stop-Transcript | Out-Null
