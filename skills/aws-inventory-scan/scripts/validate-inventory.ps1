#Requires -Version 7.0
<#
.SYNOPSIS
    Validates aws-inventory.json before downstream agents consume it.

.DESCRIPTION
    Checks the Phase 1 inventory contract: required top-level fields, scanned
    regions, account scope, IaC sources, service and resource entries,
    unmapped resources (nothing dropped), discovery coverage, and, when the
    service catalogue exists, that every resource whose service is missing from
    the catalogue or has tier manual is listed in unmapped_resources.

.PARAMETER InventoryPath
    Path to the inventory JSON file.
    Defaults to outputs/aws-migration-artifacts/aws-inventory.json.

.PARAMETER CataloguePath
    Path to the service catalogue JSON. The routing check is skipped with a
    warning when the file is absent.
    Defaults to skills/aws-to-azure-mapping/references/service-catalogue.json.

.EXAMPLE
    .\validate-inventory.ps1

.EXAMPLE
    .\validate-inventory.ps1 -InventoryPath "outputs/aws-migration-artifacts/aws-inventory.json"
#>

[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$InventoryPath = 'outputs/aws-migration-artifacts/aws-inventory.json',
    [string]$CataloguePath = (Join-Path $PSScriptRoot '../../aws-to-azure-mapping/references/service-catalogue.json'),
    [switch]$Help
)

$ErrorActionPreference = 'Stop'

function Show-Usage {
    @"
Usage: ./validate-inventory.ps1 [-InventoryPath <path>] [-CataloguePath <path>]

Validate an AWS inventory JSON file before downstream agents consume it.

Checks:
  - File exists, is non-empty, and parses as a JSON object
  - Top-level strings: discovery_timestamp, aws_account_id, aws_region
  - aws_regions_scanned: non-empty string array that contains aws_region
  - scope (optional): single-account | organization (organization needs organization_id)
  - iac_sources: non-empty array; type cloudformation|sam|cdk-synth|terraform|console|other;
    migration_path automated|manual; only cloudformation, sam, and cdk-synth may be automated
  - services: non-empty object; each service has service_type, count == resources length,
    and object resources with name (or id), arn (or equivalent), and a region in
    aws_regions_scanned (or "global"); discovery_source, when set, is cloudcontrol|aws-api|tagging-api
  - unmapped_resources: array (may be empty); every entry has resource_type, arn, region,
    reason (not-in-catalogue|tier-manual|no-azure-equivalent), manual_checklist, and matches
    a resource in services (nothing is dropped)
  - coverage: inventoried_count + excluded == tagging_api_resource_count, enumeration_gaps empty
  - When the service catalogue exists, every AWS::<Service>::<Type> resource whose service is
    absent from the catalogue or whose tier is manual is listed in unmapped_resources
"@ | Write-Host
}

function Invoke-ValidationFailure {
    param([string]$Message)

    $Host.UI.WriteErrorLine("❌ $Message")
    exit 1
}

function Test-NonBlank {
    param([object]$Value)

    return $Value -is [string] -and -not [string]::IsNullOrWhiteSpace($Value)
}

function Get-PropertyValue {
    param(
        [object]$Object,
        [string]$Name
    )

    if ($Object -isnot [pscustomobject]) {
        return $null
    }
    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property) {
        return $null
    }
    # The unary comma keeps empty and single-item arrays intact through the pipeline.
    return , $property.Value
}

function Test-HasProperty {
    param(
        [object]$Object,
        [string]$Name
    )

    return $Object -is [pscustomobject] -and $null -ne $Object.PSObject.Properties[$Name]
}

function Get-FirstPropertyValue {
    param(
        [object]$Object,
        [string[]]$Names
    )

    foreach ($name in $Names) {
        $value = Get-PropertyValue -Object $Object -Name $name
        if (Test-NonBlank $value) {
            return $value
        }
    }
    return $null
}

function Get-ResourceKey {
    param([object]$Resource)

    return Get-FirstPropertyValue -Object $Resource -Names @('arn', 'resource_arn', 'identifier', 'resource_id', 'id', 'name', 'url')
}

function Test-NonNegativeInteger {
    param([object]$Value)

    return $Value -is [ValueType] -and $Value -isnot [bool] -and $Value -ge 0 -and $Value % 1 -eq 0
}

if ($Help) {
    Show-Usage
    exit 0
}

Write-Host "==> Validating inventory file: $InventoryPath" -ForegroundColor Cyan

