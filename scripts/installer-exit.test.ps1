# Copyright (C) 2024-2026 Swissmakers GmbH
# Author: Michael André Reber
# License: AGPL-3.0-or-later
# https://github.com/getmatinee/matinee
#
# Compiled installer hooks propagate service setup failures without running real services

param([Parameter(Mandatory)][string]$Compiler)

$ErrorActionPreference = 'Stop'
$fixtureRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('matinee-installer-test-' + [guid]::NewGuid())
$projectRoot = Split-Path $PSScriptRoot -Parent
New-Item -ItemType Directory -Path $fixtureRoot | Out-Null
try {
    foreach ($status in 0, 23) {
        $caseRoot = Join-Path $fixtureRoot "case-$status"
        $appDir = Join-Path $caseRoot 'installed app'
        $dataDir = Join-Path $caseRoot 'data & cache'
        $mediaDir = Join-Path $caseRoot 'media & films'
        foreach ($dir in 'dist/server', 'dist/web', 'dist/node', 'dist/ffmpeg', 'dist/winsw', 'scripts', 'services') {
            New-Item -ItemType Directory -Force -Path (Join-Path $caseRoot $dir) | Out-Null
        }
        foreach ($file in 'dist/server/fixture.txt', 'dist/web/fixture.txt', 'dist/node/fixture.txt', 'dist/ffmpeg/fixture.txt', 'dist/winsw/WinSW.exe', 'dist/LICENSE') {
            Set-Content -Path (Join-Path $caseRoot $file) -Value 'Inert installer test payload'
        }
        Copy-Item (Join-Path $projectRoot 'services/*.xml') (Join-Path $caseRoot 'services')
        Copy-Item (Join-Path $PSScriptRoot 'service-config.ps1') (Join-Path $caseRoot 'scripts')
        Set-Content -Path (Join-Path $caseRoot 'scripts/preuninstall.ps1') -Value 'param([string]$AppDir)'
        $fakeService = @'
param([string]$AppDir, [string]$DataDir, [string]$MediaDir)
@{ AppDir = $AppDir; DataDir = $DataDir; MediaDir = $MediaDir } | ConvertTo-Json | Set-Content (Join-Path $AppDir 'service-call.json')
exit @STATUS@
'@
        Set-Content -Path (Join-Path $caseRoot 'scripts/postinstall.ps1') -Value $fakeService.Replace('@STATUS@', [string]$status)
        $source = Get-Content (Join-Path $projectRoot 'matinee.iss') -Raw
        $source = $source.Replace('AppId={{7E1B4A96-3D0A-4C64-9A34-BD6A19C86E11}', ('AppId={{' + [guid]::NewGuid() + '}'))
        $source = $source.Replace('AppName=Matinee', 'AppName=Matinee installer regression')
        $source = $source.Replace('{commonappdata}\Matinee', $dataDir).Replace('C:\Media', $mediaDir)
        $source = $source -replace '(?s)procedure CurUninstallStepChanged\(.*\z', ''
        Set-Content -Path (Join-Path $caseRoot 'matinee.iss') -Value $source -Encoding utf8
        & $Compiler '/Q' '/DMyAppVersion=0.0.0' (Join-Path $caseRoot 'matinee.iss')
        if ($LASTEXITCODE -ne 0) { throw "Fixture compilation failed with $LASTEXITCODE" }
        $installer = Join-Path $caseRoot 'out/Matinee-Setup-0.0.0-x64.exe'
        $log = Join-Path $caseRoot 'setup.log'
        try {
            $process = Start-Process -FilePath $installer -ArgumentList @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/DIR=`"$appDir`"", "/LOG=`"$log`"") -Wait -PassThru
            $expected = if ($status -eq 0) { 0 } else { 1 }
            if ($process.ExitCode -ne $expected) { throw "Service exit $status returned installer exit $($process.ExitCode), expected $expected" }
            $call = Get-Content (Join-Path $appDir 'service-call.json') -Raw | ConvertFrom-Json
            if ($call.AppDir -ne $appDir -or $call.DataDir -ne $dataDir -or $call.MediaDir -ne $mediaDir) {
                throw 'The installer did not pass the selected paths intact'
            }
            if ($status -ne 0 -and (Get-Content $log -Raw) -notmatch 'Could not install or start the Matinee services. Exit code 23') {
                throw 'The service failure was missing from the installation log'
            }
        } finally {
            $uninstaller = Join-Path $appDir 'unins000.exe'
            if (Test-Path $uninstaller) {
                $cleanup = Start-Process -FilePath $uninstaller -ArgumentList @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART') -Wait -PassThru
                if ($cleanup.ExitCode -ne 0) { throw "Fixture uninstall failed with $($cleanup.ExitCode)" }
            }
        }
    }
    Write-Output 'Compiled installer success and service failure checks passed'
} finally {
    Remove-Item -Path $fixtureRoot -Recurse -Force
}
exit 0
