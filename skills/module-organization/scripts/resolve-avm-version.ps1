#Requires -Version 7.0
<#
.SYNOPSIS
    Prints the latest published version of an AVM Bicep module.

.DESCRIPTION
    Reads the module CHANGELOG from the Azure/bicep-registry-modules repository and
    returns the first "## X.Y.Z" heading. Read-only; no authentication required.
    Exit codes: 0 success, 1 fetch failure or no version found, 2 usage error.

.PARAMETER ModulePath
    One of: "storage/storage-account" (avm/res/ implied), "res/storage/storage-account",
    "ptn/authorization/resource-role-assignment", or "avm/res/web/site".

.EXAMPLE
    ./resolve-avm-version.ps1 -ModulePath storage/storage-account

.EXAMPLE
    ./resolve-avm-version.ps1 ptn/authorization/resource-role-assignment
#>

[CmdletBinding()]
param (
    [Parameter(Position = 0)]
    [string]$ModulePath
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ModulePath)) {
    [Console]::Error.WriteLine('Usage: resolve-avm-version.ps1 -ModulePath <module-path>  (e.g. storage/storage-account or ptn/authorization/role-assignment)')
    exit 2
}

$module = $ModulePath -replace '^avm/', ''
if ($module -notmatch '^(res|ptn|utl)/') {
    $module = "res/$module"
}

if ($module -cnotmatch '^(res|ptn|utl)/[a-z0-9-]+/[a-z0-9-]+(/[a-z0-9-]+)*$') {
    [Console]::Error.WriteLine("ERROR: Invalid module path '$ModulePath'. Use lowercase segments such as storage/storage-account.")
    exit 2
}

$changelogUrl = "https://raw.githubusercontent.com/Azure/bicep-registry-modules/main/avm/$module/CHANGELOG.md"
Write-Verbose "Fetching $changelogUrl"

try {
    $content = Invoke-RestMethod -Uri $changelogUrl -UseBasicParsing
} catch {
    [Console]::Error.WriteLine("ERROR: Could not fetch $changelogUrl`n  $_`n  Check the module path in the AVM index: https://azure.github.io/Azure-Verified-Modules/indexes/bicep/")
    exit 1
}

$versionLine = ("$content" -split "`r?`n") | Where-Object { $_ -match '^## \d+\.\d+\.\d+' } | Select-Object -First 1

if (-not $versionLine) {
    [Console]::Error.WriteLine("ERROR: No version heading found in CHANGELOG for avm/$module.")
    exit 1
}

$version = [regex]::Match($versionLine, '\d+\.\d+\.\d+').Value
Write-Output $version
