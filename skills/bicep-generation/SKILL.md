---
name: bicep-generation
description: 'Apply the file-level Bicep conventions inside each main.<group>.bicep: header block, parameter decorators, deterministic naming (including the single resource-group naming rule), required outputs, secure defaults, and anti-patterns. Use when: writing or reviewing parameters, variables, names, or outputs in outputs/bicep-templates, or checking generated Bicep against the design document. DO NOT USE FOR: deciding which main.<group>.bicep file or resource group a resource belongs in, group deployment order, AVM module selection or version pinning, or the no-local-module rule (use module-organization).'
---

# Bicep Generation Skill

## Purpose

Make every `main.<group>.bicep` file secure, environment-aware, and explicit enough for human review and automated deployment. This skill covers what goes inside a group file. Which group files exist, which AVM module each resource uses, how groups reference each other, and the no-local-module rule are owned by `skills/module-organization/SKILL.md`; follow that skill first.

## When to Use

- When writing the contents of a `main.<group>.bicep` file from section `5. Bicep Module Spec` of `design-document.md`
- When reviewing or repairing generated Bicep
- When naming any Azure resource or resource group
- When validation finds drift between the design and the IaC

## Inputs

| Path | Why it matters |
|---|---|
| `outputs/azure-architecture-output/design-document.md` | Section `5. Bicep Module Spec`: parameters, outputs, security controls, environment differences per resource |
| `outputs/bicep-templates/main.<group>.bicep` | Group files laid out per `module-organization` |

## Outputs

Conventions applied inside `outputs/bicep-templates/main.<group>.bicep`. Parameter files are produced by `skills/parameter-management/SKILL.md`.

## Process

### 1. Start from the architecture contract

1. Read section `5. Bicep Module Spec` of `outputs/azure-architecture-output/design-document.md` in full.
2. Take the group assignment and AVM module for each resource from `module-organization`.
3. Write the header block, parameters, variables, resource group, AVM module calls, and outputs in that order.

### 2. Required header comment block

Put this header at the top of every `main.<group>.bicep` file:

```bicep
/*
  File: main.<group>.bicep
  Purpose: <what this group deploys, e.g. "Storage accounts, Cosmos DB, PostgreSQL">
  Source: outputs/azure-architecture-output/design-document.md, section 5. Bicep Module Spec
  Inputs: <comma-separated parameter names>
  Outputs: resourceGroupName, plus a resourceId/name/principalId triplet per resource other groups may reference
  Notes: No hardcoded secrets, no inline resource-name interpolation, API versions 2023 or newer.
*/
```

### 3. Mandatory parameter decorator patterns

Every parameter includes `@description`. Apply range or allowed-value decorators where the contract requires them. Every group file declares at least these parameters:

```bicep
@description('Short workload identifier used in resource naming.')
@minLength(2)
param workload string

@description('Deployment environment.')
@allowed([
  'dev'
  'staging'
  'prod'
])
param environment string

@description('Azure region for every resource in this group. Supplied by the orchestrator; no default.')
param location string

@description('Short region code used in names, for example aue for australiaeast.')
@minLength(2)
param regionAbbr string

@description('Tags applied to every resource in this group.')
param tags object
```

Add `@maxLength()` for globally constrained names, `@secure()` for secrets, and `@minValue()` / `@maxValue()` for numeric capacity settings.

### 4. Naming, outputs, and anti-patterns

- **Naming:** derive every name deterministically from `workload`, `environment`, and `regionAbbr`; see [references/naming-conventions.md](references/naming-conventions.md). That file holds the only resource group naming rule (`rg-<workload>-<group>-<env>-<regionAbbr>`). Use the exact same formula in every group file that needs an `existing` lookup for that resource.
- **Required outputs:** every group file outputs `resourceGroupName`. Every resource another group or a downstream agent may need outputs `resourceId`, `name`, and `principalId` (empty string if it has no identity). Add `hostname`, `endpoint`, or `privateEndpointId` when relevant.
- **Anti-patterns:** [references/anti-patterns.md](references/anti-patterns.md).

### 5. Subscription scope

Every group file is subscription-scoped and creates its own resource group; the full required structure and the parameter-file shape are in [references/subscription-scope-pattern.md](references/subscription-scope-pattern.md). A complete example with an AVM module call and a cross-group `existing` lookup is in [references/module-skeleton-example.md](references/module-skeleton-example.md).

