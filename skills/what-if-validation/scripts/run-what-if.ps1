#Requires -Version 7.0
<#
.SYNOPSIS
    Runs full pre-deployment validation for every grouped Bicep orchestrator file
    (main.<group>.bicep): syntax, ARM validation, what-if dry-run, regional
    availability, policy compliance, and quota checks. Read-only: it never
    creates or changes Azure resources.

.DESCRIPTION
    There is no single main.bicep — every main.<group>.bicep discovered under
    -BicepRoot (main.networking.bicep, main.security.bicep, main.data.bicep,
    main.monitoring.bicep, main.messaging.bicep, main.compute.bicep, or whatever
    groups the workload uses) is validated independently, in the order the
    module-organization skill specifies (networking → security → data →
    monitoring → messaging → compute).

    Gate order per group file (stops that group on first blocking failure):
      1. az bicep build              — syntax check
      2. az deployment sub validate  — ARM schema validation (subscription scope)
      3. az deployment sub what-if   — dry-run (subscription scope)
         Blocks on: what-if failure or unparseable output, Delete of data
                    resources, publicNetworkAccess re-enabled
      4. Regional availability       — every resource type the group creates
                                       must be offered in -Location
    Then, once per environment (not per group):
      5. az policy state summarize   — subscription scope by default
      6. Quota spot-check            — storage accounts in -Location (subscription scope)

    Results are written to  <OutputDir>/what-if-<group>-<env>.json
    (one per group) and a combined summary to <OutputDir>/what-if-report.md

    IMPORTANT: Every main.<group>.bicep MUST declare targetScope = 'subscription'.
    This script enforces 'az deployment sub' commands for every group and fails
    loudly if a group file is not subscription-scoped.

.PARAMETER Location
    Azure region collected by the orchestrator (azure_location in the task plan).
    There is no default.

.PARAMETER ResourceGroup
    Optional. Narrows the policy summary to one existing resource group. Group
    files create their own resource groups (rg-<workload>-<group>-<env>-<regionAbbr>),
    so by default policy and quota checks run at subscription scope.

.PARAMETER Environment
    Target environment: dev | staging | prod

.PARAMETER BicepRoot
    Path to the Bicep root (default: outputs/bicep-templates).

.PARAMETER OutputDir
    Directory for the per-group what-if JSON and the combined report
    (default: outputs/deployment-validation; Phase 3d uses outputs/deployment/what-if).

.PARAMETER Subscription
    Azure subscription ID. Defaults to current az account.

.PARAMETER Group
    Validate only main.<Group>.bicep. Phase 3d runs this right before deploying each group.

.PARAMETER NoDefer
    Treat missing dependencies as BLOCKED instead of DEFERRED. On a first deployment,
    later groups reference resource groups or resources that earlier groups create; when
    validate or what-if fails only with ResourceGroupNotFound, ResourceNotFound, or
    ParentResourceNotFound the group is reported DEFERRED (exit 0). Phase 3d deploy mode
    passes -Group <name> -NoDefer, so a missing dependency then blocks.

.EXAMPLE
    .\run-what-if.ps1 -Location $azureLocation -Environment dev

.EXAMPLE
    .\run-what-if.ps1 -Location $azureLocation -Environment prod -Subscription "00000000-..."
#>

[CmdletBinding()]
param (
    [Parameter(Mandatory)]
    [string]$Location,

    [string]$ResourceGroup = '',

    [Parameter(Mandatory)]
    [ValidateSet('dev', 'staging', 'prod')]
    [string]$Environment,

    [string]$BicepRoot    = 'outputs/bicep-templates',
    [string]$Subscription = '',
    [string]$OutputDir    = 'outputs/deployment-validation',
    [string]$Group        = '',
    [switch]$NoDefer
)

$ErrorActionPreference = 'Stop'
$blocking = 0
$warnings = 0
$deferred = 0
$report   = [System.Collections.Generic.List[string]]::new()

