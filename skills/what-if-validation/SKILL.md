---
name: what-if-validation
description: 'Run the read-only pre-deployment gate for grouped subscription-scope Bicep (bicep build, az deployment sub validate, what-if, regional availability, policy, quota) with run-what-if.sh or run-what-if.ps1, and define the Phase 4 validation report template and the Phase 3d deployment runbook. Use when: previewing a deployment in Phase 3d what-if mode, re-checking what-if before an approved deploy, checking post-deploy drift in Phase 4, or writing outputs/validation-report.md.'
---

# What-If Validation Skill

## Purpose

Catch dangerous or impossible infrastructure changes before anything is deployed, and give Phase 4 a single, measurable report format. The validator is read-only: it never creates or changes Azure resources, and it writes nothing next to the templates.

## When to Use

* Phase 3d, `MODE: what-if`: preview every group before the orchestrator asks for approval.
* Phase 3d, `MODE: deploy`: re-run and compare with the approved what-if before the first mutation.
* Phase 4: drift check (any change after a successful deploy is drift), then write `outputs/validation-report.md`.

## Inputs

| Path or value | Why it matters |
|---|---|
| `outputs/bicep-templates/main.<group>.bicep` | One subscription-scoped orchestrator per group; there is no single `main.bicep` |
| `outputs/bicep-templates/parameters/<env>/<group>.bicepparam` | Per-environment parameters for each group |
| Azure region | `azure_location` collected by the orchestrator; no default |
| Azure subscription ID and environment | From the orchestrator's prompt; no default |

## Subscription-scope Gate

Every `main.<group>.bicep` declares `targetScope = 'subscription'` and creates its own resource group (`rg-<workload>-<group>-<env>-<regionAbbr>`, per `skills/bicep-generation/references/naming-conventions.md`). Use only `az deployment sub validate | what-if | create`. `az deployment group *` is forbidden because the resource groups do not exist before deployment; the script blocks any group file that is not subscription-scoped. Nobody supplies or pre-creates a resource group.

## Process

1. Run the script (Bash preferred, see Runtime Detection):

   ```bash
   bash skills/what-if-validation/scripts/run-what-if.sh --environment <env> \
     --location <azure-region> --subscription <subscription-id> \
     [--output-dir outputs/deployment/what-if]
   ```

   ```powershell
   ./skills/what-if-validation/scripts/run-what-if.ps1 -Environment <env> `
     -Location <azure-region> -Subscription <subscription-id> `
     [-OutputDir outputs/deployment/what-if]
   ```

2. Per group, the script runs, in order: scope gate, `az bicep build --stdout`, `az deployment sub validate`, `az deployment sub what-if`, then the regional availability check. It fails closed: a failed or unparseable what-if is BLOCKED. Exception: when validate or what-if fails only because a resource group or resource from another group does not exist yet (`ResourceGroupNotFound`, `ResourceNotFound`, `ParentResourceNotFound`), the group is `DEFERRED`, which is normal for later groups on a first deployment. Phase 3d previews those groups again with `--group <name> --no-defer` right before deploying them, when a missing dependency is BLOCKED.
3. Once per run: policy summary at subscription scope (`--resource-group` only narrows it to one existing group) and the storage-account quota in the target region.
4. Exit 0 means no blocking condition (some groups may be `DEFERRED`); exit 1 means stop and report; exit 2 means an unknown `--group`. Present the per-group create, modify, and delete counts to whoever approves (the orchestrator in `/run-migration`).

Detailed checklists: [steps/01-pre-deployment-checklist.md](steps/01-pre-deployment-checklist.md) (before deploy), [steps/02-post-deployment-checklist.md](steps/02-post-deployment-checklist.md) to [steps/05-cost-validation.md](steps/05-cost-validation.md) (Phase 4).

## Blocking Conditions

