# Copyright (C) 2024-2026 Swissmakers GmbH
# Author: Michael André Reber
# License: AGPL-3.0-or-later
# https://github.com/getmatinee/matinee
#
# Service templates escape configured paths, and native installer commands must report success

function ConvertTo-ServiceXml([string]$Template, [hashtable]$Tokens) {
    foreach ($token in $Tokens.Keys) {
        $Template = $Template.Replace($token, [System.Security.SecurityElement]::Escape([string]$Tokens[$token]))
    }
    $document = [xml]$Template
    return $document.OuterXml
}

function Invoke-InstallerCommand([string]$Executable, [string[]]$Arguments) {
    & $Executable @Arguments | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "$Executable exited with code $LASTEXITCODE"
    }
}
