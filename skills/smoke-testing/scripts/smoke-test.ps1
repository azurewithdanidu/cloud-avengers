#Requires -Version 7.0
<#
.SYNOPSIS
    Runs post-deployment smoke tests against a deployed Azure environment.

.DESCRIPTION
    Executes the following checks and writes a report to
    outputs/deployment-validation/smoke-test-report.md

    Checks run:
      1. Function health        - anonymous GET /api/health must return 200 {"status":"ok"}
      1b. APIM gateway health   - GET <gateway>/<ApimHealthPath> must return 200 (when -ApimGatewayUrl)
      2. Managed identity       - principalId must be non-empty
      3. Key Vault secret read  - TestSecret must be resolvable
      4. Data services, each only when its parameters are supplied:
         Blob write/read/delete, Cosmos DB data-plane write/read/delete,
         Service Bus send (expects HTTP 201)
      5. Log Analytics ingestion - at least one AzureActivity row

    Data-writing checks run only when their parameters are passed; pass them only inside
    the write scope of outputs/deployment/approval-record.md. Test data is deleted or
    expires after 60 seconds.

.PARAMETER ResourceGroup
    Resource group that holds the Function App. Read it from the compute group's
    deployment output resourceGroupName.

.PARAMETER Environment
    Target environment: dev | staging | prod

.PARAMETER FunctionAppName
    Name of the Azure Function App to test. Used for endpoint + identity checks.

.PARAMETER KeyVaultName
    Name of the Key Vault. Used for secret resolution check.

.PARAMETER StorageAccountName
    If supplied, runs Blob Storage write/read/delete smoke test.

.PARAMETER CosmosAccountName
    With -CosmosDatabase and -CosmosContainer, runs a Cosmos DB data-plane
    write/read/delete through https://<account>.documents.azure.com (Entra token).

.PARAMETER ServiceBusNamespace
    With -ServiceBusQueueName, sends one smoke-test message (expects HTTP 201).

