---
name: aws-inventory-scan
description: 'Enumerate live AWS resources in every enabled region through the read-only aws-mcp server and write outputs/aws-migration-artifacts/aws-inventory.json, dependency-graph.json, and unmapped-resources.md, recording every resource type (including ones with no automated path), IaC sources, account scope, and scanned regions. Use when: running Phase 1 discovery, re-scanning an account or region, or validating an inventory with validate-inventory.'
---

# AWS Inventory Scan Skill

## Purpose

Produce a complete, structured inventory of the live AWS account so downstream agents have accurate inputs for architecture design, IaC, and code refactoring. Nothing discovered is dropped: resources without an automated path are recorded and routed to the manual-migration checklist.

## When to Use

As the first action in Phase 1, before any other discovery work.

## Inputs

| Input | Why it matters |
|---|---|
| `aws-mcp` server (`aws___run_script` or `aws___call_aws`, `aws___list_regions`) | The only source of live data; read-only enforced by an IAM discovery role ([references/read-only-access.md](references/read-only-access.md)) |
| Service catalogue via `skills/aws-to-azure-mapping/scripts/lookup-service.{sh,ps1}` | `discovery`/`discovery_api`, `tier`, and `data_migration` per resource type |
| `source-app/app-code/template.yaml` and other IaC files | Cross-check and IaC source detection (supplementary only) |
| `source-app/app-code/lambda/` | Implicit boto3 SDK dependencies |
| `source-app/doc/` | Architectural context |

## Process

**Primary source: the live AWS account through the read-only `aws-mcp` server.** Local files in `source-app/` are supplementary and never substitute for live data.

1. Authenticate. Call `sts get-caller-identity` through the `aws-mcp` API tool and record `aws_account_id`. Then run the write-permission simulation in [references/read-only-access.md](references/read-only-access.md); a principal that can write blocks the phase. If the server is missing, unauthenticated, or throttled after retries, stop: write no output and follow the failure path in the agent.
2. Account scope. Follow [references/account-scope.md](references/account-scope.md) and record `scope` (and `organization_id`). One inventory covers one account.
3. Regions. Use `aws___list_regions` (or `account list-regions`) to list enabled regions. Scan every one; the user-confirmed primary region becomes `aws_region` and the full list becomes `aws_regions_scanned`. Global services use region `global`.
4. Tagged baseline. Per region, call `resourcegroupstaggingapi get-resources` (paginate fully). Record the total ARN count in `coverage.tagging_api_resource_count`.
5. Catalogue enumeration. For every item in [references/aws-services-catalogue.md](references/aws-services-catalogue.md), and for every resource type seen in the baseline, run `lookup-service` to get the discovery method: `cloudcontrol` → `aws cloudcontrol list-resources --type-name <type> --region <r>`; `aws-api` → the `discovery_api` call. Set `discovery_source` per resource. Resources found only in the baseline keep `discovery_source: tagging-api`.
6. Route unknown and manual types. For each resource type, `lookup-service` exit 3 means `reason: not-in-catalogue`; `tier: manual` means `reason: tier-manual`. Keep the resource in `services` and add it to `unmapped_resources` with `manual_checklist: skills/migration-assessment/references/manual-migration-checklist.md`. If the catalogue is not installed, list every type you cannot map with certainty as `not-in-catalogue`.
7. IaC source detection. Record `iac_sources` (see [references/iac-sources.md](references/iac-sources.md)) and `iac_source` per resource.
8. Capture attributes from [references/key-attributes.md](references/key-attributes.md) using live API data as the authoritative value, including data size for data stores and S3 website hosting (static site signal).
9. Supplement with local source. Read Lambda sources for implicit boto3 calls (`implicit_dependencies`) and the template to cross-check names.
10. Map dependencies with [references/dependency-analysis.md](references/dependency-analysis.md).
11. Check coverage. Every baseline ARN is in `services` (`coverage.inventoried_count`) or in `coverage.excluded` with a reason. Any region or service that could not be enumerated goes in `coverage.enumeration_gaps`; a non-empty list means Phase 1 is `BLOCKED` and you write nothing.
12. Write outputs using [references/output-schemas.md](references/output-schemas.md): `aws-inventory.json`, `dependency-graph.json`, `unmapped-resources.md` (always, even when empty). `assessment-report.md` comes from the `migration-assessment` skill.
13. Validate. Run `scripts/validate-inventory.sh` (or `.ps1`) and require exit code 0, then complete [references/validation-checklist.md](references/validation-checklist.md). A missing runtime or failed validation blocks the phase.

