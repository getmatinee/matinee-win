# Copyright (C) 2024-2026 Swissmakers GmbH
# Author: Michael André Reber
# License: AGPL-3.0-or-later
# https://github.com/getmatinee/matinee
#
# Stops and deregisters the services before the uninstaller removes files, which asks about ProgramData separately

param(
    [Parameter(Mandatory)][string]$AppDir
)

$ErrorActionPreference = 'SilentlyContinue'

$svcDir = Join-Path $AppDir 'svc'
foreach ($svc in 'matinee-web', 'matinee-server') {
    $wrapper = Join-Path $svcDir "$svc.exe"
    if (Test-Path $wrapper) {
        & $wrapper stop | Out-Null
        & $wrapper uninstall | Out-Null
    }
}

foreach ($rule in 'Matinee Server', 'Matinee Web') {
    Remove-NetFirewallRule -DisplayName $rule
}