.PARAMETER ApimGatewayUrl
    API Management gateway URL (for example https://apim-orders-dev.azure-api.net).
    The subscription key, if required, is read from $env:APIM_SUBSCRIPTION_KEY.

.PARAMETER ApimHealthPath
    Path of the health operation behind APIM (default: api/health).

.PARAMETER LogAnalyticsWorkspaceId
    If supplied, runs Log Analytics ingestion check.

.PARAMETER Subscription
    Azure subscription ID. Defaults to current az account.

.EXAMPLE
    .\smoke-test.ps1 `
        -ResourceGroup "rg-orders-compute-dev-aue" `
        -Environment dev `
        -FunctionAppName "func-orders-dev" `
        -ApimGatewayUrl "https://apim-orders-dev.azure-api.net" `
        -KeyVaultName "dev-myapp-kv" `
        -StorageAccountName "devmyappstor" `
        -LogAnalyticsWorkspaceId "00000000-0000-0000-0000-000000000000"
#>

[CmdletBinding()]
param (
    [Parameter(Mandatory)] [string]$ResourceGroup,
    [Parameter(Mandatory)] [ValidateSet('dev','staging','prod')] [string]$Environment,
    [Parameter(Mandatory)] [string]$FunctionAppName,
    [Parameter(Mandatory)] [string]$KeyVaultName,

    [string]$StorageAccountName       = '',
    [string]$StorageContainerName     = 'uploads',
    [string]$CosmosAccountName        = '',
    [string]$CosmosDatabase           = '',
    [string]$CosmosContainer          = '',
    [string]$ServiceBusNamespace      = '',
    [string]$ServiceBusQueueName      = '',
    [string]$LogAnalyticsWorkspaceId  = '',
    [string]$Subscription             = '',
    [string]$ApimGatewayUrl           = '',
    [string]$ApimHealthPath           = 'api/health'
)

$ErrorActionPreference = 'Continue'   # keep going to collect all results
$passed = 0; $failed = 0
$rows   = [System.Collections.Generic.List[hashtable]]::new()
$outDir = 'outputs/deployment-validation'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$subArgs = if ($Subscription) { @('--subscription', $Subscription) } else { @() }

function Add-Row {
    param([string]$Check, [string]$Result, [string]$Details)
    $rows.Add(@{ Check = $Check; Result = $Result; Details = $Details })
    $color = if ($Result -eq 'PASS') { 'Green' } else { 'Red' }
    Write-Host "  [$Result] $Check — $Details" -ForegroundColor $color
    if ($Result -eq 'PASS') { $Script:passed++ } else { $Script:failed++ }
}

Write-Host "`n==> Smoke Tests: $Environment / $FunctionAppName`n" -ForegroundColor Cyan

function Invoke-SmokeRequest {
    param([string]$Method, [string]$Uri, [hashtable]$Headers = @{}, [string]$Body = '')
    $requestArgs = @{
        Method             = $Method
        Uri                = $Uri
        Headers            = $Headers
        UseBasicParsing    = $true
        SkipHttpErrorCheck = $true
        TimeoutSec         = 30
        # Cosmos DB Entra and Service Bus BrokerProperties headers are not RFC-shaped.
        SkipHeaderValidation = $true
    }
    if ($Body) { $requestArgs.Body = $Body }
    Invoke-WebRequest @requestArgs
}

# ── 1. Function App health endpoint (anonymous GET /api/health -> 200 {"status":"ok"}) ──
Write-Host "Check 1 - Function App health endpoint"
try {
    $funcHost = az functionapp show `
        --name $FunctionAppName `
        --resource-group $ResourceGroup `
        @subArgs `
        --query defaultHostName -o tsv

    if (-not $funcHost) {
        Add-Row "Function health /api/health" "FAIL" "Could not resolve Function App hostname"
    } else {
        $response = Invoke-SmokeRequest -Method GET -Uri "https://$funcHost/api/health"
        $code = [int]$response.StatusCode
        $healthStatus = try { ($response.Content | ConvertFrom-Json).status } catch { $null }

        if ($code -eq 200 -and $healthStatus -eq 'ok') {
            Add-Row "Function health /api/health" "PASS" 'HTTP 200 {"status":"ok"}'
        } elseif ($code -eq 200) {
            Add-Row "Function health /api/health" "FAIL" 'HTTP 200 but body is not {"status":"ok"}'
        } else {
            Add-Row "Function health /api/health" "FAIL" "HTTP $code (expected 200 from the anonymous health route)"
        }
    }
} catch {
    Add-Row "Function health /api/health" "FAIL" "Exception: $_"
}

# ── 1b. API Management gateway (AWS API Gateway target) ──────────────────────
if ($ApimGatewayUrl) {
    Write-Host "Check 1b - API Management gateway"
    $apimUrl = "$($ApimGatewayUrl.TrimEnd('/'))/$($ApimHealthPath.TrimStart('/'))"
    try {
        $apimHeaders = @{}
        if ($env:APIM_SUBSCRIPTION_KEY) { $apimHeaders['Ocp-Apim-Subscription-Key'] = $env:APIM_SUBSCRIPTION_KEY }
        $code = [int](Invoke-SmokeRequest -Method GET -Uri $apimUrl -Headers $apimHeaders).StatusCode
        if ($code -eq 200) {
            Add-Row "APIM gateway health" "PASS" "HTTP 200 from $apimUrl"
        } elseif ($code -eq 401 -and -not $env:APIM_SUBSCRIPTION_KEY) {
            Add-Row "APIM gateway health" "FAIL" "HTTP 401 from $apimUrl; set APIM_SUBSCRIPTION_KEY"
        } else {
            Add-Row "APIM gateway health" "FAIL" "HTTP $code from $apimUrl"
        }
    } catch {
        Add-Row "APIM gateway health" "FAIL" "Exception: $_"
    }
}

# ── 2. Managed Identity ──────────────────────────────────────────────────────
Write-Host "Check 2 — Managed identity"
try {
    $principalId = az functionapp identity show `
        --name $FunctionAppName `
        --resource-group $ResourceGroup `
        @subArgs `
        --query principalId -o tsv

    if ($principalId -and $principalId -ne 'null') {
        Add-Row "Managed identity" "PASS" "principalId: $principalId"
    } else {
        Add-Row "Managed identity" "FAIL" "No system-assigned managed identity found"
    }
} catch {
    Add-Row "Managed identity" "FAIL" "Exception: $_"
}

# ── 3. Key Vault Secret Read ─────────────────────────────────────────────────
Write-Host "Check 3 — Key Vault secret resolution"
try {
    $secretValue = az keyvault secret show `
        --vault-name $KeyVaultName `
        --name "TestSecret" `
        @subArgs `
        --query value -o tsv 2>&1

    if ($LASTEXITCODE -eq 0 -and $secretValue) {
        Add-Row "Key Vault secret read" "PASS" "TestSecret resolved"
    } else {
        Add-Row "Key Vault secret read" "FAIL" "Could not read TestSecret: $secretValue"
    }
} catch {
    Add-Row "Key Vault secret read" "FAIL" "Exception: $_"
}

# ── 4a. Blob Storage smoke test ──────────────────────────────────────────────
if ($StorageAccountName) {
    Write-Host "Check 4 — Blob Storage write/read/delete"
    $testBlob = "smoke-test-$(Get-Date -Format 'yyyyMMddHHmmss').txt"
    try {
        az storage blob upload `
            --account-name $StorageAccountName `
            --container-name $StorageContainerName `
            --name $testBlob `
            --data "smoke-test $(Get-Date -Format o)" `
            --auth-mode login `
            @subArgs *>$null

        $exists = az storage blob show `
            --account-name $StorageAccountName `
            --container-name $StorageContainerName `
            --name $testBlob `
            --auth-mode login `
            @subArgs `
            --query name -o tsv 2>&1

        if ($exists -eq $testBlob) {
            az storage blob delete `
                --account-name $StorageAccountName `
                --container-name $StorageContainerName `
                --name $testBlob `
                --auth-mode login `
                @subArgs *>$null
            Add-Row "Blob Storage write/read/delete" "PASS" "Test blob created, verified, deleted"
        } else {
            Add-Row "Blob Storage write/read/delete" "FAIL" "Blob not found after upload"
        }
    } catch {
        Add-Row "Blob Storage write/read/delete" "FAIL" "Exception: $_"
    }
}