if (-not (Test-Path $InventoryPath -PathType Leaf)) {
    Invoke-ValidationFailure "Inventory file not found: $InventoryPath"
}
if ((Get-Item $InventoryPath).Length -le 0) {
    Invoke-ValidationFailure "Inventory file is empty: $InventoryPath"
}

Write-Host '==> Checking JSON syntax' -ForegroundColor Cyan
try {
    $inventory = Get-Content $InventoryPath -Raw | ConvertFrom-Json
} catch {
    Invoke-ValidationFailure "Inventory file is not valid JSON: $InventoryPath"
}
if ($inventory -isnot [pscustomobject]) {
    Invoke-ValidationFailure 'Inventory root must be a JSON object.'
}

Write-Host '==> Checking top-level schema' -ForegroundColor Cyan
foreach ($requiredKey in @('discovery_timestamp', 'aws_account_id', 'aws_region')) {
    $value = Get-PropertyValue -Object $inventory -Name $requiredKey
    # ConvertFrom-Json materializes ISO timestamp strings as DateTime on some versions.
    $isTimestamp = $requiredKey -eq 'discovery_timestamp' -and $value -is [datetime]
    if (-not $isTimestamp -and -not (Test-NonBlank $value)) {
        Invoke-ValidationFailure "Missing required top-level key: $requiredKey"
    }
}

$regions = Get-PropertyValue -Object $inventory -Name 'aws_regions_scanned'
if ($regions -isnot [System.Array] -or $regions.Count -eq 0) {
    Invoke-ValidationFailure 'aws_regions_scanned must be a non-empty array of region names'
}
foreach ($region in $regions) {
    if (-not (Test-NonBlank $region)) {
        Invoke-ValidationFailure 'aws_regions_scanned entries must be non-blank strings'
    }
}
if ($regions -notcontains $inventory.aws_region) {
    Invoke-ValidationFailure 'aws_regions_scanned must include aws_region'
}

if (Test-HasProperty -Object $inventory -Name 'scope') {
    if ($inventory.scope -notin @('single-account', 'organization')) {
        Invoke-ValidationFailure 'scope must be single-account or organization'
    }
    if ($inventory.scope -eq 'organization' -and -not (Test-NonBlank (Get-PropertyValue -Object $inventory -Name 'organization_id'))) {
        Invoke-ValidationFailure 'scope organization requires a non-blank organization_id'
    }
}

Write-Host '==> Checking IaC sources' -ForegroundColor Cyan
$iacSources = Get-PropertyValue -Object $inventory -Name 'iac_sources'
if ($iacSources -isnot [System.Array] -or $iacSources.Count -eq 0) {
    Invoke-ValidationFailure 'iac_sources must be a non-empty array (use type console when no IaC exists)'
}
$automatedIacTypes = @('cloudformation', 'sam', 'cdk-synth')
for ($index = 0; $index -lt $iacSources.Count; $index++) {
    $source = $iacSources[$index]
    if ($source -isnot [pscustomobject]) {
        Invoke-ValidationFailure "iac_sources[$index] must be an object"
    }
    $type = Get-PropertyValue -Object $source -Name 'type'
    $migrationPath = Get-PropertyValue -Object $source -Name 'migration_path'
    if ($type -isnot [string] -or $type -cnotin @('cloudformation', 'sam', 'cdk-synth', 'terraform', 'console', 'other')) {
        Invoke-ValidationFailure "iac_sources[$index].type must be cloudformation, sam, cdk-synth, terraform, console, or other"
    }
    if ($migrationPath -isnot [string] -or $migrationPath -cnotin @('automated', 'manual')) {
        Invoke-ValidationFailure "iac_sources[$index].migration_path must be automated or manual"
    }
    if ($migrationPath -eq 'automated' -and $type -cnotin $automatedIacTypes) {
        Invoke-ValidationFailure "iac_sources[$index] type $type must use migration_path manual"
    }
}

$services = Get-PropertyValue -Object $inventory -Name 'services'
if ($services -isnot [pscustomobject]) {
    Invoke-ValidationFailure "Top-level key 'services' must be a JSON object."
}
$serviceEntries = @($services.PSObject.Properties)
if ($serviceEntries.Count -eq 0) {
    Invoke-ValidationFailure 'The services object must contain at least one service entry.'
}