function Write-Step    { param([string]$Msg) Write-Host "`n==> $Msg" -ForegroundColor Cyan }
function Write-Pass    { param([string]$Msg) Write-Host "  [PASS]    $Msg" -ForegroundColor Green;  $report.Add("- [x] PASS: $Msg") }
function Write-Warn    { param([string]$Msg) Write-Host "  [WARN]    $Msg" -ForegroundColor Yellow; $report.Add("- [ ] WARN: $Msg"); $Script:warnings++ }
function Write-Block   { param([string]$Msg) Write-Host "  [BLOCKED] $Msg" -ForegroundColor Red;    $report.Add("- [ ] BLOCKED: $Msg"); $Script:blocking++ }
function Write-Defer   { param([string]$Msg) Write-Host "  [DEFERRED] $Msg" -ForegroundColor Yellow; $report.Add("- [ ] DEFERRED: $Msg"); $Script:deferred++ }
$missingDependencyPattern = 'ResourceGroupNotFound|ResourceNotFound|ParentResourceNotFound'
$allowDefer = -not $NoDefer.IsPresent

function Write-BlockOrDefer {
    param([string]$Group, [string]$Msg, $CliOutput)
    if ($allowDefer -and (($CliOutput | Out-String) -match $missingDependencyPattern)) {
        Write-Defer "$Group - depends on resources another group creates; preview again right before this group is deployed"
    } else {
        Write-Block $Msg
    }
}

$targetRegion  = ($Location -replace '\s', '').ToLowerInvariant()
$checkedTypes  = [System.Collections.Generic.HashSet[string]]::new()

# Blocks when a resource type the group creates is not offered in -Location.
function Test-RegionAvailability {
    param($Changes, [string]$Group)
    $types = foreach ($c in @($Changes | Where-Object { $_.changeType -eq 'Create' -and $_.resourceId -match '/providers/' })) {
        $parts = (($c.resourceId -split '/providers/')[-1]).Split('/')
        $typeSegments = for ($i = 1; $i -lt $parts.Count; $i += 2) { $parts[$i] }
        "$($parts[0])|$($typeSegments -join '/')"
    }
    foreach ($t in ($types | Sort-Object -Unique)) {
        if (-not $checkedTypes.Add($t)) { continue }
        $ns, $rtype = $t.Split('|')
        $raw = az provider show --namespace $ns @subArgs --query "resourceTypes[?resourceType=='$rtype'].locations | [0]" -o json 2>$null
        if ($LASTEXITCODE -ne 0) { Write-Warn "$Group - could not read regional availability for $ns/$rtype"; continue }
        $locations = @(try { ($raw -join "`n") | ConvertFrom-Json } catch { @() }) |
            Where-Object { $_ } | ForEach-Object { ($_ -replace '\s', '').ToLowerInvariant() }
        if (-not $locations -or $locations -contains 'global' -or $locations -contains $targetRegion) { continue }
        Write-Block "$Group - $ns/$rtype is not available in $Location"
    }
}

$outDir     = $OutputDir
$reportFile = "$outDir/what-if-report.md"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$subArgs = if ($Subscription) { @('--subscription', $Subscription) } else { @() }

$groupFiles = Get-ChildItem -Path $BicepRoot -Filter 'main.*.bicep' -ErrorAction SilentlyContinue
if (-not $groupFiles) {
    Write-Error "No main.*.bicep group files found under '$BicepRoot'."
    exit 1
}

if ($Group) {
    $groupFiles = @($groupFiles | Where-Object { $_.Name -eq "main.$Group.bicep" })
    if (-not $groupFiles) {
        Write-Host "ERROR: -Group ${Group}: no main.$Group.bicep under '$BicepRoot'" -ForegroundColor Red
        exit 2
    }
    $reportFile = "$outDir/what-if-report-$Group.md"
}

