---
name: module-organization
description: 'Owns the grouped Bicep layout: which subscription-scoped main.<group>.bicep file (and resource group) each resource belongs in, AVM module selection and version resolution, cross-group existing lookups, deployment order, and the no-local-module rule. Ships resolve-avm-version and the shared validate-bicep validator. Use when: assigning resources to group files, choosing or pinning an AVM module, wiring a cross-group reference, or validating outputs/bicep-templates.'
---


# Module Organization Skill

## Purpose

Structure Bicep templates as a small number of grouped, subscription-scoped orchestrator files (`main.networking.bicep`, `main.security.bicep`, `main.data.bicep`, `main.monitoring.bicep`, `main.messaging.bicep`, `main.compute.bicep`), each creating its own resource group, with clear boundaries so deployments are maintainable, independently redeployable, and free of circular dependencies. Incorporates AVM (Azure Verified Modules) selection guidance.

This skill is the single owner of the grouping, resource-group-per-group, cross-group lookup, and no-local-module rules. `bicep-generation`, `parameter-management`, and `iac-transformation` link here instead of restating them.

**There are no local module files in this convention.** Every resource is declared by calling an AVM module (`br/public:avm/res/...` or `br/public:avm/ptn/...`) directly inside the appropriate `main.<group>.bicep` file — never wrapped in a local `modules/*.bicep` file.

## When to Use

Before writing any Bicep file. This skill defines the group-file structure and AVM module choices that all other IaC work follows. The end-to-end CloudFormation conversion procedure that calls into it is `skills/iac-transformation/SKILL.md`.

## Inputs

| Path | Why it matters |
|---|---|
| `outputs/azure-architecture-output/design-document.md` | Section `5. Bicep Module Spec` is the authoritative resource list; every entry maps to a group file |
| `skills/aws-to-azure-mapping/references/service-catalogue.json` (via `scripts/lookup-service.*`) | Default Azure target and AVM module per CloudFormation type |
| `outputs/bicep-templates/` | Target output directory for all generated Bicep files |

## Process

1. **Configure `bicepconfig.json`** — mandatory first step: [steps/01-configure-bicepconfig.md](steps/01-configure-bicepconfig.md).
2. Read section `5. Bicep Module Spec` of `outputs/azure-architecture-output/design-document.md` for the full resource list.
3. **Select AVM modules** using the decision tree: [steps/02-select-avm-modules.md](steps/02-select-avm-modules.md).
4. **Resolve module versions**: [steps/03-resolve-module-versions.md](steps/03-resolve-module-versions.md).
5. **Assign each resource to a group file and wire cross-group references**: [steps/04-group-assignment.md](steps/04-group-assignment.md).
6. Write each `main.<group>.bicep`: subscription-scoped, its own resource group, parameters, direct AVM module calls, `existing` lookups for cross-group references, and outputs (including `resourceGroupName`). File-level conventions (header, decorators, naming, outputs) are in `skills/bicep-generation/SKILL.md`.
7. Run the pitfalls check before declaring templates complete: [steps/05-pitfalls-checklist.md](steps/05-pitfalls-checklist.md).

Each step file states its own prerequisites and links to the next step — follow them in order on first use of this skill; jump directly to the relevant step file when only one stage needs revisiting.

---


## Step & Reference Index

| File | Purpose |
|---|---|
| [steps/01-configure-bicepconfig.md](steps/01-configure-bicepconfig.md) | Mandatory `bicepconfig.json` module alias setup |
| [steps/02-select-avm-modules.md](steps/02-select-avm-modules.md) | Pattern vs resource module decision tree |
| [steps/03-resolve-module-versions.md](steps/03-resolve-module-versions.md) | Version resolution, restore/build validation across all group files |
| [steps/04-group-assignment.md](steps/04-group-assignment.md) | The 6 default groups, one resource group per group, per-group file skeleton, cross-group `existing` lookup pattern, deployment order |
| [steps/05-pitfalls-checklist.md](steps/05-pitfalls-checklist.md) | 8-point pre-completion checklist (Linux plan config, Python runtime, naming limits, cross-RG role assignments, cross-group naming drift) |
| [references/aws-to-avm-module-mapping.md](references/aws-to-avm-module-mapping.md) | AWS service → Azure service → AVM module catalog, by category |
| [references/cloudformation-to-bicep-mapping.md](references/cloudformation-to-bicep-mapping.md) | CloudFormation/SAM syntax → Bicep syntax equivalence table |

---

## Rules

- **No local module files — ever.** Do not create `modules/*.bicep` wrapper files. Call the AVM module directly inside the relevant `main.<group>.bicep`.
- **No shared helper/naming files either.** Each `main.<group>.bicep` inlines its own naming variables, even if that duplicates a formula used in another group file. This keeps every group file independently deployable with no file-to-file source dependency.
- **Every `main.<group>.bicep` MUST declare `targetScope = 'subscription'`** and create its own resource group named `rg-<workload>-<group>-<env>-<regionAbbr>` (see [steps/04-group-assignment.md](steps/04-group-assignment.md)). Deployments never require a pre-existing resource group.
- **Never create circular group dependencies** — if group A needs a resource from group B and B needs one from A, split the shared resource into whichever group is more foundational (usually `networking` or `security`).
- **Cross-group references use `existing` resource lookups scoped to the owning group's resource group, with the exact same naming formulas.** Never pass values via module outputs across separate top-level deployments.
- **Always output `resourceGroupName`, plus `resourceId`, `name`, and `principalId`** (where applicable) for every resource that another group or a downstream agent needs to reference.
- **Every resource must use an AVM module** (`br/public:avm/res/...` or `br/public:avm/ptn/...`) — no raw `resource` declarations unless no AVM module exists for that resource type.
- **Never vendor or copy AVM source into the repo** — reference modules via `br/public:avm/...`.
- **Cite the AVM module** in `outputs/bicep-templates/README.md` for each resource, for example "`avm/res/storage/storage-account:0.33.3` (selected per module-organization)".

