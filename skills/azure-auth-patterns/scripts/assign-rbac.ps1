#Requires -Version 7.0
<#
.SYNOPSIS
    Assigns an Azure built-in RBAC role, or a Cosmos DB data-plane role, to a
    managed identity or principal.

.DESCRIPTION
    Thin wrapper around 'az role assignment create' that pre-populates the
    correct built-in role GUIDs for the most common migration-factory roles.
    Accepts either a friendly role name or any GUID.

    Cosmos DB for NoSQL data-plane roles (CosmosDBDataContributor and
    CosmosDBDataReader) are not Azure RBAC roles. For them the script calls
    'az cosmosdb sql role assignment create'; -Scope must be the Cosmos DB
    account resource ID and -DataScope selects the data-plane scope.

.PARAMETER PrincipalId
    Object ID of the managed identity or service principal.

.PARAMETER Scope
    Full resource ID or management-group path to assign the role at.
    Example: "/subscriptions/.../resourceGroups/rg-orders-data-prod-aue"
             "/subscriptions/.../resourceGroups/rg-orders-data-prod-aue/providers/Microsoft.Storage/storageAccounts/myacct"
    For Cosmos DB data-plane roles, the Cosmos DB account resource ID:
             "/subscriptions/.../resourceGroups/rg-orders-data-prod-aue/providers/Microsoft.DocumentDB/databaseAccounts/cosmos-orders-prod"

.PARAMETER Role
    Built-in role name or GUID.
    Pre-defined shortcuts:
      StorageBlobDataContributor   — ba92f5b4-2d11-453d-a403-e96b0029c9fe
      StorageBlobDataReader        — 2a2b9908-6ea1-4ae2-8e65-a410df84e7d1
      KeyVaultSecretsUser          — 4633458b-17de-408a-b874-0445c86b69e6
      KeyVaultSecretsOfficer       — b86a8fe4-44ce-4948-aee5-eccb2c155cd7
      ServiceBusDataSender         — 69a216fc-b8fb-44d8-bc22-1f3c2cd27a39
      ServiceBusDataReceiver       — 4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0
      CosmosDBDataContributor      — 00000000-0000-0000-0000-000000000002 (Cosmos DB data plane)
      CosmosDBDataReader           — 00000000-0000-0000-0000-000000000001 (Cosmos DB data plane)
      Contributor                  — b24988ac-6180-42a0-ab88-20f7382dd24c
      Reader                       — acdd72a7-3385-48ef-bd42-f606fba81ae7

.PARAMETER Subscription
    Azure subscription ID. Defaults to current az account.

.PARAMETER DataScope
    Cosmos DB data-plane scope: "/" (whole account, default), "/dbs/<db>",
    or "/dbs/<db>/colls/<container>". Used only for Cosmos DB data-plane roles.

.EXAMPLE
    .\assign-rbac.ps1 `
        -PrincipalId "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx" `
        -Scope "/subscriptions/sub-id/resourceGroups/rg-orders-data-dev-aue" `
        -Role "StorageBlobDataContributor"

.EXAMPLE
    # Cosmos DB data-plane role (DynamoDB read/write equivalent):
    .\assign-rbac.ps1 `
        -PrincipalId "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx" `
        -Scope "/subscriptions/sub-id/resourceGroups/rg-orders-data-dev-aue/providers/Microsoft.DocumentDB/databaseAccounts/cosmos-orders-dev" `
        -Role "CosmosDBDataContributor"