* Any group file without `targetScope = 'subscription'`.
* `az bicep build`, `az deployment sub validate`, or `az deployment sub what-if` fails, or what-if output is not JSON with `properties.changes`.
* `Delete` on a data resource (storage accounts, Key Vaults, SQL/PostgreSQL servers, Service Bus or Event Hubs namespaces, Cosmos DB accounts, Redis).
* `publicNetworkAccess` changed to `Enabled`.
* A resource type being created is not offered in the target region (`az provider show` locations).
* Non-compliant resources when `--resource-group` narrows the policy check (subscription-wide non-compliance is a warning; Deny policies already fail `validate`).

Warnings (log and continue): new resources, modifications, storage accounts within 10 of the 250 per region per subscription limit. For other quotas (vCPU, App Service plans, Cosmos DB accounts), check the subscription's usage for the target region before approval and record the headroom.

## Rules

* Never proceed past a blocking condition, and never mark a check PASS unless it ran and passed.
* Every `main.<group>.bicep` is subscription-scoped: `az deployment sub *` only.
* Never hard-code a region; pass the orchestrator's Azure region.
* The script is the what-if gate. Agents call it instead of hand-writing what-if loops.
* Deploy commands live in [references/deployment-runbook.md](references/deployment-runbook.md) and run only in Phase 3d deploy mode with a matching `outputs/deployment/approval-record.md`.

## Outputs

* `<output-dir>/what-if-<group>-<env>.json` and `<output-dir>/what-if-report.md` (default `outputs/deployment-validation/`; Phase 3d uses `outputs/deployment/what-if/`).
* Phase 4: `outputs/validation-report.md` from [references/validation-report-template.md](references/validation-report-template.md); first line exactly `## Status: PASSED` or `## Status: FAILED`.

## Scripts

| Script | Purpose |
|---|---|
| `scripts/run-what-if.sh` | Bash (preferred on macOS, Linux, WSL; needs `az` and `jq`): `--environment`, `--location`, `[--subscription]`, `[--output-dir]`, `[--bicep-root]`, `[--resource-group]`, `[--group <name>]`, `[--no-defer]` |
| `scripts/run-what-if.ps1` | PowerShell 7+ equivalent: `-Environment`, `-Location`, `[-Subscription]`, `[-OutputDir]`, `[-BicepRoot]`, `[-ResourceGroup]`, `[-Group <name>]`, `[-NoDefer]` |

## References

| Topic | Link |
|---|---|
| Bicep what-if | https://learn.microsoft.com/azure/azure-resource-manager/bicep/deploy-what-if |
| `az deployment sub` | https://learn.microsoft.com/cli/azure/deployment/sub |
| Subscription-scope Bicep | https://learn.microsoft.com/azure/azure-resource-manager/bicep/deploy-to-subscription |
| Resource providers and regional availability | https://learn.microsoft.com/azure/azure-resource-manager/management/resource-providers-and-types |
| Azure products by region | https://azure.microsoft.com/explore/global-infrastructure/products-by-region/ |
| Subscription limits and quotas | https://learn.microsoft.com/azure/azure-resource-manager/management/azure-subscription-service-limits |
| `az policy state summarize` | https://learn.microsoft.com/cli/azure/policy/state |

What-if is a preview, not a guarantee; resource-provider edge cases can still differ at deploy time.

## Runtime Detection

| Priority | Runtime | Condition | Script |
|---|---|---|---|
| 1 (preferred) | Bash | `az` and `jq` on PATH | `scripts/run-what-if.sh` |
| 2 | PowerShell 7+ | `pwsh` on PATH | `scripts/run-what-if.ps1` |
| 3 (fallback) | Windows PowerShell 5.1 | `powershell.exe` | not supported (the script needs PowerShell 7) |

```bash
if command -v jq &>/dev/null; then
  bash skills/what-if-validation/scripts/run-what-if.sh "$@"
elif command -v pwsh &>/dev/null; then
  pwsh -File skills/what-if-validation/scripts/run-what-if.ps1 # same options in -PascalCase
else
  echo "ERROR: requires Bash with jq, or PowerShell 7+ (pwsh)"; exit 1
fi
```