# ── 4b. Cosmos DB (NoSQL) data-plane write/read/delete ──────────────────────
# Uses the data-plane REST API with a Microsoft Entra token. The caller needs a Cosmos DB
# data-plane role (for example Cosmos DB Built-in Data Contributor) on the account.
if ($CosmosAccountName -or $CosmosDatabase -or $CosmosContainer) {
    Write-Host "Check 4b - Cosmos DB write/read/delete"
    try {
        if (-not ($CosmosAccountName -and $CosmosDatabase -and $CosmosContainer)) {
            Add-Row "Cosmos DB write/read/delete" "FAIL" "-CosmosAccountName, -CosmosDatabase and -CosmosContainer are all required"
        } else {
            $cosmosToken = az account get-access-token --resource "https://cosmos.azure.com" @subArgs --query accessToken -o tsv
            if (-not $cosmosToken) {
                Add-Row "Cosmos DB write/read/delete" "FAIL" "Could not get an Entra token for https://cosmos.azure.com"
            } else {
                $cosmosBase = "https://$CosmosAccountName.documents.azure.com/dbs/$CosmosDatabase/colls/$CosmosContainer"
                $cosmosHeaders = @{
                    'Authorization' = "type%3Daad%26ver%3D1.0%26sig%3D$cosmosToken"
                    'x-ms-version'  = '2018-12-31'
                    'x-ms-date'     = [DateTime]::UtcNow.ToString('r')
                }
                $meta = Invoke-SmokeRequest -Method GET -Uri $cosmosBase -Headers $cosmosHeaders
                $pkPaths = if ([int]$meta.StatusCode -eq 200) { @(($meta.Content | ConvertFrom-Json).partitionKey.paths) } else { @() }
                if (-not $pkPaths) {
                    Add-Row "Cosmos DB write/read/delete" "FAIL" "Container metadata read returned HTTP $([int]$meta.StatusCode)"
                } else {
                    $testId = "smoke-test-$(Get-Date -Format 'yyyyMMddHHmmss')"
                    $doc = [ordered]@{ id = $testId; smokeTest = $true; ttl = 60 }
                    foreach ($path in $pkPaths) {
                        $segments = $path.TrimStart('/').Split('/')
                        $node = $doc
                        for ($i = 0; $i -lt $segments.Count - 1; $i++) {
                            if (-not $node.Contains($segments[$i])) { $node[$segments[$i]] = [ordered]@{} }
                            $node = $node[$segments[$i]]
                        }
                        $node[$segments[-1]] = $testId
                    }
                    $docHeaders = $cosmosHeaders.Clone()
                    $docHeaders['x-ms-documentdb-partitionkey'] = ConvertTo-Json -InputObject @($pkPaths | ForEach-Object { $testId }) -Compress
                    $createHeaders = $docHeaders.Clone()
                    $createHeaders['Content-Type'] = 'application/json'

                    $create = [int](Invoke-SmokeRequest -Method POST -Uri "$cosmosBase/docs" -Headers $createHeaders -Body ($doc | ConvertTo-Json -Depth 10 -Compress)).StatusCode
                    if ($create -ne 201) {
                        Add-Row "Cosmos DB write/read/delete" "FAIL" "Create document returned HTTP $create (expected 201)"
                    } else {
                        $read   = [int](Invoke-SmokeRequest -Method GET -Uri "$cosmosBase/docs/$testId" -Headers $docHeaders).StatusCode
                        $delete = [int](Invoke-SmokeRequest -Method DELETE -Uri "$cosmosBase/docs/$testId" -Headers $docHeaders).StatusCode
                        if ($read -eq 200 -and $delete -eq 204) {
                            Add-Row "Cosmos DB write/read/delete" "PASS" "Document $testId created (201), read (200), deleted (204)"
                        } else {
                            Add-Row "Cosmos DB write/read/delete" "FAIL" "Read HTTP $read (expected 200), delete HTTP $delete (expected 204)"
                        }
                    }
                }
            }
        }
    } catch {
        Add-Row "Cosmos DB write/read/delete" "FAIL" "Exception: $_"
    }
}

