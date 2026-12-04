#Requires -Version 7.0
<#
.SYNOPSIS
    Creates an Azure App Registration with Workload Identity Federation
    for GitHub Actions OIDC deployments.  No service principal secrets stored.

.DESCRIPTION
    Steps performed:
      1. Create App Registration
      2. Create Service Principal
      3. Assign Contributor at subscription scope (group templates deploy at
         subscription scope and create their own resource groups)
      4. Assign Role Based Access Control Administrator at subscription scope,
         constrained by an ABAC condition to the roles in -AssignableRoleIds
         (skipped when -AssignableRoleIds is empty)
      5. Create federated credential for the specified GitHub Environment

    Use a dedicated subscription per environment to limit blast radius.
    Outputs the GitHub Secrets values to copy into your repository settings.
    Writes a setup summary to outputs/github-workflows/setup-oidc.md.

.PARAMETER GitHubOrg
    GitHub organisation or username (e.g. "azurewithdanidu").

.PARAMETER GitHubRepo
    GitHub application repository name (e.g. "orders-app").

.PARAMETER Environment
    GitHub Environment name: dev | staging | prod

.PARAMETER Subscription
    Azure subscription ID to deploy into. Role assignments are made at this scope.

.PARAMETER AssignableRoleIds
    Role definition GUIDs the pipeline may assign to managed identities when Bicep
    creates role assignments. Defaults to the migration factory data-plane roles.
    Pass an empty array to skip the Role Based Access Control Administrator assignment.

.PARAMETER AdditionalSubjectFilter
    Optional extra federated credential subject (e.g. for branch push triggers).
    Default: environment subject only.

.EXAMPLE
    .\setup-oidc.ps1 `
        -GitHubOrg "azurewithdanidu" `
        -GitHubRepo "orders-app" `
        -Environment "prod" `
        -Subscription "00000000-0000-0000-0000-000000000000"
#>

[CmdletBinding(SupportsShouldProcess)]
param (
    [Parameter(Mandatory)] [string]$GitHubOrg,
    [Parameter(Mandatory)] [string]$GitHubRepo,
    [Parameter(Mandatory)] [ValidateSet('dev','staging','prod')] [string]$Environment,
    [Parameter(Mandatory)] [string]$Subscription,
    [ValidatePattern('^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')]
    [string[]]$AssignableRoleIds = @(
        'ba92f5b4-2d11-453d-a403-e96b0029c9fe', # Storage Blob Data Contributor
        '2a2b9908-6ea1-4ae2-8e65-a410df84e7d1', # Storage Blob Data Reader
        '4633458b-17de-408a-b874-0445c86b69e6', # Key Vault Secrets User
        'b86a8fe4-44ce-4948-aee5-eccb2c155cd7', # Key Vault Secrets Officer
        '69a216fc-b8fb-44d8-bc22-1f3c2cd27a39', # Azure Service Bus Data Sender
        '4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0', # Azure Service Bus Data Receiver
        '2b629674-e913-4c01-ae53-ef4638d8f975', # Azure Event Hubs Data Sender
        'a638d3c7-ab3a-418d-83e6-5f17a39d4fde', # Azure Event Hubs Data Receiver
        'd5a91429-5739-47e2-a06b-3470a27159e7'  # EventGrid Data Sender
    ),
    [string]$AdditionalSubjectFilter = ''
)

$ErrorActionPreference = 'Stop'

$appName = "gh-$GitHubRepo-$Environment"
$scope   = "/subscriptions/$Subscription"
$rbacAdminRoleId = 'f58310d9-a9f6-439a-9e8d-f62e7b41a168' # Role Based Access Control Administrator

$condition = ''
if ($AssignableRoleIds.Count -gt 0) {
    $list = $AssignableRoleIds -join ', '
    # Constrain role assignment write/delete to the listed roles (Azure ABAC, condition version 2.0)
    $condition = "((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$list})) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$list}))"
}

Write-Host "OIDC bootstrap: $GitHubOrg/$GitHubRepo, environment $Environment, scope $scope (subscription)"
if ($condition) {
    Write-Host 'Creates an app, service principal, federated credentials, a Contributor assignment, and a constrained Role Based Access Control Administrator assignment.'
} else {
    Write-Host 'Creates an app, service principal, federated credentials, and a Contributor assignment (no role-assignment permissions).'
}
if ($AdditionalSubjectFilter) {
    Write-Host "Additional federated subject: $AdditionalSubjectFilter"
}
if (-not $PSCmdlet.ShouldProcess($scope, "Bootstrap OIDC for $GitHubOrg/$GitHubRepo ($Environment)")) {
    return
}
if ((Read-Host 'Type APPROVE to bootstrap OIDC; any other response cancels') -cne 'APPROVE') {
    throw 'OIDC bootstrap cancelled: explicit human confirmation is required.'
}

Write-Host "`n==> Creating app registration: $appName" -ForegroundColor Cyan
$appId = az ad app create --display-name $appName --query appId -o tsv
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($appId)) {
    throw 'App registration creation failed. Stop and review any partial Azure changes before retrying.'
}
Write-Host "    App ID (client ID): $appId"

