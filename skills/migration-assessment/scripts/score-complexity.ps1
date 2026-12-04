#Requires -Version 7.0
<#
.SYNOPSIS
    Prints a quick migration complexity summary from aws-inventory.json.

.DESCRIPTION
    Reads aws-inventory.json and, when available, parses the Service Complexity
    Matrix from assessment-report.md (or legacy migration-assessment.md). If the
    assessment file is missing, the script applies the default tiers listed in
    references/complexity-scoring.md. Lambda is never Low. Services without a
    default tier, and services with resources in unmapped_resources, score High
    and are written to stderr as "UNMAPPED: <service>".

    Exit codes: 0 summary printed, 1 inventory missing or invalid.

.PARAMETER InventoryPath
    Path to the inventory JSON file.
    Defaults to outputs/aws-migration-artifacts/aws-inventory.json.

.EXAMPLE
    .\score-complexity.ps1

.EXAMPLE
    .\score-complexity.ps1 -InventoryPath "outputs/aws-migration-artifacts/aws-inventory.json"
#>

[CmdletBinding()]
param(
    [string]$InventoryPath = 'outputs/aws-migration-artifacts/aws-inventory.json',
    [switch]$Help
)

$ErrorActionPreference = 'Stop'

function Show-Usage {
    @"
Usage: ./score-complexity.ps1 [-InventoryPath <path>]

Read aws-inventory.json and print a quick migration complexity summary.
If assessment-report.md (or legacy migration-assessment.md) exists beside the
inventory file, the script parses its Service Complexity Matrix. Otherwise it applies
the default tiers in references/complexity-scoring.md. Services without a default tier
and services listed in unmapped_resources score High and are printed to stderr as
"UNMAPPED: <service>".
"@ | Write-Host
}

function Get-TierRank {
    param([string]$Tier)

    switch ((ConvertTo-NormalizedTier $Tier)) {
        'Low'      { return 1 }
        'Medium'   { return 2 }
        'High'     { return 3 }
        'Critical' { return 4 }
        default    { return 0 }
    }
}

function ConvertTo-NormalizedTier {
    param([string]$Tier)

    switch (($Tier ?? '').ToLowerInvariant()) {
        'low'      { return 'Low' }
        'medium'   { return 'Medium' }
        'high'     { return 'High' }
        'critical' { return 'Critical' }
        default    { return $Tier }
    }
}

function Get-MaxTier {
    param(
        [string]$Current,
        [string]$Candidate
    )

    if ((Get-TierRank $Candidate) -gt (Get-TierRank $Current)) {
        return $Candidate
    }

    return $Current
}

function Get-NormalizedServiceKey {
    param([string]$Value)

    return (($Value ?? '') -replace '[^a-zA-Z0-9]', '').ToLowerInvariant()
}

function Get-ServiceDisplayName {
    param(
        [string]$ServiceKey,
        [string]$ServiceType
    )

    switch (Get-NormalizedServiceKey $ServiceKey) {
        'lambda'      { return 'Lambda' }
        's3'          { return 'S3' }
        'rds'         { return 'RDS' }
        'dynamodb'    { return 'DynamoDB' }
        'cognito'     { return 'Cognito' }
        'ecs'         { return 'ECS' }
        'eks'         { return 'EKS' }
        'elasticache' { return 'ElastiCache' }
        'sqs'         { return 'SQS' }
        'sns'         { return 'SNS' }
        'eventbridge' { return 'EventBridge' }
        'apigateway'  { return 'API Gateway' }
        'cloudfront'  { return 'CloudFront' }
        'route53'     { return 'Route53' }
        'vpc'         { return 'VPC' }
        'iam'         { return 'IAM' }
        default {
            if (-not [string]::IsNullOrWhiteSpace($ServiceType) -and $ServiceType -ne $ServiceKey) {
                return $ServiceType
            }
            return $ServiceKey
        }
    }
}

function Get-ServiceCandidate {
    param([string[]]$Value)

    foreach ($item in $Value) {
        if ($item -match '^AWS::([A-Za-z0-9]+)::([A-Za-z0-9]+)$') {
            $Matches[1]
            $Matches[2]
        } elseif (-not [string]::IsNullOrWhiteSpace($item)) {
            $item
        }
    }
}