## Reference Files

| File | Load when |
|---|---|
| [references/aws-services-catalogue.md](references/aws-services-catalogue.md) | Enumerating resources: minimum service list and discovery source per item |
| [references/key-attributes.md](references/key-attributes.md) | Capturing per-resource attributes, service-specific fields, and compliance tags |
| [references/account-scope.md](references/account-scope.md) | Recording single-account or organization scope; multi-account manual path |
| [references/iac-sources.md](references/iac-sources.md) | Detecting CloudFormation, SAM, CDK, Terraform, or console-created resources |
| [references/dependency-analysis.md](references/dependency-analysis.md) | Mapping dependencies with the fixed relationship-verb vocabulary |
| [references/output-schemas.md](references/output-schemas.md) | Writing `aws-inventory.json`, `dependency-graph.json`, `unmapped-resources.md`, the diagram, or IAM blocks |
| [references/validation-checklist.md](references/validation-checklist.md) | Final checks before marking Phase 1 complete |

## Rules

- Read-only. Use only list, describe, and get calls through `aws-mcp`. Never call create, update, delete, put, or tag APIs, and never run the AWS CLI directly.
- Never modify anything in `source-app/`.
- Never drop a resource. Unknown or `manual` types stay in `services` and are listed in `unmapped_resources` and `unmapped-resources.md`.
- Never write a partial inventory. Enumeration gaps block the phase.
- Never skip implicit dependencies; include `implicit_dependencies` even when it is `[]`.
- Always include `source_path` for every Lambda function.
- Never invent resources or counts; report only what the live APIs return.
- All relationships are bidirectional.
- Never capture secret values; names and metadata only.

## Scripts

| Script | When to run |
|---|---|
| `./scripts/validate-inventory.sh [--catalogue <path>] [inventory]` | Bash/macOS/Linux/WSL, immediately after writing `aws-inventory.json`. Exit 0 valid, 1 invalid, 2 usage error. Checks catalogue routing when the catalogue exists. |
| `./scripts/validate-inventory.ps1 [-InventoryPath <path>] [-CataloguePath <path>]` | Same checks on PowerShell 7+. |

## Outputs

- `outputs/aws-migration-artifacts/aws-inventory.json`: passes `validate-inventory`
- `outputs/aws-migration-artifacts/dependency-graph.json`: valid JSON, every edge endpoint is a node
- `outputs/aws-migration-artifacts/unmapped-resources.md`: one row per `unmapped_resources` entry, or "None"
- `outputs/aws-migration-artifacts/assessment-report.md`: see the `migration-assessment` skill

## References

| Topic | Link |
|---|---|
| AWS MCP Server | https://docs.aws.amazon.com/agent-toolkit/latest/userguide/getting-started-aws-mcp-server.html |
| Cloud Control supported resource types | https://docs.aws.amazon.com/cloudcontrolapi/latest/userguide/supported-resources.html |
| Resource Groups Tagging API | https://docs.aws.amazon.com/resourcegroupstagging/latest/APIReference/overview.html |
| CloudFormation resource type reference | https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/aws-template-resource-type-ref.html |
| AWS SAM template specification | https://docs.aws.amazon.com/serverless-application-model/latest/developerguide/sam-specification.html |
| boto3 SDK reference | https://boto3.amazonaws.com/v1/documentation/api/latest/index.html |