Write-Host '==> Checking service entries' -ForegroundColor Cyan
$totalResources = 0
$resourceKeys = [System.Collections.Generic.HashSet[string]]::new()
$typedResources = [System.Collections.Generic.List[object]]::new()
foreach ($serviceEntry in $serviceEntries) {
    $serviceName = $serviceEntry.Name
    $service = $serviceEntry.Value

    if ($service -isnot [pscustomobject]) {
        Invoke-ValidationFailure "Service '$serviceName' must be a JSON object."
    }
    $serviceType = Get-PropertyValue -Object $service -Name 'service_type'
    if (-not (Test-NonBlank $serviceType)) {
        Invoke-ValidationFailure "Service '$serviceName' is missing required field: service_type"
    }
    $count = Get-PropertyValue -Object $service -Name 'count'
    if (-not (Test-NonNegativeInteger $count)) {
        Invoke-ValidationFailure "Service '$serviceName' is missing a valid numeric count field."
    }
    if (-not (Test-HasProperty -Object $service -Name 'resources') -or $service.resources -isnot [System.Array]) {
        Invoke-ValidationFailure "Service '$serviceName' must include a resources array."
    }

    $resources = @($service.resources)
    if ($count -ne $resources.Count) {
        Invoke-ValidationFailure "Service '$serviceName' count does not match resources array length."
    }
    $totalResources += $resources.Count

    for ($index = 0; $index -lt $resources.Count; $index++) {
        $resource = $resources[$index]
        if ($resource -isnot [pscustomobject]) {
            Invoke-ValidationFailure "Service '$serviceName' resource[$index] must be a JSON object."
        }
        if (-not (Get-FirstPropertyValue -Object $resource -Names @('name', 'id', 'identifier'))) {
            Invoke-ValidationFailure "Service '$serviceName' resource[$index] is missing name or id"
        }
        if (-not (Get-FirstPropertyValue -Object $resource -Names @('arn', 'resource_arn', 'resource_id', 'identifier', 'url'))) {
            Invoke-ValidationFailure "Service '$serviceName' resource[$index] is missing arn or equivalent identifier"
        }
        $region = Get-PropertyValue -Object $resource -Name 'region'
        if (-not (Test-NonBlank $region)) {
            Invoke-ValidationFailure "Service '$serviceName' resource[$index] is missing region"
        }
        if ($region -ne 'global' -and $regions -notcontains $region) {
            Invoke-ValidationFailure "Service '$serviceName' resource[$index] region $region is not in aws_regions_scanned"
        }
        if ((Test-HasProperty -Object $resource -Name 'discovery_source') -and
            ($resource.discovery_source -isnot [string] -or $resource.discovery_source -cnotin @('cloudcontrol', 'aws-api', 'tagging-api'))) {
            Invoke-ValidationFailure "Service '$serviceName' resource[$index] discovery_source must be cloudcontrol, aws-api, or tagging-api"
        }

        $key = Get-ResourceKey $resource
        $null = $resourceKeys.Add($key)
        $resourceType = Get-PropertyValue -Object $resource -Name 'resource_type'
        if (-not (Test-NonBlank $resourceType)) {
            $resourceType = $serviceType
        }
        $typedResources.Add([pscustomobject]@{ Type = $resourceType; Key = $key })
    }
}

Write-Host '==> Checking unmapped resources' -ForegroundColor Cyan
if (-not (Test-HasProperty -Object $inventory -Name 'unmapped_resources') -or $inventory.unmapped_resources -isnot [System.Array]) {
    Invoke-ValidationFailure 'unmapped_resources must be an array (use [] when every resource is catalogued)'
}
$unmapped = @($inventory.unmapped_resources)
$unmappedKeys = [System.Collections.Generic.HashSet[string]]::new()
for ($index = 0; $index -lt $unmapped.Count; $index++) {
    $entry = $unmapped[$index]
    if ($entry -isnot [pscustomobject]) {
        Invoke-ValidationFailure "unmapped_resources[$index] must be an object"
    }
    foreach ($field in @('resource_type', 'arn', 'region', 'manual_checklist')) {
        if (-not (Test-NonBlank (Get-PropertyValue -Object $entry -Name $field))) {
            Invoke-ValidationFailure "unmapped_resources[$index] needs non-blank resource_type, arn, region, and manual_checklist"
        }
    }
    $reason = Get-PropertyValue -Object $entry -Name 'reason'
    if ($reason -isnot [string] -or $reason -cnotin @('not-in-catalogue', 'tier-manual', 'no-azure-equivalent')) {
        Invoke-ValidationFailure "unmapped_resources[$index].reason must be not-in-catalogue, tier-manual, or no-azure-equivalent"
    }
    $key = Get-ResourceKey $entry
    if (-not $resourceKeys.Contains($key)) {
        Invoke-ValidationFailure "unmapped_resources[$index] $($entry.arn) is not present in services; record every discovered resource in services"
    }
    $null = $unmappedKeys.Add($key)
}