.EXAMPLE
    # Custom GUID:
    .\assign-rbac.ps1 `
        -PrincipalId "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx" `
        -Scope "/subscriptions/sub-id/resourceGroups/rg-orders-data-dev-aue/providers/Microsoft.Storage/storageAccounts/myacct" `
        -Role "ba92f5b4-2d11-453d-a403-e96b0029c9fe"
#>

[CmdletBinding(SupportsShouldProcess)]
param (
    [Parameter(Mandatory)] [string]$PrincipalId,
    [Parameter(Mandatory)] [string]$Scope,
    [Parameter(Mandatory)] [string]$Role,
    [string]$Subscription = '',
    [ValidatePattern('^/')] [string]$DataScope = '/'
)

$ErrorActionPreference = 'Stop'

# Map friendly names → built-in role GUIDs
$roleMap = @{
    'StorageBlobDataContributor' = 'ba92f5b4-2d11-453d-a403-e96b0029c9fe'
    'StorageBlobDataReader'      = '2a2b9908-6ea1-4ae2-8e65-a410df84e7d1'
    'KeyVaultSecretsUser'        = '4633458b-17de-408a-b874-0445c86b69e6'
    'KeyVaultSecretsOfficer'     = 'b86a8fe4-44ce-4948-aee5-eccb2c155cd7'
    'ServiceBusDataSender'       = '69a216fc-b8fb-44d8-bc22-1f3c2cd27a39'
    'ServiceBusDataReceiver'     = '4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0'
    'CosmosDBDataContributor'    = '00000000-0000-0000-0000-000000000002'
    'CosmosDBDataReader'         = '00000000-0000-0000-0000-000000000001'
    'Contributor'                = 'b24988ac-6180-42a0-ab88-20f7382dd24c'
    'Reader'                     = 'acdd72a7-3385-48ef-bd42-f606fba81ae7'
}

$resolvedRole = if ($roleMap.ContainsKey($Role)) { $roleMap[$Role] } else { $Role }

$subArgs = if ($Subscription) { @('--subscription', $Subscription) } else { @() }

$cosmosRoleIds = @('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000002')
$isCosmos = $cosmosRoleIds -contains $resolvedRole
$cosmosResourceGroup = ''
$cosmosAccount = ''
if ($isCosmos) {
    $cosmosPattern = '^/subscriptions/[^/]+/resourceGroups/(?<rg>[^/]+)/providers/Microsoft\.DocumentDB/databaseAccounts/(?<account>[^/]+)/?$'
    if ($Scope -notmatch $cosmosPattern) {
        throw "$Role is a Cosmos DB data-plane role; -Scope must be the Cosmos DB account resource ID."
    }
    $cosmosResourceGroup = $Matches['rg']
    $cosmosAccount = $Matches['account']
}

Write-Host "==> Assigning role" -ForegroundColor Cyan
Write-Host "    Role        : $Role ($resolvedRole)"
Write-Host "    Principal   : $PrincipalId"
Write-Host "    Scope       : $Scope"
if ($isCosmos) {
    Write-Host "    Type        : Cosmos DB data-plane role (account $cosmosAccount, data scope $DataScope)"
}

if (-not $PSCmdlet.ShouldProcess("$PrincipalId at $Scope", "Assign role $Role ($resolvedRole)")) {
    return
}
if ((Read-Host 'Type APPROVE to assign this role; any other response cancels') -cne 'APPROVE') {
    throw 'RBAC assignment cancelled: explicit human confirmation is required.'
}

if ($isCosmos) {
    # Idempotency: list this principal's Cosmos DB data-plane assignments
    $existingJson = az cosmosdb sql role assignment list `
        --account-name $cosmosAccount `
        --resource-group $cosmosResourceGroup `
        @subArgs `
        --query "[?principalId=='$PrincipalId'].{role: roleDefinitionId, scope: scope}" -o json
    if ($LASTEXITCODE -ne 0) {
        throw 'Failed to check existing Cosmos DB role assignments; no assignment was created.'
    }
    $wantScope = $Scope.TrimEnd('/')
    if ($DataScope -ne '/') { $wantScope += $DataScope.TrimEnd('/') }
    $existingAssignments = if ($existingJson) { @(($existingJson | Out-String) | ConvertFrom-Json) } else { @() }
    foreach ($assignment in $existingAssignments) {
        $roleMatches = ($assignment.role -eq $resolvedRole) -or ($assignment.role -like "*/$resolvedRole")
        if ($roleMatches -and ($assignment.scope.TrimEnd('/') -eq $wantScope)) {
            Write-Host "    Already assigned — skipping (idempotent)" -ForegroundColor Yellow
            exit 0
        }
    }

    az cosmosdb sql role assignment create `
        --account-name $cosmosAccount `
        --resource-group $cosmosResourceGroup `
        --scope $DataScope `
        --principal-id $PrincipalId `
        --role-definition-id $resolvedRole `
        @subArgs | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Cosmos DB data-plane role assignment failed.'
    }
    Write-Host "    Done" -ForegroundColor Green
    return
}

# Check if assignment already exists
$existing = az role assignment list `
    --assignee $PrincipalId `
    --role $resolvedRole `
    --scope $Scope `
    @subArgs `
    --query "[0].id" -o tsv
if ($LASTEXITCODE -ne 0) {
    throw 'Failed to check existing RBAC assignments; no assignment was created.'
}

if ($existing) {
    Write-Host "    Already assigned — skipping (idempotent)" -ForegroundColor Yellow
    exit 0
}

az role assignment create `
    --assignee $PrincipalId `
    --role $resolvedRole `
    --scope $Scope `
    @subArgs | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw 'Azure RBAC assignment failed.'
}

Write-Host "    Done" -ForegroundColor Green
