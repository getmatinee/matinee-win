# Copyright (C) 2024-2026 Swissmakers GmbH
# Author: Michael André Reber
# License: AGPL-3.0-or-later
# https://github.com/getmatinee/matinee
#
# Runs the built installer unattended, plays media through the installed services and uninstalls them again. Only for disposable machines

param([Parameter(Mandatory)][string]$Installer)

$ErrorActionPreference = 'Stop'
$app = Join-Path $env:ProgramFiles 'Matinee'
$data = Join-Path $env:ProgramData 'Matinee'
$silent = '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART'

try {
    $setup = Start-Process -FilePath $Installer -ArgumentList $silent -Wait -PassThru
    if ($setup.ExitCode -ne 0) { throw "The installer failed with $($setup.ExitCode)" }
    foreach ($service in 'MatineeServer', 'MatineeWeb') {
        if ((Get-Service $service).Status -ne 'Running') { throw "$service is not running" }
    }
    & "$app\node\node.exe" (Join-Path $PSScriptRoot 'install.mjs') "$app\ffmpeg\bin" 'C:\Media'
    if ($LASTEXITCODE -ne 0) { throw 'The installed services did not pass' }
} catch {
    Get-ChildItem (Join-Path $data 'logs') -ErrorAction SilentlyContinue | ForEach-Object {
        Write-Output "== $($_.Name)"
        Get-Content $_.FullName -Tail 60
    }
    throw
}

$removal = Start-Process -FilePath (Join-Path $app 'unins000.exe') -ArgumentList $silent -Wait -PassThru
if ($removal.ExitCode -ne 0) { throw "The uninstaller failed with $($removal.ExitCode)" }
if (Get-Service 'MatineeServer', 'MatineeWeb' -ErrorAction SilentlyContinue) { throw 'The services survived the uninstaller' }
if (-not (Test-Path (Join-Path $data 'matinee.db'))) { throw 'The uninstaller deleted the database without being asked' }
Write-Output 'PASS removal keeps the data'