# Returns the default tier, or $null when the service has no default tier.
function Get-DefaultTierForService {
    param(
        [string]$ServiceKey,
        [string]$ServiceType
    )

    $defaultTiers = @{
        'lambda' = 'Medium'; 'awslambda' = 'Medium'; 'lambdafunction' = 'Medium'
        's3' = 'Low'; 'amazons3' = 'Low'
        'rds' = 'Medium'; 'amazonrds' = 'Medium'
        'dynamodb' = 'Medium'; 'amazondynamodb' = 'Medium'
        'cognito' = 'High'; 'amazoncognito' = 'High'
        'ecs' = 'High'; 'amazonecs' = 'High'
        'eks' = 'High'; 'amazoneks' = 'High'
        'elasticache' = 'Medium'; 'amazonelasticache' = 'Medium'
        'sqs' = 'Low'; 'amazonsqs' = 'Low'
        'sns' = 'Low'; 'amazonsns' = 'Low'
        'eventbridge' = 'Medium'; 'amazoneventbridge' = 'Medium'; 'cloudwatchevents' = 'Medium'; 'events' = 'Medium'
        'apigateway' = 'Medium'; 'apigatewayv2' = 'Medium'; 'amazonapigateway' = 'Medium'; 'restapi' = 'Medium'; 'httpapi' = 'Medium'; 'websocketapi' = 'Medium'
        'cloudfront' = 'Low'; 'amazoncloudfront' = 'Low'
        'route53' = 'Low'; 'amazonroute53' = 'Low'
        'vpc' = 'Medium'; 'amazonvpc' = 'Medium'
        'iam' = 'High'; 'awsiam' = 'High'
    }

    foreach ($candidate in (Get-ServiceCandidate @($ServiceKey, $ServiceType))) {
        $normalized = Get-NormalizedServiceKey $candidate
        if ($defaultTiers.ContainsKey($normalized)) {
            return $defaultTiers[$normalized]
        }
    }

    return $null
}

function Get-ResourceKey {
    param([object]$Resource)

    foreach ($name in @('arn', 'resource_arn', 'identifier', 'resource_id', 'id', 'name')) {
        $property = $Resource.PSObject.Properties[$name]
        if ($null -ne $property -and $property.Value -is [string] -and -not [string]::IsNullOrWhiteSpace($property.Value)) {
            return $property.Value
        }
    }
    return $null
}

function Get-EffortForTier {
    param([string]$Tier)

    switch ($Tier) {
        'Low'      { return 2.0 }
        'Medium'   { return 5.0 }
        'High'     { return 10.0 }
        'Critical' { return 15.0 }
        default    { return 5.0 }
    }
}

function Get-EffortFromCell {
    param([string]$Cell)

    $cellMatches = [regex]::Matches((($Cell ?? '') -replace '[–—]', '-'), '[0-9]+(\.[0-9]+)?')
    if ($cellMatches.Count -eq 0) {
        return 0.0
    }

    if ($cellMatches.Count -eq 1) {
        return [double]$cellMatches[0].Value
    }

    return (([double]$cellMatches[0].Value) + ([double]$cellMatches[1].Value)) / 2
}

function Format-Number {
    param([double]$Value)

    if ($Value -eq [math]::Truncate($Value)) {
        return [string][int]$Value
    }

    return ('{0:N1}' -f $Value)
}

function Add-ServiceSummary {
    param(
        [hashtable]$Rows,
        [string]$Service,
        [int]$Count,
        [string]$Complexity,
        [double]$Effort
    )

    $Complexity = ConvertTo-NormalizedTier $Complexity

    if ($Rows.ContainsKey($Service)) {
        $Rows[$Service].Count += $Count
        $Rows[$Service].Complexity = Get-MaxTier $Rows[$Service].Complexity $Complexity
        $Rows[$Service].Effort += $Effort
        return
    }

    $Rows[$Service] = [pscustomobject]@{
        Service    = $Service
        Count      = $Count
        Complexity = $Complexity
        Effort     = $Effort
    }
}

