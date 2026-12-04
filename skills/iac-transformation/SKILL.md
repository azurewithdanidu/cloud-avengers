---
name: iac-transformation
description: 'Convert CloudFormation/SAM resources into grouped AVM Bicep: parse the template, map every resource type through the service catalogue, assign groups, emit main.<group>.bicep and per-environment .bicepparam files, validate with validate-bicep, and record manual items as open questions. Use when: running Phase 3a, converting a CloudFormation or SAM template (or a CDK-synthesized template) to Bicep, or repairing outputs/bicep-templates after a failed validation. DO NOT USE FOR: authoring or reviewing a single per-environment .bicepparam file or per-environment SKUs on its own (use parameter-management).'
---

# IaC Transformation Skill

## Purpose

End-to-end procedure that turns the source CloudFormation/SAM template and the Phase 2 design into `outputs/bicep-templates/`. It orchestrates the other IaC skills and does not restate their rules:

| Concern | Owner |
|---|---|
| CloudFormation type to Azure target and AVM module | `skills/aws-to-azure-mapping/scripts/lookup-service.*` (catalogue `references/service-catalogue.json`) |
| Group files, one resource group per group, AVM selection and versions, cross-group lookups, no local modules | `skills/module-organization/SKILL.md` |
| Header, decorators, naming (single resource group rule), outputs | `skills/bicep-generation/SKILL.md` |
| `parameters/<env>/<group>.bicepparam` | `skills/parameter-management/SKILL.md` |
| Template syntax and intrinsic functions | `skills/module-organization/references/cloudformation-to-bicep-mapping.md` |

This skill generates and validates files only. It never deploys, never runs what-if against a subscription, and never writes CI/CD (Phase 3c) or deployment scripts (Phase 3d).

## When to Use

- Phase 3a of `/run-migration`, after Phase 2 has produced the design document
- A user asks to convert a CloudFormation or SAM template to Bicep
- `validate-bicep` failed on `outputs/bicep-templates/` and the files need repair

## Inputs

| Path | Required | Use |
|---|---|---|
| `outputs/azure-architecture-output/design-document.md` | Yes | Section `5. Bicep Module Spec` is the contract: resources, groups, AVM modules, parameters, outputs, security controls, environment differences, and documented exceptions |
| `outputs/azure-architecture-output/service-mapping.md` | Yes | AWS-to-Azure decisions and resource counts made in Phase 2 |
| `outputs/aws-migration-artifacts/aws-inventory.json` | Yes | Live resources, including ones that have no template (`live-only`) |
| `outputs/aws-migration-artifacts/unmapped-resources.md` | If present | Types Phase 1 already routed to the manual path |
| CloudFormation/SAM template(s) under `source-app/` | If present | Source properties (read-only; never modify `source-app/`) |
| Azure region and workload name | Yes | From the orchestrator; no defaults |

If the design document or its section `5. Bicep Module Spec` is missing, stop and mark Phase 3a `BLOCKED` in `outputs/migration-task-plan.md`. Do not reconstruct the design from the template.

## Supported IaC Sources

| Source | Handling |
|---|---|
| CloudFormation JSON/YAML, SAM (`Transform: AWS::Serverless-2016-10-31`) | Automated |
| AWS CDK | Automated only on a synthesized template (`cdk.out/*.template.json`). The user runs `cdk synth` first; this skill never executes project code |
| Serverless Framework | Automated only on an already packaged CloudFormation template (`.serverless/cloudformation-template-update-stack.json`) |
| Terraform, Pulumi, console-created resources with no template | Not converted automatically. Resources still present in `aws-inventory.json` are generated from inventory attributes and flagged `source: live-only`; anything else is a manual item |

## Procedure

Track progress in a conversion ledger (one row per CloudFormation logical ID or live-only resource); it becomes part of `outputs/bicep-templates/README.md` (template: [references/conversion-report-template.md](references/conversion-report-template.md)).

### 1. Locate and parse the template

1. Find templates under `source-app/` (`template.yaml`, `template.json`, `*.template.json`, nested-stack children). Record each path and source type.
2. Parse the template with a CloudFormation-aware reader. YAML short-form tags (`!Ref`, `!GetAtt`, `!Sub`, ...) break plain YAML loaders; see [references/cfn-template-parsing.md](references/cfn-template-parsing.md).
3. Expand SAM resources and `Globals` into their generated CloudFormation resources, and flatten local nested stacks.
4. List `Parameters`, `Mappings`, `Conditions`, `Resources` (logical ID and `Type`), and `Outputs`/exports.

### 2. Resolve every resource type

For each distinct `Type`, run the read-only lookup (Bash first, PowerShell 7+ otherwise):

```bash
bash skills/aws-to-azure-mapping/scripts/lookup-service.sh AWS::Lambda::Function
pwsh -File skills/aws-to-azure-mapping/scripts/lookup-service.ps1 -ResourceType AWS::Lambda::Function
```

| Result | Action |
|---|---|
| Exit 0, `tier` `full` or `partial` | Use `azure_target` and `avm_module`. Load the owning skill named in `owner_skill` for `partial` guidance |
| Exit 0, `tier` `manual` | Do not generate Bicep. Ledger status `manual`; list it under `## Manual Items` with a link to `skills/migration-assessment/references/manual-migration-checklist.md` |
| Exit 3 (service not in the catalogue) | Ledger status `manual` and an open question; never drop the resource |
| Exit 2 | Usage error in the call; fix the argument and rerun |
| Script missing or no runtime | Stop and mark Phase 3a `BLOCKED` |

Then reconcile with the design document. Section `5. Bicep Module Spec` wins when it records an explicit exception (for example Functions HTTP without API Management). Any other disagreement between the catalogue, `service-mapping.md`, and the design goes under `## Open Questions` and follows the design document.