Write-Host '==> Checking discovery coverage' -ForegroundColor Cyan
$coverage = Get-PropertyValue -Object $inventory -Name 'coverage'
if ($coverage -isnot [pscustomobject]) {
    Invoke-ValidationFailure 'coverage must be an object'
}
$taggingCount = Get-PropertyValue -Object $coverage -Name 'tagging_api_resource_count'
$inventoriedCount = Get-PropertyValue -Object $coverage -Name 'inventoried_count'
if (-not (Test-NonNegativeInteger $taggingCount) -or -not (Test-NonNegativeInteger $inventoriedCount)) {
    Invoke-ValidationFailure 'coverage.tagging_api_resource_count and coverage.inventoried_count must be non-negative integers'
}
$excluded = Get-PropertyValue -Object $coverage -Name 'excluded'
$gaps = Get-PropertyValue -Object $coverage -Name 'enumeration_gaps'
if ($excluded -isnot [System.Array] -or $gaps -isnot [System.Array]) {
    Invoke-ValidationFailure 'coverage.excluded and coverage.enumeration_gaps must be arrays'
}
if ($gaps.Count -gt 0) {
    Invoke-ValidationFailure 'coverage.enumeration_gaps is not empty; Phase 1 is BLOCKED until enumeration completes'
}
foreach ($item in $excluded) {
    if (-not (Test-NonBlank (Get-PropertyValue -Object $item -Name 'arn')) -or -not (Test-NonBlank (Get-PropertyValue -Object $item -Name 'reason'))) {
        Invoke-ValidationFailure 'coverage.excluded entries need non-blank arn and reason'
    }
}
if (($inventoriedCount + $excluded.Count) -ne $taggingCount) {
    Invoke-ValidationFailure "coverage: inventoried_count + excluded ($($inventoriedCount + $excluded.Count)) != tagging_api_resource_count ($taggingCount)"
}
if ($inventoriedCount -gt $totalResources) {
    Invoke-ValidationFailure "coverage.inventoried_count ($inventoriedCount) exceeds resources in services ($totalResources)"
}

if (Test-Path $CataloguePath -PathType Leaf) {
    Write-Host "==> Checking catalogue routing: $CataloguePath" -ForegroundColor Cyan
    try {
        $catalogue = Get-Content $CataloguePath -Raw | ConvertFrom-Json -AsHashtable
    } catch {
        Invoke-ValidationFailure "Service catalogue is not valid JSON with a services object: $CataloguePath"
    }
    if ($catalogue -isnot [hashtable] -or $catalogue['services'] -isnot [hashtable]) {
        Invoke-ValidationFailure "Service catalogue is not valid JSON with a services object: $CataloguePath"
    }
    foreach ($item in $typedResources) {
        if ($item.Type -notmatch '^AWS::[A-Za-z0-9]+::[A-Za-z0-9]+$') {
            continue
        }
        $prefix = ($item.Type -split '::')[0..1] -join '::'
        $entry = $catalogue['services'][$prefix]
        $why = $null
        if ($null -eq $entry) {
            $why = 'not-in-catalogue'
        } else {
            $tier = $entry['tier']
            if ($entry['resource_types'] -is [hashtable] -and $entry['resource_types'][$item.Type] -is [hashtable] -and
                $entry['resource_types'][$item.Type].ContainsKey('tier')) {
                $tier = $entry['resource_types'][$item.Type]['tier']
            }
            if ($tier -eq 'manual') {
                $why = 'tier-manual'
            }
        }
        if ($why -and -not $unmappedKeys.Contains($item.Key)) {
            Invoke-ValidationFailure "$($item.Type) resource $($item.Key) is $why but missing from unmapped_resources"
        }
    }
} else {
    Write-Warning "Service catalogue not found ($CataloguePath); skipping catalogue routing check"
}

Write-Host "✅ Inventory valid: $($serviceEntries.Count) services, $totalResources total resources, $($unmapped.Count) unmapped, $($regions.Count) regions scanned" -ForegroundColor Green
exit 0
