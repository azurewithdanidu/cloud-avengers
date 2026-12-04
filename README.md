# AI-Assisted AWS to Azure Migration Factory

**Version:** 2.0.0 · [CHANGELOG](CHANGELOG.md) · [AGENTS.md](AGENTS.md)

A publishable plugin providing **10 specialist migration agents** and **29 skills** for an AWS-to-Azure migration workflow focused on Python serverless workloads and CloudFormation — from live account discovery through architecture design, code refactoring, IaC generation, CI/CD pipelines, and deployment validation. This is not a general-purpose migration engine for every AWS workload; see [Supported Workloads](#supported-workloads).

Installable as a plugin in Copilot CLI, Claude Code, and VS Code. All skill scripts run on macOS, Linux, WSL, and Windows (Bash + PowerShell 5.1 / 7+).

---

## Install

### Copilot CLI or Claude Code (recommended)
```
/plugin install azurewithdanidu/cloud-avengers
```

### Any agent runtime — latest `main`
```
npx skills add azurewithdanidu/cloud-avengers
```

After installing, start a migration with:
```
/run-migration
```

---

## Quick Start (VS Code / Copilot Chat)

**Prerequisites:**
- VS Code with the GitHub Copilot extension (agent mode enabled)
- AWS credentials configured for the AWS MCP server with read access to the source account (AWS CLI may be used for local credential setup, not as a discovery fallback)
- Explicit AWS account ID, primary AWS region, and target Azure region; there are no default regions. Discovery still scans all enabled AWS regions.
- Azure CLI with Contributor access to the target subscription (used only by `@azure-deployer` after approval)
- MCP servers configured and authenticated: `aws-mcp` · `aws-knowledge-mcp` · `microsoft-learn` · `azure-mcp` (see [Installing the MCP Servers](#installing-the-mcp-servers))
- `uv`/`uvx` and Node.js LTS (`npx`) to start the MCP servers
- Source code and CloudFormation/SAM template staged under read-only `source-app/` (expected paths: `app-code/template.yaml`, `app-code/lambda/`, and optional `doc/`)

**Option 1 — Slash command (recommended):**
```
/run-migration
```
The slash command collects your AWS account ID, primary AWS region, and target Azure region, then hands off to `@migration-project-manager`. The orchestrator pauses for your approval before Phase 3d deploys anything to Azure.

**Option 2 — Invoke the orchestrator directly:**
```
@migration-project-manager Run the migration pipeline for AWS account <your-account-id> in AWS region <your-aws-region>, targeting Azure region <your-azure-region>
```

**Option 3 — Run individual phases:**

| Step | Agent | Sample prompt |
|------|-------|---------------|
| 1 — Discovery | `@aws-discovery` | `Discover all resources in AWS account <id> and produce the inventory artifacts` |
| 2 — Architecture | `@azure-architect` | `Design Azure architecture based on the discovery outputs in outputs/aws-migration-artifacts/` |
| 3a — IaC | `@iac-transformation` | `Convert the CloudFormation template to Bicep using AVM modules` |
| 3b — Code | `@code-refactor` | `Refactor all Lambda functions to the Azure Functions Python v2 model` |
| 3c — Pipelines | `@pipeline-builder-agent` | `Create GitHub Actions CI/CD pipelines for infra, functions, and static web app` |
| 3d — Deploy | `@azure-deployer` | `Deploy the generated Bicep and Azure Functions after I approve the what-if results` |
| 4 — Validation | `@deployment-validation` | `Validate all generated artifacts and produce a validation report` |

---

## Supported Workloads

These tiers describe the implemented guidance, not a guarantee of functional parity. Review and test all generated artifacts before deployment.

| Tier | Workloads | Boundary |
|---|---|---|
| Green - primary path | Python Lambda, API Gateway (to API Management), S3, CloudFormation/SAM | Python Lambda to Azure Functions (Python v2 model) and CloudFormation/SAM to grouped AVM Bicep are the strongest paths. API Gateway usage plans, API keys, and mapping templates need manual review in API Management. |
| Yellow - guided/partial | DynamoDB, Node.js Lambda, containers (ECS, EKS, ECR), RDS and Aurora, networking (VPC, ELB, Route 53, CloudFront), Step Functions, SNS, SQS, EventBridge, Kinesis, data migration | Category skills give engine- and service-specific mapping, design rules, and IaC guidance. Data transfer runs only in Phase 3d after approval. Expect manual refactoring and validation. |
| Red - manual path | Every other AWS service, multi-account Organizations, .NET and other Lambda runtimes, Terraform and other non-CloudFormation IaC | Discovery records the resource and the assessment routes it to the manual-migration checklist. No automated transformation or parity validation. |

Every AWS CloudFormation resource type has an entry in the machine-readable [service catalogue](skills/aws-to-azure-mapping/references/service-catalogue.json), checked against a dated snapshot of AWS resource types in CI. Each entry gives the Azure target, coverage tier (`full`, `partial`, or `manual`), discovery source, and owning skill, so no discovered resource is silently dropped.

## MCP Requirements and Recovery

The workflow depends on four MCP servers. The plugin ships their configuration in [`.mcp.json`](.mcp.json) (Copilot CLI and Claude Code) and [`.vscode/mcp.json`](.vscode/mcp.json) (VS Code). See [MCP Servers](#mcp-servers) for which agent uses which server. Verify connectivity, credentials, and permissions before starting a live run.

### Installing the MCP Servers

| Host | How servers load | Verify |
|---|---|---|
| Copilot CLI | Automatically from the plugin's `.mcp.json` after `/plugin install` | `/mcp show` |
| Claude Code | Automatically from the plugin's `.mcp.json` | `/mcp` |
| VS Code | Open the repo; `.vscode/mcp.json` prompts for the AWS profile and region. For `npx skills add` installs, copy `.vscode/mcp.json` into your workspace | MCP: List Servers |

Prerequisites for every host: `uv`/`uvx`, Node.js LTS (`npx`), an AWS profile for a dedicated read-only discovery role exported as `AWS_PROFILE` (see below), and `az login` for the Azure MCP server.

Server keys are part of the agent contract: `aws-mcp`, `aws-knowledge-mcp`, `microsoft-learn`, and `azure-mcp`. Renaming a key breaks agent tool references. `azure-mcp` starts with `--read-only`. `aws-mcp` (AWS MCP Server through `mcp-proxy-for-aws-cli`, SigV4 with your AWS profile) is made read-only in AWS IAM rather than by the proxy's `--read-only` flag, which is only a client-side filter and can hide the server's API tool: use a role with `ReadOnlyAccess` plus the data-read deny policy in [read-only-access.md](skills/aws-inventory-scan/references/read-only-access.md). Phase 1 simulates write actions for that principal and stops if any is allowed. Deployment uses the Azure CLI behind the `@azure-deployer` approval gate, never an MCP server. Mermaid Chart is an optional VS Code extension used for diagram validation; other hosts validate Mermaid syntax as text.

### Recovery

- **Missing or misconfigured AWS MCP:** stop Phase 1, install/configure the server in your host runtime, and reconnect. Local templates do not substitute for a live inventory.
- **Authentication failure:** configure SSO or short-lived credentials locally for the MCP server, then retry `sts:GetCallerIdentity` through MCP. Never paste credentials into chat or commit them.
- **Throttling or partial discovery:** report the failing calls and affected regions/services, wait for the provider's retry window, and retry the incomplete enumeration. Do not mark Phase 1 complete or pass a partial inventory downstream.
- **Other required MCP unavailable:** stop the affected phase, report the server key and failing call, mark the phase `BLOCKED` in `outputs/migration-task-plan.md`, restore access, and resume that phase.

**No automatic AWS CLI, Config, or Resource Explorer discovery fallback is implemented.** If MCP cannot be restored, use separate read-only tooling for manual assessment; do not report that assessment as a completed plugin migration.

## Validation and Mutation Safeguards

- Inventory must pass the Bash or PowerShell inventory validator, including typed fields and exact resource-count agreement.
- Grouped Bicep validators require successful restore/build. Environment-specific what-if fails on missing group parameters, failed CLI calls, malformed results, or blocking data-resource deletes.
- RBAC and OIDC helper scripts require interactive `APPROVE` confirmation. Their PowerShell implementations require PowerShell 7+; `-WhatIf` makes no Azure calls.
- The project manager must obtain explicit approval, recorded in `outputs/deployment/approval-record.md`, before Phase 3d deploys or migrates data and before Phase 4 writes test data or redeploys. Only `@azure-deployer` runs Azure-mutating commands.
- **Prompt instructions and script confirmation are not a non-bypassable security boundary.** Enforce host tool permissions and protected deployment environments externally; otherwise have a human execute the proposed commands.

Structural validation does not establish live inventory completeness or application parity. Formal schemas for every artifact, data-changing smoke-test hardening, and real-account integration tests remain separate work.

---

## Repository Structure

See [AGENTS.md](AGENTS.md) for the complete canonical reference. Summary:

```
.claude-plugin/
└── plugin.json             ← Canonical version source (semver). All release scripts read from here.

agents/                     ← USER-FACING PRODUCT. All 10 migration agents live here.
│                             Each agent is self-contained: instructions baked into the file.
├── migration-project-manager.agent.md   ← Orchestrator — invoke first
├── aws-discovery.agent.md               ← Phase 1
├── azure-architect.agent.md             ← Phase 2
├── iac-transformation.agent.md          ← Phase 3a (parallel)
├── code-refactor.agent.md               ← Phase 3b (parallel)
├── pipeline-builder-agent.agent.md      ← Phase 3c (parallel)
├── azure-deployer.agent.md              ← Phase 3d
├── deployment-validation.agent.md       ← Phase 4
├── skill-evolution-engine.agent.md      ← Meta: fix/improve existing skills
└── skill-generator-agent.agent.md       ← Meta: create new skills

commands/
└── run-migration.md        ← /run-migration slash command. Primary user entry point.

skills/                     ← 29 skills, each as skills/<name>/SKILL.md.
├── aws-inventory-scan/     ← aws-discovery
├── migration-assessment/   ← aws-discovery
├── architecture-design/    ← azure-architect
├── architecture-diagramming/ ← azure-architect
├── cost-analysis/          ← azure-architect
├── cost-estimator/         ← azure-architect
├── data-migration/         ← azure-architect, azure-deployer
├── containers-to-aca-aks/  ← azure-architect, iac-transformation
├── rds-to-azure-databases/ ← azure-architect, iac-transformation
├── networking-migration/   ← azure-architect, iac-transformation
├── eventing-and-messaging/ ← azure-architect, code-refactor, iac-transformation
├── step-functions-to-durable-functions/ ← azure-architect, code-refactor
├── iac-transformation/     ← iac-transformation
├── module-organization/    ← iac-transformation
├── parameter-management/   ← iac-transformation
├── lambda-to-functions/    ← code-refactor
├── sdk-migration/          ← code-refactor
├── github-actions-oidc/    ← pipeline-builder
├── multi-env-strategy/     ← pipeline-builder
├── workflow-generation/    ← pipeline-builder
├── smoke-testing/          ← azure-deployer, deployment-validation
├── what-if-validation/     ← azure-deployer, deployment-validation
├── orchestration/          ← migration-pm
├── phase-delegation/       ← migration-pm
├── aws-to-azure-mapping/   ← shared (owns references/service-catalogue.json)
├── azure-auth-patterns/    ← shared
├── azure-security-patterns/ ← shared
├── bicep-generation/       ← shared
└── task-tracking/          ← shared
.github/
├── prompts/                VS Code prompt files (run-migration mirrors commands/run-migration.md; plugin-critical-review).
├── workflows/              CI/CD: unit-tests, skill-security-scan, evals, catalogue-refresh, release automation.
├── actions/                Composite actions (install-waza).
└── scripts/
    ├── catalogue/          refresh-cfn-snapshot.{sh,ps1}
    ├── release/            extract-version.sh · extract-changelog.sh · create-tag-and-release.sh
    ├── security/           run-skillspector-scan.sh · check-skillspector-threshold.sh
    └── test/               Install-Pester.ps1 · install-bats.sh

tests/
├── unit/                   Pester (.Tests.ps1) + bats (.bats) unit tests for all skill scripts
├── fixtures/               Dated snapshot of AWS CloudFormation resource types (catalogue completeness test)
└── evals/                  Waza YAML evaluation task suites

evals/                      Python offline eval framework (python3 -m evals.run_evals). Not run in CI.
.mcp.json                   MCP server configuration for Copilot CLI and Claude Code
.vscode/mcp.json            MCP server configuration for VS Code

visualizer/                 Migration Dashboard — Vite SPA. Not part of the plugin.
docs/                       Extended documentation and design specs.
```

---

## Migration Pipeline

```
/run-migration
      │
      ▼
migration-project-manager   ← Orchestrates all phases
      │
      ├─► Phase 1:  aws-discovery            → outputs/aws-migration-artifacts/
      │
      ├─► Phase 2:  azure-architect          → outputs/azure-architecture-output/
      │
      ├─► Phase 3a: iac-transformation       → outputs/bicep-templates/        ┐
      ├─► Phase 3b: code-refactor            → outputs/azure-functions/         ├─ parallel
      ├─► Phase 3c: pipeline-builder-agent   → outputs/github-workflows/        ┘
      │
      ├─► Approval gate (human)
      ├─► Phase 3d: azure-deployer           → deploys to Azure, outputs/deployment/
      │
      └─► Phase 4:  deployment-validation    → outputs/validation-report.md
```

---

## The Agents

All agents live in [`agents/`](agents/). Instructions are baked directly into each agent file — no separate instruction overlays needed for plugin users.

### `@migration-project-manager`
The orchestrator. Runs all phases in dependency order (Discovery → Architecture → IaC + Code Refactor + Pipelines in parallel → approval gate → Deploy → Validation), verifies output artifacts after each phase, and maintains a live task plan at `outputs/migration-task-plan.md`.

### `@aws-discovery`
Read-only discovery of all AWS resources through the AWS MCP Server (`aws-mcp`, signed with a read-only IAM discovery role that Phase 1 verifies). Uses Cloud Control where a resource type supports listing and the service's own list/describe APIs otherwise, as recorded in the service catalogue. Scans all enabled regions and produces:
- `outputs/aws-migration-artifacts/aws-inventory.json`: every discovered resource with metadata, including types with no automated path
- `outputs/aws-migration-artifacts/dependency-graph.json`: service dependency relationships
- `outputs/aws-migration-artifacts/assessment-report.md`: complexity ratings, data-migration needs, and effort estimates
- `outputs/aws-migration-artifacts/unmapped-resources.md`: resources routed to the manual-migration checklist

### `@azure-architect`
Maps AWS services to Azure equivalents from the service catalogue, produces the architecture design document defined by the architecture-design skill template, and generates Mermaid diagrams, service mapping tables, cost comparisons, and a data-migration plan using Microsoft Learn MCP. Outputs:
- `outputs/azure-architecture-output/design-document.md`
- `outputs/azure-architecture-output/architecture-diagram-azure.md`
- `outputs/azure-architecture-output/service-mapping.md`
- `outputs/azure-architecture-output/cost-comparison.md`
- `outputs/azure-architecture-output/data-migration-plan.md`

### `@iac-transformation`
Converts AWS CloudFormation to grouped, subscription-scoped Azure Bicep orchestrators (`main.<group>.bicep`) that call AVM modules directly, without local resource modules. Generates per-group parameter files at `parameters/<env>/<group>.bicepparam` for `dev`, `staging`, and `prod`. Outputs write only to `outputs/bicep-templates/`; it never deploys or writes CI/CD. Resource types with no automated mapping are recorded as open items rather than dropped.

### `@code-refactor`
Rewrites Python Lambda handlers to the Azure Functions Python v2 (decorator) model and adds a `GET /api/health` endpoint. Replaces `boto3` with Azure SDKs and `azure-identity`. Node.js handlers get a guided partial path; other runtimes are manual. When Phase 1 found a static site, copies its assets to `outputs/frontend/`. Outputs write to `outputs/azure-functions/`.

### `@pipeline-builder-agent`
Designs and builds GitHub Actions CI/CD pipelines for Azure deployment using OIDC / Workload Identity Federation (no long-lived credentials). Generates workflows for infra (one subscription-scope deployment per Bicep group), functions, and the static web app when one exists, under `outputs/github-workflows/`. Copy them into your application repository's `.github/workflows/`.

### `@azure-deployer`
Phase 3d. Deploys generated Bicep templates, Azure Functions, approved data migrations, and Static Web App content with the Azure CLI, only after the orchestrator records approval of the what-if results in `outputs/deployment/approval-record.md`. Records results in `outputs/deployment/deployment-log.md` and runs smoke tests against `/api/health`.

### `@deployment-validation`
Validates the deployed environment and generated artifacts: Bicep build, security posture, RBAC, smoke tests, and measurable parity checks. Writes or redeploys only within the approved scope. Outputs `outputs/validation-report.md`, whose first line is `## Status: PASSED` or `## Status: FAILED`.

### `@skill-evolution-engine`
Meta-agent. Diagnoses and fixes issues in existing skills — invoke when a skill produces incorrect output or is missing edge cases.

### `@skill-generator-agent`
Meta-agent. Creates new skill files and wires them into the correct agent. Invoke when a migration scenario needs a new capability not covered by existing skills.

---

## Skills

29 skills distributed across 9 domains. Each skill is a structured Markdown file with a description, usage pattern, references, and cross-platform scripts where needed.

| Domain | Skills |
|---|---|
| AWS Discovery | aws-inventory-scan · migration-assessment |
| Azure Architecture | architecture-design · architecture-diagramming · cost-analysis · cost-estimator |
| Workload Categories | containers-to-aca-aks · rds-to-azure-databases · networking-migration · eventing-and-messaging · step-functions-to-durable-functions · data-migration |
| IaC Transformation | iac-transformation · module-organization · parameter-management |
| Code Refactor | lambda-to-functions · sdk-migration |
| Deployment and Validation | smoke-testing · what-if-validation |
| Pipeline Builder | github-actions-oidc · multi-env-strategy · workflow-generation |
| Migration PM | orchestration · phase-delegation |
| Shared | aws-to-azure-mapping · azure-auth-patterns · azure-security-patterns · bicep-generation · task-tracking |

All skills with scripts ship dual implementations:
- **`scripts/<name>.sh`** — Bash (macOS / Linux / WSL)
- **`scripts/<name>.ps1`** — PowerShell (pwsh 7+ recommended; `powershell.exe` 5.1 supported)

Runtime detection order: Bash (preferred) → `pwsh` → `powershell.exe`.

---

## Testing & Quality

### Unit Tests

Tests live in [`tests/unit/`](tests/unit/). Every skill script has both a Pester and a bats test file.

| Framework | Files | Run locally |
|---|---|---|
| bats (Bash) | `*.bats` | `bash tests/unit/run-bats-tests.sh` |
| Pester (PowerShell) | `*.Tests.ps1` | `pwsh tests/unit/Run-PesterTests.ps1` |

### SkillSpector Security Scan

All skill Markdown files are scanned by [NVIDIA SkillSpector](https://github.com/nvidia/skillspector) on every PR to `dev`. The scan checks for prompt injection, jailbreaking patterns, and capability over-claiming. PRs are blocked if the score falls below the configured threshold.

### Waza Evaluations

LLM-in-the-loop evaluations run via [Waza](https://github.com/microsoft/waza). Configuration is in [`.waza.yaml`](.waza.yaml); task suites live in [`tests/evals/`](tests/evals/).

### Eval Metrics Scorecard (Targets + 1:1 Criteria)

- Canonical scorecard: [`tests/evals/cloud-avengers/scorecard.yaml`](tests/evals/cloud-avengers/scorecard.yaml)
- Reusable template: [`tests/evals/cloud-avengers/scorecard-template.yaml`](tests/evals/cloud-avengers/scorecard-template.yaml)
- CI validation: `tests/check-eval-scorecard.sh` enforces one-to-one mapping between eval `task_id`s and scorecard rows.
- Agent coverage is supported through `owner_type: agent` entries and `agent:<agent-name>` task tags.

### Per-Skill Eval Suites

- Each skill has its own eval suite at: `tests/evals/cloud-avengers/skills/<skill-name>/eval.yaml`
- Each skill has dedicated trigger tasks at `tests/evals/cloud-avengers/tasks/skills/<skill-name>/should-trigger.yaml` and `should-not-trigger.yaml`
- Run one skill suite:
  - `bash tests/evals/run-skill-eval.sh <skill-name> [model]`
- Run all skill suites:
  - `bash tests/evals/run-all-skill-evals.sh [model]`

---

## CI/CD (Repository Pipelines)

All PRs to `dev` must pass these checks before merging:

| Workflow | Trigger | What it does |
|---|---|---|
| `unit-tests.yml` | PR to `dev` | Runs bats + Pester unit tests across all skill scripts |
| `skill-security-scan.yml` | PR to `dev` | Runs SkillSpector scan; blocks on threshold failure |
| `skill-security-scan-upload.yml` | Push to `main` | Uploads SkillSpector results to GitHub Advanced Security |
| `eval.yml` | PR to `dev` | Runs Waza LLM mock evaluations |
| `catalogue-refresh.yml` | Schedule or manual | Refreshes the dated AWS resource-type snapshot and opens a PR when it changes |
| `agentz-sync.yml` | Push to `main` | Syncs the plugin to the agentz marketplace |
| `create-release-pr.yml` | PR merge to `dev` (title: `version: `) | Auto-creates a `release: vX.Y.Z` PR from `dev → main` |
| `create-release.yml` | Release PR merge to `main` | Creates git tag + GitHub Release with CHANGELOG notes |

---

## Release Process

Releases are **fully automated**. To cut a new version:

1. Bump `"version"` in [`.claude-plugin/plugin.json`](.claude-plugin/plugin.json) (semver `X.Y.Z`).
2. Add a `## [X.Y.Z] - YYYY-MM-DD` section to [`CHANGELOG.md`](CHANGELOG.md).
3. Open a PR to `dev` with the title prefix `version: ` (e.g. `version: bump to 1.1.0`).
4. When the PR merges, `create-release-pr.yml` auto-creates a `release: vX.Y.Z` PR to `main`.
5. Approve and merge the release PR — `create-release.yml` tags and publishes the GitHub Release automatically.

> **Never** push directly to `main`, create tags manually, or create GitHub Releases by hand.

See [`CONTRIBUTING.md`](CONTRIBUTING.md) for the full contribution guide.

---

## Branch Protection Setup

| Branch | Rules |
|---|---|
| `main` | Require PR · 1 required reviewer · All status checks must pass · No direct pushes |
| `dev` | Require PR · All status checks must pass (`unit-tests`, `skill-security-scan`, `eval`) |

Required secrets for CI:

| Secret | Used by | Purpose |
|---|---|---|
| `COPILOT_GITHUB_TOKEN` | `eval.yml` | Fine-grained PAT with "Copilot Requests" permission for Waza |
| `GH_TOKEN` | Release workflows | PAT for creating PRs and GitHub Releases |
| `AGENTZ_MARKETPLACE_TOKEN` | `agentz-sync.yml` | Fine-grained token with Contents and Pull requests write on the agentz marketplace repo |

---

## The Visualizer

[`visualizer/`](visualizer/) contains a live **Migration Dashboard** — a Vite-powered single-page app that shows the real-time status of any migration run.

- **Phase cards** with status badges (not started / in progress / completed)
- **Artifact file viewer** — opens any generated artifact (JSON, CSV, Markdown, Mermaid, YAML) in the browser
- **Mermaid diagram renderer** — renders AWS and Azure architecture diagrams side-by-side
- **30-second auto-refresh** — polls `outputs/migration-task-plan.md` so the dashboard stays live

```bash
cd visualizer
npm install
npm run dev        # opens at http://localhost:5173
npm run build      # build for static hosting
```

---

## Design Principles

**Read-only by default.** Discovery and lookups go through read-only MCP servers, and agents run only the shipped read-only validator scripts. Only `@azure-deployer` runs Azure-mutating commands, and only after recorded human approval.

**Managed Identity replaces IAM keys.** AWS IAM roles and access keys are replaced by Azure System-Assigned Managed Identity with fine-grained RBAC. No credentials in environment variables or code.

**Pre-signed URL pattern is preserved.** Clients upload/download directly to storage; the API generates short-lived SAS URLs. This maps cleanly from S3 pre-signed URLs to Azure Blob SAS tokens using user-delegation keys.

**Bicep is modular and AVM-aligned.** Generated templates use Azure Verified Modules where available, are subscription-scoped, and include environment-specific parameter files validated before deployment.

**Every resource is accounted for.** The service catalogue covers every AWS CloudFormation resource type, so discovered resources are either mapped or routed to a manual checklist.

**Dual-shell scripts everywhere.** Every skill script ships a `.sh` (Bash) and `.ps1` (PowerShell) implementation with identical output, so the plugin works on any developer machine.

---

## Technology Stack

### MCP Servers

| Server (key) | Used by | Purpose | Mode |
|---|---|---|---|
| AWS MCP Server (`aws-mcp`) | `@aws-discovery` | AWS resource enumeration | read-only IAM role (verified in Phase 1) |
| AWS Knowledge MCP (`aws-knowledge-mcp`) | `@aws-discovery`, `@azure-architect`, `@iac-transformation`, `@code-refactor` | AWS documentation lookups | docs only |
| Microsoft Learn MCP (`microsoft-learn`) | `@azure-architect`, `@iac-transformation`, `@code-refactor`, `@pipeline-builder-agent`, `@deployment-validation` | Azure docs and AVM references | docs only |
| Azure MCP (`azure-mcp`) | `@azure-architect`, `@iac-transformation` (Bicep schema, best practices, pricing), `@azure-deployer` (subscription and group lookups), `@deployment-validation` (resource and monitor reads) | Read-only Azure lookups | `--read-only` |
| Mermaid Chart (VS Code extension, not MCP) | `@azure-architect` | Diagram syntax validation (VS Code only) | local |

### Azure Runtime (generated output targets)
- **Azure Functions v4**: Python v2 decorator model on Flex Consumption; a GA Python version at least the Lambda runtime (default 3.12)
- **Azure Blob Storage** — Hot tier, Standard LRS (dev) / ZRS (prod), Managed Identity access
- **Azure API Management**: front door for migrated API Gateway APIs (Consumption for dev, StandardV2 for prod)
- **Azure Static Web Apps**: only when the source has a static site; Free tier, `index.html` required as entry point
- **Application Insights + Log Analytics** — structured logging, distributed traces
- **Azure Key Vault** — Standard tier, soft-delete + purge protection enabled

---

## Known Gotchas

These issues were encountered during the first migration run and are captured inside the relevant agent definitions so future runs avoid them automatically:

1. **Python version**: target a GA Azure Functions Python version that is at least the Lambda runtime; check the [supported languages page](https://learn.microsoft.com/azure/azure-functions/supported-languages) at generation time. Linux Consumption stops at 3.12, so newer versions use Flex Consumption. Create the local venv with the same version.
2. **Reserved environment variable** — `CONTAINER_NAME` is reserved by the Azure Functions host. Use `BLOB_CONTAINER_NAME` for Blob Storage container references.
3. **Static Web Apps entry point** — Azure Static Web Apps requires `index.html` as the default file. A standalone `app.html` is not served as the root without a `staticwebapp.config.json` routing rule.
4. **SAS token generation** — Use `get_user_delegation_key()` from `BlobServiceClient` (Managed Identity path) rather than storage account keys.
5. **API Gateway maps to API Management** by default, fronting the Function App. A Functions-HTTP-only design is allowed only as a documented exception in the design document.

---

## Requirements

**Tooling:**
- Copilot CLI, Claude Code, or VS Code with GitHub Copilot (agent mode enabled)
- GitHub Copilot subscription (for Copilot hosts)
- MCP servers: `aws-mcp` · `aws-knowledge-mcp` · `microsoft-learn` · `azure-mcp` (shipped in `.mcp.json` and `.vscode/mcp.json`); `uv` and Node.js LTS to run them
- Bash + `curl` + `jq`, or PowerShell 5.1+ (for skill scripts)

**Permissions:**
- **AWS (source):** IAM `ReadOnlyAccess` policy minimum
- **Azure (target):** `Contributor` + `User Access Administrator` on the target subscription (required for RBAC module in Bicep)