Some types are folded into another resource rather than converted 1:1 (IAM roles and policies become managed identities and role assignments, `AWS::Lambda::Permission` and event source mappings become trigger configuration). Rules: [references/cfn-template-parsing.md](references/cfn-template-parsing.md#folded-types).

Decision defaults to apply when the design does not override them: API Gateway REST/HTTP maps to API Management fronting Azure Functions (`Consumption` dev, `StandardV2` prod) as shown in [references/api-gateway-to-apim.md](references/api-gateway-to-apim.md); engine-specific database targets, SNS scenarios, and Azure Managed Redis follow `skills/module-organization/references/aws-to-avm-module-mapping.md`. Service-family details: `containers-to-aca-aks`, `rds-to-azure-databases`, `networking-migration`, `eventing-and-messaging`.

### 3. Assign groups and resolve versions

1. Assign every converted resource to a group per `skills/module-organization/steps/04-group-assignment.md`. The group recorded in the design document wins.
2. Resolve each AVM module version with `skills/module-organization/scripts/resolve-avm-version.sh <module>` (or `.ps1`). Never guess a version.
3. Check the security baseline for each Azure service with Microsoft Learn MCP (`microsoft_docs_search` "<service> security baseline", then `microsoft_docs_fetch`) and apply controls per `skills/azure-security-patterns/SKILL.md`. Record the control IDs applied; if no baseline exists, record that as a warning in the README.

### 4. Emit Bicep

1. Write `outputs/bicep-templates/bicepconfig.json` per `skills/module-organization/steps/01-configure-bicepconfig.md`.
2. Write one `main.<group>.bicep` per group per `skills/bicep-generation/SKILL.md`: header, parameters, its own resource group, AVM module calls, `existing` lookups for cross-group references, outputs including `resourceGroupName`.
3. Translate template constructs with `skills/module-organization/references/cloudformation-to-bicep-mapping.md`: `Parameters` to `param`, `NoEcho` to `@secure()`, `Conditions` to `if`, exports and `Fn::ImportValue` to `existing` lookups, `DeletionPolicy: Retain` to a `CanNotDelete` lock on prod data resources.
4. Carry over property intent (memory, timeouts, retention, encryption, versioning, CORS) where the AVM module has an equivalent; record anything without an equivalent in the ledger notes.
5. Identities and role assignments per `skills/azure-auth-patterns/SKILL.md`; cross-resource-group assignments per `skills/module-organization/steps/05-pitfalls-checklist.md` item 4.
6. Use Azure MCP `bicepschema` to confirm resource property names when a raw `resource` declaration is unavoidable.

### 5. Emit parameters

Write `outputs/bicep-templates/parameters/<env>/<group>.bicepparam` for `dev`, `staging`, and `prod` per `skills/parameter-management/SKILL.md`. Never write secret values.

### 6. Validate

```bash
bash skills/module-organization/scripts/validate-bicep.sh --bicep-root <workspace>/outputs/bicep-templates
```

Syntax-only mode (no `--environment`) restores and builds every group file and deploys nothing. Exit code 0 is the Phase 3a gate. On failure, fix and rerun; after three failed attempts on the same error, record a blocker. Then run the checklist in `skills/module-organization/steps/05-pitfalls-checklist.md`.

### 7. Report

Write `outputs/bicep-templates/README.md` from [references/conversion-report-template.md](references/conversion-report-template.md): group set and justification, AVM modules and versions, conversion ledger, manual items, live-only resources, raw resources, security baseline notes, open questions, and the validator result. Update only the Phase 3a row and task list in `outputs/migration-task-plan.md` (`skills/task-tracking/SKILL.md`), copying open questions there.

## Rules

- Never ask the user questions during the procedure. Record open questions in the README and the task plan; if a question blocks a resource, leave that resource out, mark it in the ledger, and mark Phase 3a `BLOCKED` only when the gap prevents a valid deployment.
- Never drop a resource: every logical ID and live-only resource ends in the ledger as `converted`, `folded`, `manual`, `live-only`, or `not-needed` (with a reason).
- Write only under `outputs/bicep-templates/` (plus the Phase 3a section of `outputs/migration-task-plan.md`).
- Run only read-only validators (`lookup-service`, `resolve-avm-version`, `validate-bicep` syntax-only). Never run commands that create, change, or delete Azure resources.
- Outputs must not look complete when they are not: if the phase is blocked, say so at the top of the README.

## Outputs

| Path | Content |
|---|---|
| `outputs/bicep-templates/bicepconfig.json` | AVM module alias |
| `outputs/bicep-templates/main.<group>.bicep` | One subscription-scoped file per group |
| `outputs/bicep-templates/parameters/<env>/<group>.bicepparam` | One per group per environment |
| `outputs/bicep-templates/README.md` | Conversion report and open questions |

## References

| File | Purpose |
|---|---|
| [references/cfn-template-parsing.md](references/cfn-template-parsing.md) | Reading templates, SAM expansion, nested stacks, folded types, CDK and other sources |
| [references/api-gateway-to-apim.md](references/api-gateway-to-apim.md) | API Gateway to API Management with an Azure Functions backend (compiling example) |
| [references/conversion-report-template.md](references/conversion-report-template.md) | `outputs/bicep-templates/README.md` structure |
| [CloudFormation resource type reference](https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/aws-template-resource-type-ref.html) | Source property semantics (AWS Knowledge MCP `aws___read_documentation`) |
| [AVM Bicep resource module index](https://azure.github.io/Azure-Verified-Modules/indexes/bicep/bicep-resource-modules/) | Module paths |