# ── 4c. Service Bus queue send ───────────────────────────────────────────────
# Sends one message with a 60 s time-to-live and Label "smoke-test". The caller needs
# Azure Service Bus Data Sender on the queue. Consumers should ignore Label "smoke-test".
if ($ServiceBusNamespace -or $ServiceBusQueueName) {
    Write-Host "Check 4c - Service Bus send"
    try {
        if (-not ($ServiceBusNamespace -and $ServiceBusQueueName)) {
            Add-Row "Service Bus message send" "FAIL" "-ServiceBusNamespace and -ServiceBusQueueName are both required"
        } else {
            $sbToken = az account get-access-token --resource "https://servicebus.azure.net" @subArgs --query accessToken -o tsv
            if (-not $sbToken) {
                Add-Row "Service Bus message send" "FAIL" "Could not get an Entra token for https://servicebus.azure.net"
            } else {
                $sbUrl = "https://$ServiceBusNamespace.servicebus.windows.net/$ServiceBusQueueName/messages"
                $sbHeaders = @{
                    'Authorization'    = "Bearer $sbToken"
                    'Content-Type'     = 'application/json'
                    'BrokerProperties' = '{"TimeToLive":60,"Label":"smoke-test"}'
                }
                $code = [int](Invoke-SmokeRequest -Method POST -Uri $sbUrl -Headers $sbHeaders -Body '{"smokeTest":true}').StatusCode
                if ($code -eq 201) {
                    Add-Row "Service Bus message send" "PASS" "HTTP 201, message sent to $ServiceBusQueueName"
                } else {
                    Add-Row "Service Bus message send" "FAIL" "HTTP $code from $sbUrl (expected 201)"
                }
            }
        }
    } catch {
        Add-Row "Service Bus message send" "FAIL" "Exception: $_"
    }
}

# ── 5. Log Analytics ingestion ───────────────────────────────────────────────
if ($LogAnalyticsWorkspaceId) {
    Write-Host "Check 5 — Log Analytics ingestion"
    try {
        $rows_la = az monitor log-analytics query `
            --workspace $LogAnalyticsWorkspaceId `
            --analytics-query "AzureActivity | take 5" `
            --output json 2>&1 | ConvertFrom-Json

        if ($rows_la.Count -gt 0) {
            Add-Row "Log Analytics ingestion" "PASS" "$($rows_la.Count) AzureActivity row(s) returned"
        } else {
            Add-Row "Log Analytics ingestion" "FAIL" "No rows — ingestion may not have started yet (wait 5-10 min)"
        }
    } catch {
        Add-Row "Log Analytics ingestion" "FAIL" "Exception: $_"
    }
}

# ── Write report ─────────────────────────────────────────────────────────────
$status = if ($failed -gt 0) { 'FAILED' } else { 'PASSED' }
$tableRows = $rows | ForEach-Object { "| $($_.Check) | $($_.Result) | $($_.Details) |" }

$report = @"
# Smoke Test Report — $Environment
## Status: $status

**Date:** $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') UTC
**Function App:** $FunctionAppName
**Resource Group:** $ResourceGroup

| Check | Result | Details |
|---|---|---|
$($tableRows -join "`n")

## Summary
- Passed: $passed
- Failed: $failed
"@

$reportFile = "$outDir/smoke-test-report.md"
$report | Out-File $reportFile -Encoding utf8
Write-Host "`nReport written to $reportFile"

# ── Exit ─────────────────────────────────────────────────────────────────────
Write-Host ""
if ($failed -gt 0) {
    Write-Host "RESULT: FAILED ($failed check(s) failed)" -ForegroundColor Red
    exit 1
}
Write-Host "RESULT: PASSED ($passed check(s))" -ForegroundColor Green
