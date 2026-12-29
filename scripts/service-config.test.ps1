# Copyright (C) 2024-2026 Swissmakers GmbH
# Author: Michael André Reber
# License: AGPL-3.0-or-later
# https://github.com/getmatinee/matinee
#
# Path substitutions preserve XML values, and failed native commands stop installation

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'service-config.ps1')

$tokens = @{
    '@APPDIR@' = 'C:\Apps & Tools\Matinee'
    '@DATADIR@' = 'C:\Data & Cache\Matinee'
    '@MEDIADIR@' = 'D:\Movies & TV\L''ete'
    '@DATABASE_URL@' = 'sqlite:///C:/Data & Cache/Matinee/matinee.db'
    '@JWT_SECRET@' = 'fixture-secret'
}
foreach ($name in 'matinee-server', 'matinee-web') {
    $template = Get-Content (Join-Path $PSScriptRoot "../services/$name.xml") -Raw
    $document = [xml](ConvertTo-ServiceXml $template $tokens)
    if (-not $document.service.executable.StartsWith($tokens['@APPDIR@'])) {
        throw 'The executable path changed during XML rendering'
    }
    if ($name -eq 'matinee-server') {
        $media = $document.service.env | Where-Object { $_.name -eq 'MEDIA_PATH' }
        if ($media.value -ne $tokens['@MEDIADIR@']) { throw 'The media path changed during XML rendering' }
        $database = $document.service.env | Where-Object { $_.name -eq 'DATABASE_URL' }
        if ($database.value -ne $tokens['@DATABASE_URL@']) { throw 'The database URL changed during XML rendering' }
    }
}

$rejected = $false
try {
    ConvertTo-ServiceXml '<service><name>@NAME@</service>' @{ '@NAME@' = 'Matinee' } | Out-Null
} catch {
    $rejected = $true
}
if (-not $rejected) { throw 'Malformed service XML was accepted' }

$executable = (Get-Process -Id $PID).Path
Invoke-InstallerCommand $executable @('-NoProfile', '-Command', 'exit 0')
$rejected = $false
try {
    Invoke-InstallerCommand $executable @('-NoProfile', '-Command', 'exit 23')
} catch {
    if ($_.Exception.Message -notmatch '23') { throw }
    $rejected = $true
}
if (-not $rejected) { throw 'A failed native command was accepted' }
Write-Output 'Service XML and installer command checks passed'
exit 0
