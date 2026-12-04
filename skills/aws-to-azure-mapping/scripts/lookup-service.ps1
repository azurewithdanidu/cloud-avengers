#Requires -Version 5.1
<#
.SYNOPSIS
    Look up an AWS CloudFormation resource type in the service catalogue.

.DESCRIPTION
    Prints one JSON object: the service defaults merged with the resource type overrides, plus
    resource_type, service_prefix and type_in_catalogue. When the prefix is known but the type is
    newer than the catalogue, type_in_catalogue is false and tier is forced to "manual".

    Exit codes: 0 found; 1 runtime error; 2 usage error; 3 service prefix not in the catalogue
    (route to the manual-migration checklist).

.PARAMETER ResourceType
    CloudFormation resource type, for example AWS::Lambda::Function.

.PARAMETER CataloguePath
    Optional catalogue path. Default: ../references/service-catalogue.json next to this script.

.EXAMPLE
    pwsh -File skills/aws-to-azure-mapping/scripts/lookup-service.ps1 -ResourceType AWS::SQS::Queue
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$ResourceType = '',
    [string]$CataloguePath = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ResourceType)) {
    [Console]::Error.WriteLine('ERROR: -ResourceType is required. Usage: lookup-service.ps1 -ResourceType <AWS::Service::Type> [-CataloguePath <path>]')
    exit 2
}

if ($ResourceType -cnotmatch '^AWS::[A-Za-z0-9]+::[A-Za-z0-9]+$') {
    [Console]::Error.WriteLine("ERROR: '$ResourceType' is not a CloudFormation resource type (expected AWS::Service::Type)")
    exit 2
}

if (-not $CataloguePath) {
    $CataloguePath = Join-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath '..') -ChildPath 'references/service-catalogue.json'
}

if (-not (Test-Path -LiteralPath $CataloguePath -PathType Leaf)) {
    [Console]::Error.WriteLine("ERROR: catalogue not readable: $CataloguePath")
    exit 1
}

try {
    $catalogue = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $CataloguePath).ProviderPath) | ConvertFrom-Json
} catch {
    [Console]::Error.WriteLine("ERROR: catalogue is not valid JSON: $CataloguePath")
    exit 1
}

$prefix = $ResourceType.Substring(0, $ResourceType.LastIndexOf('::'))
$serviceProperty = $catalogue.services.PSObject.Properties | Where-Object { $_.Name -ceq $prefix } | Select-Object -First 1

if (-not $serviceProperty) {
    [Console]::Error.WriteLine("UNKNOWN: service prefix $prefix is not in the catalogue; list $ResourceType in unmapped-resources.md and follow the manual-migration checklist")
    exit 3
}

$service = $serviceProperty.Value
$result = [ordered]@{}
foreach ($p in $service.PSObject.Properties) {
    if ($p.Name -ne 'resource_types') { $result[$p.Name] = $p.Value }
}

$typeProperty = $null
if ($service.PSObject.Properties.Name -contains 'resource_types') {
    $typeProperty = $service.resource_types.PSObject.Properties | Where-Object { $_.Name -ceq $ResourceType } | Select-Object -First 1
}
if ($typeProperty) {
    foreach ($p in $typeProperty.Value.PSObject.Properties) { $result[$p.Name] = $p.Value }
} else {
    $result['tier'] = 'manual'
}

$result['resource_type'] = $ResourceType
$result['service_prefix'] = $prefix
$result['type_in_catalogue'] = [bool]$typeProperty

[pscustomobject]$result | ConvertTo-Json -Depth 10
exit 0