## Outputs

- `outputs/bicep-templates/bicepconfig.json` with `modulePath: "bicep"`
- `outputs/bicep-templates/main.<group>.bicep` for each group in use (default set in [steps/04-group-assignment.md](steps/04-group-assignment.md)), each subscription-scoped and containing only parameters, its resource group, AVM module calls or `existing` lookups, and outputs
- No `outputs/bicep-templates/modules/` directory
- `scripts/validate-bicep.sh --bicep-root <workspace>/outputs/bicep-templates` (syntax-only) exits 0

---

## Scripts

Both scripts are read-only. Paths are relative to the plugin root that contains `skills/`.

| Script | Purpose |
|---|---|
| `scripts/resolve-avm-version.sh` / `.ps1` | Prints the latest published version of an AVM `res/`, `ptn/`, or `utl/` module from its CHANGELOG. Exit 0 success, 1 fetch failure or no version, 2 usage error |
| `scripts/validate-bicep.sh` / `.ps1` | Shared validator (also used by `parameter-management` and Phase 3d). Restores and builds every `main.*.bicep` with `az bicep`, or the standalone `bicep` CLI when `az` is absent. With an environment and location it also runs a subscription-scope what-if per group (needs `az` and a signed-in subscription) and fails on missing parameter files, CLI failures, malformed results, or blocking deletes |

Phase 3a runs the validator in syntax-only mode and requires exit code 0:

```bash
bash skills/module-organization/scripts/validate-bicep.sh --bicep-root <workspace>/outputs/bicep-templates
```

The what-if mode (`--environment <env> --location <region> --subscription <id>`) is read-only too, but needs a confirmed environment, region, and subscription, so it runs in Phase 3d under `skills/what-if-validation/SKILL.md`.

```bash
bash skills/module-organization/scripts/resolve-avm-version.sh storage/storage-account
```

---

## References

### Microsoft / Azure Documentation

| Topic | Link |
|---|---|
| Azure Verified Modules (AVM) home | https://azure.github.io/Azure-Verified-Modules/ |
| AVM Bicep resource modules index | https://azure.github.io/Azure-Verified-Modules/indexes/bicep/bicep-resource-modules/ |
| AVM Bicep pattern modules index | https://azure.github.io/Azure-Verified-Modules/indexes/bicep/bicep-pattern-modules/ |
| AVM versioning and changelog guidance | https://azure.github.io/Azure-Verified-Modules/specs/shared/versioning/ |
| Bicep modules documentation | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/modules |
| bicepconfig.json module aliases | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/bicep-config-modules |
| `az bicep restore` command | https://learn.microsoft.com/en-us/cli/azure/bicep#az-bicep-restore |
| ARM role assignment resource | https://learn.microsoft.com/en-us/azure/templates/microsoft.authorization/roleassignments |
| CloudFormation to Bicep migration | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/migrate-template |
| Bicep dependency management | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/resource-dependencies |
| Azure deployment scopes | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/deploy-to-subscription |

### AWS Documentation

| Topic | Link |
|---|---|
| CloudFormation resource type reference | https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/aws-template-resource-type-ref.html |
| CloudFormation intrinsic function reference | https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/intrinsic-function-reference.html |
| SAM resource and property reference | https://docs.aws.amazon.com/serverless-application-model/latest/developerguide/sam-specification-resources-and-properties.html |

### Best Practices

- **Always restore (`--force`) before building.** AVM module references require the cache to be populated first; the build fails with `artifact does not exist` if the cache is stale. `validate-bicep` does both.
- **`modulePath: "bicep"` in bicepconfig.json is the only correct value** — `"bicep/public"` does not exist in MCR and causes a confusing registry error.
- **Append `Avm` to all inner AVM module `name:` values** — duplicate deployment IDs cause ARM 409 conflicts when the same name is used at both the outer and inner module level.
- **Always validate breaking changes** between AVM versions before upgrading — check the CHANGELOG at `https://raw.githubusercontent.com/Azure/bicep-registry-modules/main/avm/res/<module>/CHANGELOG.md`.

---

## Runtime Detection

Use Bash first; otherwise PowerShell 7+ (Windows PowerShell 5.1 is not supported by these scripts).

| Priority | Runtime | Condition | Script |
|---|---|---|---|
| 1 (preferred) | Bash | `az` or `bicep` for validation (`jq` and `az` for what-if); `curl` for version resolution | `bash skills/module-organization/scripts/<script>.sh [args]` |
| 2 | PowerShell 7+ | `pwsh`; `az` or `bicep` for validation | `pwsh -File skills/module-organization/scripts/<script>.ps1 [args]` |

If neither runtime, or neither `az` nor `bicep`, is available, stop and report the missing prerequisite as a blocker.