### 6. Validation workflow

1. Every group file has the header block.
2. Every parameter has `@description`; bounded strings and enums also have `@minLength` or `@allowed`.
3. Every group file outputs `resourceGroupName`, and every referenced resource outputs `resourceId`, `name`, and `principalId`.
4. Every group file declares `targetScope = 'subscription'` and every AVM module call has `scope: rg` (or `scope: resourceGroup(<owning RG>)` for a cross-group role assignment).
5. Run the shared validator in syntax-only mode and require exit code 0:

```bash
bash skills/module-organization/scripts/validate-bicep.sh --bicep-root <workspace>/outputs/bicep-templates
```

Generation never deploys. Subscription-scope what-if and deployment happen in Phase 3d (`skills/what-if-validation/SKILL.md`, `azure-deployer`) after approval.

### 7. Edge Cases / Failure Modes

- **No managed identity on a resource:** still output `principalId` as an empty string to keep the contract stable.
- **Global naming collision:** introduce a suffix parameter rather than changing the naming scheme ad hoc.
- **One resource type needs an API version older than 2023:** document the exception in `outputs/bicep-templates/README.md`.
- **Design document omits a required resource:** do not invent its purpose; record an open question and route it back to architecture.
- **Private endpoint requirements absent:** if the security design says private networking is mandatory, treat the omission as a contract issue.
- **A group needs a resource from another group that has not deployed yet:** this is a deployment-order defect, not a Bicep defect; see the deployment order in `module-organization`. Never add a cross-file `dependsOn` to work around it.

## Rules

- Group layout, AVM module choice, cross-group references, and the no-local-module rule: follow `skills/module-organization/SKILL.md`.
- Every parameter has `@description`; use `@minLength` and `@allowed` whenever the contract implies them.
- No inline interpolation in resource names; compute names in variables first.
- Resource group names come only from the rule in [references/naming-conventions.md](references/naming-conventions.md), computed inside the file, never passed as a free-form parameter.
- No API versions older than 2023 without a documented exception.
- `location` has no default and comes from parameters; never use `resourceGroup().location` in a subscription-scoped file.
- Every group file outputs `resourceGroupName`; every referenced resource outputs `resourceId`, `name`, and `principalId`.
- No secrets in Bicep or `.bicepparam` values; use `@secure()` and Key Vault references.

## Best Practices

- Put environment differences in `.bicepparam` files instead of branching inside a group file.
- Prefer consistent variable names like `functionAppName`, `serviceBusNamespaceName`, and `keyVaultName`, reused verbatim across group files for `existing` lookups.
- Reuse the same `tags` object shape across group files for auditability.
- Make outputs predictable so other group files and CI/CD workflows can compute matching lookups without file-specific logic.

---

## References

### Microsoft / Azure Documentation

| Topic | Link |
|---|---|
| Bicep overview | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/overview |
| Bicep best practices | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/best-practices |
| Bicep parameters | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/parameters |
| Bicep variables | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/variables |
| Bicep modules | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/modules |
| Bicep outputs | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/outputs |
| Bicep decorators | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/parameters#parameter-decorators |
| bicepconfig.json reference | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/bicep-config |
| Bicep CLI build reference | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/bicep-cli |
| Bicep what-if (used in Phase 3d) | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/deploy-what-if |
| `uniqueString()` function | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/bicep-functions-string#uniquestring |
| Azure Verified Modules (AVM) | https://azure.github.io/Azure-Verified-Modules/ |
| AVM Bicep resource modules index | https://azure.github.io/Azure-Verified-Modules/indexes/bicep/bicep-resource-modules/ |
| AVM Bicep pattern modules index | https://azure.github.io/Azure-Verified-Modules/indexes/bicep/bicep-pattern-modules/ |
| ARM API versions per resource type | https://learn.microsoft.com/en-us/azure/templates/ |

### Best Practices

- **Module contracts matter as much as resources** — the outputs drive downstream workflows and composition.
- **Name once, reuse everywhere** — deterministic names reduce review errors and environment drift.
- **Header comments help human review** — they keep module purpose and contract visible at the top of the file.
- **Reject obsolete API versions by default** — old versions quietly remove needed capabilities and policy support.