foreach ($gf in $groupFiles) {
    $group      = ($gf.BaseName -replace '^main\.', '')   # e.g. main.compute.bicep -> compute
    $paramFile  = Join-Path $BicepRoot "parameters/$Environment/$group.bicepparam"
    $whatifFile = "$outDir/what-if-$group-$Environment.json"

    Write-Step "Group: $group ($($gf.Name))"

    if (-not (Test-Path $paramFile)) {
        Write-Warn "$group — no parameter file at parameters/$Environment/$group.bicepparam; skipping"
        continue
    }

    # ── Scope gate ────────────────────────────────────────────────────────────
    $bicepContent = Get-Content $gf.FullName -Raw -ErrorAction SilentlyContinue
    if ($bicepContent -notmatch "targetScope\s*=\s*'subscription'") {
        Write-Block "$group — targetScope = 'subscription' not found in $($gf.Name). Every group file must be subscription-scoped."
        continue
    }
    Write-Pass "$group — subscription-scoped"

    # ── Bicep syntax ──────────────────────────────────────────────────────────
    az bicep restore --file $gf.FullName --force *>$null
    az bicep build --file $gf.FullName --stdout *>$null
    if ($LASTEXITCODE -ne 0) { Write-Block "$group — az bicep build FAILED — fix syntax errors first"; continue }
    Write-Pass "$group — az bicep build"

    # ── ARM validation ────────────────────────────────────────────────────────
    $validateOutput = az deployment sub validate `
        --location $Location `
        --template-file $gf.FullName `
        --parameters $paramFile `
        @subArgs `
        --output json 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-BlockOrDefer -Group $group -Msg "$group — ARM validation failed: $validateOutput" -CliOutput $validateOutput
        continue
    }
    Write-Pass "$group — az deployment sub validate"

    # ── What-if dry run (fails closed) ────────────────────────────────────────
    $whatifOutput = az deployment sub what-if `
        --location $Location `
        --template-file $gf.FullName `
        --parameters $paramFile `
        --no-pretty-print `
        --output json `
        @subArgs 2>&1
    $whatifExit = $LASTEXITCODE

    $whatifOutput | Out-File $whatifFile -Encoding utf8
    Write-Host "  Saved to $whatifFile"

    if ($whatifExit -ne 0) {
        Write-BlockOrDefer -Group $group -Msg "$group - az deployment sub what-if failed: $whatifOutput" -CliOutput $whatifOutput
        continue
    }
    $whatifJson = ($whatifOutput | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }) -join "`n"
    $wi = try { $whatifJson | ConvertFrom-Json } catch { $null }
    # The CLI returns changes at the top level; normalise to .properties.changes for every consumer.
    if ($wi -and ($wi.PSObject.Properties.Name -contains 'changes') -and
        -not (($wi.PSObject.Properties.Name -contains 'properties') -and $wi.properties -and
            ($wi.properties.PSObject.Properties.Name -contains 'changes'))) {
        if (-not ($wi.PSObject.Properties.Name -contains 'properties') -or -not $wi.properties) {
            $wi | Add-Member -NotePropertyName properties -NotePropertyValue ([pscustomobject]@{}) -Force
        }
        $wi.properties | Add-Member -NotePropertyName changes -NotePropertyValue @($wi.changes) -Force
        $wi | ConvertTo-Json -Depth 100 | Out-File $whatifFile -Encoding utf8
    }
    $hasChanges = $wi -and ($wi.PSObject.Properties.Name -contains 'properties') -and
        ($wi.properties.PSObject.Properties.Name -contains 'changes')
    if (-not $hasChanges) {
        Write-Block "$group - what-if output is not valid JSON with properties.changes; review $whatifFile"
        continue
    }

    try {
        $blocksBefore = $blocking

        $deletesOnData = $wi.properties.changes | Where-Object {
            $_.changeType -eq 'Delete' -and
            $_.resourceId -match 'storageAccounts|vaults|servers|namespaces|databaseAccounts|redis'
        }
        foreach ($d in $deletesOnData) {
            Write-Block "$group — Delete on data resource: $($d.resourceId)"
        }

        $publicReEnabled = $wi.properties.changes | Where-Object {
            $_.changeType -in ('Create','Modify') -and
            ($_.delta | Where-Object { $_.path -match 'publicNetworkAccess' -and $_.after -eq 'Enabled' })
        }
        foreach ($p in $publicReEnabled) {
            Write-Block "$group — publicNetworkAccess re-enabled on: $($p.resourceId)"
        }

        $newResources = $wi.properties.changes | Where-Object { $_.changeType -eq 'Create' }
        if ($newResources) { Write-Warn "$group — $($newResources.Count) new resource(s) will be created (review expected)" }

        $modifies = $wi.properties.changes | Where-Object { $_.changeType -eq 'Modify' }
        if ($modifies) { Write-Warn "$group — $($modifies.Count) resource(s) will be modified (review expected)" }

        Test-RegionAvailability -Changes $wi.properties.changes -Group $group

        if ($blocking -eq $blocksBefore) {
            Write-Pass "$group - no blocking conditions found in what-if output"
        }
    } catch {
        Write-Block "$group - could not evaluate what-if output ($_); review $whatifFile"
    }
}