function Invoke-ComplexitySummary {
    param(
        [string]$Path
    )

    Write-Host "==> Reading AWS inventory: $Path" -ForegroundColor Cyan
    if (-not (Test-Path $Path -PathType Leaf)) {
        throw "Inventory file not found: $Path"
    }

    $inventory = (Get-Content $Path -Raw) | ConvertFrom-Json
    $serviceEntries = @($inventory.services.PSObject.Properties)
    if ($serviceEntries.Count -eq 0) {
        throw 'Inventory file must contain a non-empty services object.'
    }

    $inventoryDirectory = Split-Path $Path -Parent
    $assessmentPath = Join-Path $inventoryDirectory 'assessment-report.md'
    $legacyAssessmentPath = Join-Path $inventoryDirectory 'migration-assessment.md'
    if (-not (Test-Path $assessmentPath -PathType Leaf) -and (Test-Path $legacyAssessmentPath -PathType Leaf)) {
        $assessmentPath = $legacyAssessmentPath
    }
    $rows = @{}
    $parsedRows = 0

    if ((Test-Path $assessmentPath -PathType Leaf) -and ((Get-Item $assessmentPath).Length -gt 0)) {
        $assessmentLines = Get-Content $assessmentPath
        if ($assessmentLines -match '^## Service Complexity Matrix') {
            Write-Host "==> Parsing Service Complexity Matrix: $assessmentPath" -ForegroundColor Cyan
            $inMatrix = $false
            foreach ($line in $assessmentLines) {
                if ($line -match '^## Service Complexity Matrix') {
                    $inMatrix = $true
                    continue
                }

                if ($inMatrix -and $line -match '^##\s+') {
                    break
                }

                if (-not $inMatrix -or -not $line.StartsWith('|')) {
                    continue
                }

                if ($line -match '^\|\s*Service\s*\|' -or $line -match '^\|\s*-') {
                    continue
                }

                $parts = $line.Split('|')
                if ($parts.Count -lt 6) {
                    continue
                }

                $service = $parts[1].Trim()
                $countText = $parts[3].Trim()
                $complexity = $parts[4].Trim()
                $effortText = $parts[5].Trim()

                $countValue = 0
                if ([string]::IsNullOrWhiteSpace($service) -or -not [int]::TryParse($countText, [ref]$countValue) -or [string]::IsNullOrWhiteSpace($complexity)) {
                    continue
                }

                Add-ServiceSummary -Rows $rows -Service $service -Count $countValue -Complexity $complexity -Effort (Get-EffortFromCell $effortText)
                $parsedRows++
            }
        }
    }

    if ($parsedRows -eq 0) {
        Write-Host '==> No usable Service Complexity Matrix found; applying default complexity rules' -ForegroundColor Yellow
        $unmappedKeys = @()
        $unmappedTypes = @()
        if ($inventory.PSObject.Properties.Name -contains 'unmapped_resources') {
            foreach ($entry in @($inventory.unmapped_resources)) {
                if ($entry -isnot [pscustomobject]) {
                    continue
                }
                $key = Get-ResourceKey $entry
                if ($key) {
                    $unmappedKeys += $key
                }
                if ($entry.PSObject.Properties.Name -contains 'resource_type') {
                    $unmappedTypes += [string]$entry.resource_type
                }
            }
        }

        foreach ($serviceEntry in $serviceEntries) {
            $serviceKey = $serviceEntry.Name
            $service = $serviceEntry.Value
            $countValue = 0

            if ($service.PSObject.Properties.Name -contains 'count' -and [int]::TryParse([string]$service.count, [ref]$countValue)) {
                $null = $countValue
            } else {
                $countValue = @($service.resources).Count
            }

            $serviceType = if ($service.PSObject.Properties.Name -contains 'service_type') { [string]$service.service_type } else { $serviceKey }
            $complexity = Get-DefaultTierForService -ServiceKey $serviceKey -ServiceType $serviceType
            $isUnmapped = $false
            foreach ($resource in @($service.resources)) {
                if ($resource -isnot [pscustomobject]) {
                    continue
                }
                $resourceType = if ($resource.PSObject.Properties.Name -contains 'resource_type') { [string]$resource.resource_type } else { $serviceType }
                if ($unmappedKeys -contains (Get-ResourceKey $resource) -or $unmappedTypes -contains $resourceType) {
                    $isUnmapped = $true
                }
            }
            if ($unmappedTypes -contains $serviceType) {
                $isUnmapped = $true
            }
            if ($null -eq $complexity -or $isUnmapped) {
                $complexity = 'High'
                $Host.UI.WriteErrorLine("UNMAPPED: $serviceKey ($serviceType)")
            }
            $serviceName = Get-ServiceDisplayName -ServiceKey $serviceKey -ServiceType $serviceType
            $effort = (Get-EffortForTier $complexity) * $countValue

            Add-ServiceSummary -Rows $rows -Service $serviceName -Count $countValue -Complexity $complexity -Effort $effort
            $parsedRows++
        }
    }

    if ($parsedRows -eq 0) {
        throw 'No service entries were found to score.'
    }

    $sortedRows = $rows.Values | Sort-Object Service
    $tierCounts = @{ Low = 0; Medium = 0; High = 0; Critical = 0 }
    $totalEffort = 0.0
    $overallRisk = 'Low'

    Write-Host ''
    Write-Host '| Service | Count | Complexity | Estimated Effort (days) |'
    Write-Host '|---|---:|---|---:|'
    foreach ($row in $sortedRows) {
        Write-Host "| $($row.Service) | $($row.Count) | $($row.Complexity) | $(Format-Number $row.Effort) |"
        $tierCounts[$row.Complexity]++
        $totalEffort += $row.Effort
        $overallRisk = Get-MaxTier $overallRisk $row.Complexity
    }

    Write-Host ''
    Write-Host "Complexity tiers: Low=$($tierCounts.Low), Medium=$($tierCounts.Medium), High=$($tierCounts.High), Critical=$($tierCounts.Critical)"
    Write-Host "Total services: $($sortedRows.Count)"
    Write-Host "Total effort estimate: $(Format-Number $totalEffort) days"
    Write-Host "Overall risk level: $overallRisk"
}

if ($Help) {
    Show-Usage
    exit 0
}

try {
    Invoke-ComplexitySummary -Path $InventoryPath
} catch {
    $Host.UI.WriteErrorLine("❌ $($_.Exception.Message)")
    exit 1
}

exit 0
