#Requires -Version 5.1
<#
.SYNOPSIS
    Regenerate the dated snapshot of public AWS CloudFormation resource types.

.DESCRIPTION
    Unions all AWS:: resource types from the CloudFormation resource specification (gzip JSON),
    excluding the AWS::Serverless transform, with the types listed on the Cloud Control API
    supported-resources page. Writes one AWS::Service::Type per line, ordinal-sorted, with '#'
    header lines that record the sources, spec version and date.

    The script only writes the snapshot. It never edits
    skills/aws-to-azure-mapping/references/service-catalogue.json.

.PARAMETER Output
    Snapshot path. Default: tests/fixtures/cfn-resource-types.txt

.PARAMETER SpecFile
    Optional local copy of the specification (gzip or plain JSON) instead of downloading it.

.PARAMETER CcFile
    Optional local copy of the Cloud Control supported-resources HTML page.

.EXAMPLE
    pwsh -File .github/scripts/catalogue/refresh-cfn-snapshot.ps1
#>
[CmdletBinding()]
param(
    [string]$Output = 'tests/fixtures/cfn-resource-types.txt',
    [string]$SpecFile = '',
    [string]$CcFile = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$SpecUrl = 'https://d1uauaxba7bl26.cloudfront.net/latest/gzip/CloudFormationResourceSpecification.json'
$CcUrl = 'https://docs.aws.amazon.com/cloudcontrolapi/latest/userguide/supported-resources.html'

function Resolve-FullPath {
    param([string]$Path)
    if ([System.IO.Path]::IsPathRooted($Path)) { return $Path }
    return [System.IO.Path]::GetFullPath((Join-Path -Path (Get-Location).Path -ChildPath $Path))
}

function Get-SourceContent {
    param([string]$LocalPath, [string]$Url)
    if ($LocalPath) {
        return [System.IO.File]::ReadAllBytes((Resolve-FullPath $LocalPath))
    }
    $client = New-Object System.Net.WebClient
    # Some AWS endpoints reject requests without a User-Agent.
    $client.Headers.Add('User-Agent', 'cloud-avengers-refresh-cfn-snapshot')
    try {
        return $client.DownloadData($Url)
    } finally {
        $client.Dispose()
    }
}

function ConvertFrom-MaybeGzip {
    param([byte[]]$Bytes)
    if ($Bytes.Length -ge 2 -and $Bytes[0] -eq 0x1f -and $Bytes[1] -eq 0x8b) {
        $inStream = New-Object System.IO.MemoryStream(, $Bytes)
        $gzip = New-Object System.IO.Compression.GZipStream($inStream, [System.IO.Compression.CompressionMode]::Decompress)
        $reader = New-Object System.IO.StreamReader($gzip, [System.Text.Encoding]::UTF8)
        try {
            return $reader.ReadToEnd()
        } finally {
            $reader.Dispose()
        }
    }
    return [System.Text.Encoding]::UTF8.GetString($Bytes)
}

[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$specText = ConvertFrom-MaybeGzip (Get-SourceContent -LocalPath $SpecFile -Url $SpecUrl)
$ccText = [System.Text.Encoding]::UTF8.GetString((Get-SourceContent -LocalPath $CcFile -Url $CcUrl))

$versionMatch = [regex]::Match($specText, '"ResourceSpecificationVersion"\s*:\s*"([^"]+)"')
if (-not $versionMatch.Success) {
    throw 'ResourceSpecificationVersion not found in the specification'
}
$specVersion = $versionMatch.Groups[1].Value

$ccUpdatedMatch = [regex]::Match($ccText, 'Table last updated: ([^<]*)')
$ccUpdated = if ($ccUpdatedMatch.Success) { $ccUpdatedMatch.Groups[1].Value.Trim() } else { 'unknown' }

# Resource type keys are the only "AWS::Svc::Type": { members in the spec (property types contain a dot).
$set = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
foreach ($m in [regex]::Matches($specText, '"(AWS::[A-Za-z0-9]+::[A-Za-z0-9]+)"\s*:\s*\{')) {
    [void]$set.Add($m.Groups[1].Value)
}
foreach ($m in [regex]::Matches($ccText, '<code class="code">(AWS::[A-Za-z0-9]+::[A-Za-z0-9]+)</code>')) {
    [void]$set.Add($m.Groups[1].Value)
}

$types = New-Object 'System.Collections.Generic.List[string]'
foreach ($t in $set) {
    if (-not $t.StartsWith('AWS::Serverless::', [System.StringComparison]::Ordinal)) { $types.Add($t) }
}
$types.Sort([System.StringComparer]::Ordinal)

if ($types.Count -lt 1000) {
    throw "Only $($types.Count) resource types parsed; refusing to overwrite $Output"
}

$prefixes = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
foreach ($t in $types) { [void]$prefixes.Add($t.Split(':')[2]) }

$generated = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd')
$lines = New-Object 'System.Collections.Generic.List[string]'
$lines.Add('# AWS CloudFormation resource types snapshot (one AWS::Service::Type per line, sorted)')
$lines.Add("# Source: $SpecUrl")
$lines.Add("# ResourceSpecificationVersion: $specVersion")
$lines.Add("# Also includes types listed only on: $CcUrl (Table last updated: $ccUpdated)")
$lines.Add('# Excludes: non-AWS namespaces (for example Alexa::) and the AWS::Serverless transform')
$lines.Add("# Generated: $generated")
$lines.Add("# Resource types: $($types.Count); service prefixes: $($prefixes.Count)")
$lines.Add('# Regenerate: .github/scripts/catalogue/refresh-cfn-snapshot.sh (or .ps1)')
$lines.AddRange($types)

$outPath = Resolve-FullPath $Output
$outDir = Split-Path -Path $outPath -Parent
if (-not (Test-Path -LiteralPath $outDir)) {
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
}
$content = ($lines -join "`n") + "`n"
[System.IO.File]::WriteAllText($outPath, $content, (New-Object System.Text.UTF8Encoding($false)))

Write-Output "Wrote ${Output}: $($types.Count) resource types across $($prefixes.Count) service prefixes (spec $specVersion, Cloud Control table $ccUpdated)"