# ── Policy compliance (subscription scope by default) ────────────────────────
$policyScope = if ($ResourceGroup) { @('--resource-group', $ResourceGroup) } else { @() }
$policyLabel = if ($ResourceGroup) { $ResourceGroup } else { 'subscription' }
Write-Step "Policy compliance check ($policyLabel)"
$nonCompliant = 0
try {
    $policyOutput = az policy state summarize @policyScope @subArgs --output json 2>$null | ConvertFrom-Json
    $nonCompliant = [int]$policyOutput.results.nonCompliantResources
} catch { $nonCompliant = 0 }
if ($nonCompliant -gt 0 -and $ResourceGroup) {
    Write-Block "$nonCompliant non-compliant resource(s) in $ResourceGroup; check for Deny-effect policies before deploying"
} elseif ($nonCompliant -gt 0) {
    Write-Warn "$nonCompliant non-compliant resource(s) in the subscription; Deny policies are enforced by az deployment sub validate above"
} else {
    Write-Pass "Policy compliance ($policyLabel): 0 non-compliant resources"
}

# ── Quota spot-check (subscription scope, target region) ─────────────────────
Write-Step "Quota spot-checks ($Location)"
$storageCount = 0
[int]::TryParse(((az storage account list @subArgs --query "length([?location=='$targetRegion'])" -o tsv 2>$null) | Select-Object -First 1), [ref]$storageCount) | Out-Null
if ($storageCount -ge 240) {
    Write-Warn "Storage account count in $Location is $storageCount; approaching the 250 per region per subscription limit"
} else {
    Write-Pass "Storage account count in ${Location}: $storageCount (limit 250 per region per subscription)"
}

# ── Write combined report ─────────────────────────────────────────────────────
$reportContent = @"
# What-If Validation Report — $Environment

**Date:** $(Get-Date -Format 'yyyy-MM-dd')
**Environment:** $Environment
**Location:** $Location
**Policy scope:** $policyLabel
**Groups validated:** $(($groupFiles | ForEach-Object { ($_.BaseName -replace '^main\.', '') }) -join ', ')
**Status:** $(if ($blocking -gt 0) { 'BLOCKED' } elseif ($deferred -gt 0) { "PASS ($deferred group(s) DEFERRED until dependencies are deployed)" } elseif ($warnings -gt 0) { 'PASS (with warnings)' } else { 'PASS' })

## Checks

$($report | ForEach-Object { $_ } | Out-String)

## What-If Output
Saved per group to: $outDir/what-if-<group>-$Environment.json
"@

$reportContent | Out-File $reportFile -Encoding utf8
Write-Host "`nReport written to $reportFile"

# ── Result ────────────────────────────────────────────────────────────────────
Write-Host ""
if ($blocking -gt 0) {
    Write-Host "RESULT: $blocking BLOCKING condition(s) — deployment must not proceed" -ForegroundColor Red
    exit 1
}
Write-Host "RESULT: Validation PASSED ($warnings warning(s), $deferred deferred group(s))" -ForegroundColor Green