Write-Host "`n==> Creating service principal"
$spId = az ad sp create --id $appId --query id -o tsv
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($spId)) {
    throw 'Service principal creation failed. Stop and review any partial Azure changes before retrying.'
}
Write-Host "    SP Object ID: $spId"

Write-Host "`n==> Assigning Contributor at subscription scope"
az role assignment create `
    --assignee-object-id $spId `
    --assignee-principal-type ServicePrincipal `
    --role "Contributor" `
    --scope $scope | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Contributor assignment failed; OIDC bootstrap is incomplete.' }
Write-Host "    Done"

if ($condition) {
    Write-Host "`n==> Assigning Role Based Access Control Administrator at subscription scope (constrained)"
    az role assignment create `
        --assignee-object-id $spId `
        --assignee-principal-type ServicePrincipal `
        --role $rbacAdminRoleId `
        --scope $scope `
        --condition $condition `
        --condition-version '2.0' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Role Based Access Control Administrator assignment failed; OIDC bootstrap is incomplete.' }
    Write-Host "    Done"
}

# ── Federated credential — GitHub Environment ─────────────────────────────
Write-Host "`n==> Creating federated credential: environment=$Environment"
$credBody = @{
    name      = "gh-actions-$Environment"
    issuer    = "https://token.actions.githubusercontent.com"
    subject   = "repo:$GitHubOrg/${GitHubRepo}:environment:$Environment"
    audiences = @("api://AzureADTokenExchange")
} | ConvertTo-Json

$credBody | az ad app federated-credential create --id $appId --parameters - | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Federated credential creation failed; OIDC bootstrap is incomplete.' }
Write-Host "    Created: repo:$GitHubOrg/${GitHubRepo}:environment:$Environment"

# ── Optional: branch push federated credential ────────────────────────────
if ($AdditionalSubjectFilter) {
    Write-Host "`n==> Creating additional federated credential: $AdditionalSubjectFilter"
    $cred2Body = @{
        name      = "gh-actions-$Environment-branch"
        issuer    = "https://token.actions.githubusercontent.com"
        subject   = $AdditionalSubjectFilter
        audiences = @("api://AzureADTokenExchange")
    } | ConvertTo-Json

    $cred2Body | az ad app federated-credential create --id $appId --parameters - | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Additional federated credential creation failed; OIDC bootstrap is incomplete.' }
    Write-Host "    Created: $AdditionalSubjectFilter"
}

$tenantId = az account show --query tenantId -o tsv
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($tenantId)) {
    throw 'Tenant lookup failed; OIDC bootstrap summary was not written.'
}

# ── Output ────────────────────────────────────────────────────────────────────
$summary = @"
# OIDC Setup — $Environment

**Date:** $(Get-Date -Format 'yyyy-MM-dd')

## GitHub Repository Secrets (repo-level)

| Secret | Value |
|---|---|
| ``AZURE_CLIENT_ID`` | ``$appId`` |
| ``AZURE_TENANT_ID`` | ``$tenantId`` |
| ``AZURE_SUBSCRIPTION_ID`` | ``$Subscription`` |

## Resource Groups

Group templates deploy at subscription scope and create their resource groups
(``rg-<workload>-<group>-<env>-<regionAbbr>``). Workflows read each name from the
group deployment's ``resourceGroupName`` output; no resource group variable is needed.

## Federated Credential Subjects

- ``repo:$GitHubOrg/${GitHubRepo}:environment:$Environment``
$(if ($AdditionalSubjectFilter) { "- ``$AdditionalSubjectFilter``" })

## RBAC Assignments

| Role | Scope |
|---|---|
| Contributor | $scope |
$(if ($condition) { "| Role Based Access Control Administrator (constrained to: $($AssignableRoleIds -join ', ')) | $scope |" })

## Next Steps

1. Copy the secrets above into GitHub → Settings → Secrets and Variables → Actions.
2. Set the ``AZURE_LOCATION`` variable under the ``$Environment`` environment to the target Azure region.
3. Enable environment protection rules in GitHub → Settings → Environments.
   - dev: None
   - staging: 1 required reviewer
   - prod: 2 required reviewers + 10-minute wait timer

## Reference

- https://learn.microsoft.com/en-us/azure/developer/github/connect-from-azure-openid-connect
- https://docs.github.com/en/actions/security-for-github-actions/security-hardening-your-deployments/configuring-openid-connect-in-azure
"@

New-Item -ItemType Directory -Force -Path 'outputs/github-workflows' | Out-Null
$summary | Out-File 'outputs/github-workflows/setup-oidc.md' -Encoding utf8

Write-Host "`n==> Summary written to outputs/github-workflows/setup-oidc.md"
Write-Host ""
Write-Host "==> GitHub Secrets to add:" -ForegroundColor Yellow
Write-Host "    AZURE_CLIENT_ID       = $appId"
Write-Host "    AZURE_TENANT_ID       = $tenantId"
Write-Host "    AZURE_SUBSCRIPTION_ID = $Subscription"
Write-Host ""
Write-Host "DONE" -ForegroundColor Green
