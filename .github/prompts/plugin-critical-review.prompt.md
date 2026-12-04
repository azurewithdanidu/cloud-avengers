---
description: "Critically audits the plugin's agents, skills, and MCP wiring, maps AWS service coverage, and proposes or applies fixes"
argument-hint: "[focus={all|structure|context|mcp|coverage}] [mode={report|apply}] [services=...]"
---

# Plugin Critical Review

Perform an evidence-based critical review of the Cloud Avengers migration plugin and produce concrete fixes. The review targets four areas: plugin structure, context engineering, MCP server support, and AWS service coverage. The long-term goal is a plugin that can discover, map, transform, deploy, and validate every AWS resource type, or explicitly route each one to a documented manual path.

Treat [AGENTS.md](../../AGENTS.md) and [CONTRIBUTING.md](../../CONTRIBUTING.md) as the canonical sources for repository conventions. Treat [.claude-plugin/plugin.json](../../.claude-plugin/plugin.json) as the canonical source for the plugin name, version, and advertised capabilities.

## Inputs

* ${input:focus:all}: (Optional, defaults to `all`) Review area to run: `all`, `structure`, `context`, `mcp`, or `coverage`.
* ${input:mode:report}: (Optional, defaults to `report`) `report` writes findings with diff-ready fixes and changes nothing else. `apply` also implements P0 and P1 fixes after user approval.
* ${input:services}: (Optional) Comma-separated AWS services to add to the deep coverage analysis (for example, `ECS,RDS,Step Functions`).

## Review Scope

In scope:

* [.claude-plugin/plugin.json](../../.claude-plugin/plugin.json), [README.md](../../README.md), [AGENTS.md](../../AGENTS.md), [CONTRIBUTING.md](../../CONTRIBUTING.md), and [CHANGELOG.md](../../CHANGELOG.md).
* Every file under [agents/](../../agents/), [skills/](../../skills/), and [commands/](../../commands/).
* [.github/prompts/](./), [.github/workflows/](../workflows/), [tests/](../../tests/), and [evals/](../../evals/) as they relate to plugin behavior and quality gates.

Out of scope: [visualizer/](../../visualizer/), generated content under `outputs/`, `source-app/`, and this prompt file.

## Output Artifacts

Write review output under `.copilot-tracking/reviews/{{YYYY-MM-DD}}/plugin-critical-review/`. These are working files; do not commit them. Create only the artifacts that apply to the selected focus and mode:

| Artifact | Created when |
|---|---|
| *findings.md* holding the inventory and every finding, grouped by area and sorted by severity | Always |
| *remediation-roadmap.md* holding the prioritized fix plan from Step 6 | Always |
| *mcp-support-matrix.md* holding the server matrix from Step 4 | focus is `all` or `mcp` |
| *aws-service-coverage-matrix.md* holding the coverage matrix from Step 5 | focus is `all` or `coverage` |
| *apply-log.md* recording each applied change and its validation result | mode is `apply` |

### Finding Format

Record each finding with these fields:

```markdown
### {{S|C|M|V}}-{{NN}}: {{Short title}}

* Area: structure | context | mcp | coverage
* Severity: P0 | P1 | P2 | P3
* Evidence: {{workspace-relative path}}:{{line}} with a short quote or observation
* Impact: {{what goes wrong for a user or maintainer}}
* Fix: {{exact change, as a unified diff or a new-file specification}}
* Validation: {{command or check proving the fix works}}
* Effort: S | M | L
```

Severity definitions:

* P0 blocks a correct migration run or risks an unsafe mutation (for example, a broken phase handoff or a write action in a read-only phase).
* P1 produces wrong, conflicting, or misleading output (for example, contradictory defaults or two skills writing the same file differently).
* P2 degrades quality, maintainability, or test coverage.
* P3 is polish.

Prefix finding IDs by area: `S-` structure, `C-` context, `M-` MCP, and `V-` coverage. Cite evidence for every finding. Discard any suspicion that cannot be tied to a file and line or to an authoritative external source.

## Required Steps

Steps 1, 6, and 8 always run, and Step 7 runs only in `apply` mode. The focus input selects the analysis steps: `structure` runs Step 2, `context` runs Step 3, `mcp` runs Step 4, `coverage` runs Step 5, and `all` runs Steps 2 through 5.

Steps 2 through 5 are independent. When the `task` or `runSubagent` tool is available and focus is `all`, run them as parallel subagents. Give each subagent the inventory from Step 1, the full text of its step, the Finding Format with severity definitions and its ID prefix, a partial findings path such as `findings-structure.md`, and its matrix path when the step produces one. Require each subagent to return the paths it wrote, finding counts by severity, and any clarifying questions. Answer clarifying questions from repository evidence and rerun the subagent, or carry unanswerable ones into the Step 8 open questions. Merge the partials into *findings.md* and delete them.

### Step 1: Build the Plugin Inventory

1. Read [AGENTS.md](../../AGENTS.md), [README.md](../../README.md), [CONTRIBUTING.md](../../CONTRIBUTING.md), and [.claude-plugin/plugin.json](../../.claude-plugin/plugin.json).
2. List every agent, skill directory, skill sub-folder (`scripts/`, `references/`, `steps/`), command, prompt, workflow, unit test, and eval suite.
3. For each agent, record its frontmatter (`name`, `description`, `tools`), its Skills table entries, its declared inputs and output paths (write `none declared` when absent), and its approximate token size (characters divided by four).
4. For each skill, record its frontmatter, approximate token size, referenced files, scripts, and the agents that reference it.
5. Save the inventory as tables at the top of *findings.md* so later steps reuse it instead of rereading files.

### Step 2: Analyze Structure

Check each item and record a finding for every violation:

* Each directory under [skills/](../../skills/) contains a `SKILL.md` whose `name:` matches the directory name and whose `description:` states both what the skill does and when to use it.
* Each agent file has `name:`, `description:`, and `tools:` frontmatter, and each agent listed in AGENTS.md exists on disk (and the reverse).
* Each skill is referenced by at least one agent Skills table, and each Skills table entry resolves to an existing skill. Flag orphans in both directions.
* Agent, skill, and command counts agree across plugin.json, README.md, and AGENTS.md, and every folder or workflow those documents name exists.
* Repository metadata agrees: the `homepage` and `repository` values in plugin.json, the install commands in README.md and AGENTS.md, and the actual git remote.
* Every skill script has both a `.sh` and a `.ps1` implementation, both are documented in the owning `SKILL.md`, and both have unit tests under [tests/unit/](../../tests/unit/). Flag scripts duplicated across skills.
* Files referenced from agents and skills (`references/`, `steps/`, `scripts/`, output paths) exist and use consistent relative paths.
* Content duplicated across files, such as [commands/run-migration.md](../../commands/run-migration.md) and [.github/prompts/run-migration.prompt.md](./run-migration.prompt.md), stays in sync. Report each divergent line.
* Skills follow progressive disclosure: a lean `SKILL.md` with detail pushed to `references/`. Flag any agent file or `SKILL.md` entry file above roughly 5000 tokens; do not count `references/` content.
* Skill and agent responsibilities do not overlap. Flag pairs that produce the same artifact or cover the same task (for example, cost-analysis versus cost-estimator, or bicep-generation versus module-organization) and recommend a merge, split, or clarified trigger description. Flag agents whose descriptions or outputs claim another agent's phase.
* CI workflows, Waza evals, and SkillSpector scans cover every shipped skill, agent, and command.

### Step 3: Analyze Context Engineering

Evaluate how well each agent and skill gives the model the right context at the right time:

* Trace the phase handoff contract in [agents/migration-project-manager.agent.md](../../agents/migration-project-manager.agent.md). For each phase, confirm that every artifact a downstream agent reads is produced by an upstream agent with the same path, file name, and schema. Report breaks as P0.
* Confirm each agent states its inputs, outputs, completion criteria, and stop conditions, and that it asks the user instead of guessing when inputs are missing.
* Flag conflicting defaults, regions, naming rules, approval gates, and output paths across agents, skills, the run-migration command and prompt, README.md, and AGENTS.md.
* Flag hard-coded values that should be inputs (account IDs, regions, subscription names, resource prefixes, runtime versions).
* Flag context bloat: large inline tables or catalogues that belong in `references/`, boilerplate repeated across agents, and instructions loaded in phases that never use them.
* Flag missing domain context. At minimum, check whether the relevant agent or skill covers: IAM policy to Azure RBAC semantics, AWS and Azure service quotas and limits, regional service availability, eventual consistency and retry behavior, VPC to VNet networking differences, secrets and key management, data residency, and data migration with cutover and rollback.
* Check skill `description:` fields for trigger accuracy using the Waza trigger evals under [tests/evals/](../../tests/evals/). Flag skills without trigger evals or without should-not-trigger cases, and flag description pairs whose wording would let a model pick the wrong skill for a pipeline task.
* Score each agent pass or fail against six prompt design principles: clarity (followable without guessing intent), consistency (similar inputs yield similar results), alignment (matches repository conventions), coherence (no conflicting instructions), calibration (neither vague nor over-specified), and correctness (asks the user when progression is unclear). For each failure, quote the weakest instruction and put the rewrite in the Fix field.

### Step 4: Analyze MCP Server Support

1. Extract every tool namespace from agent `tools:` frontmatter and every MCP tool referenced in agent or skill bodies.
2. Classify each namespace as an MCP server, a VS Code extension tool (for example, `mermaidchart.vscode-mermaid-chart/*` or `ms-python.python/*`), or a built-in tool. Evaluate only MCP servers and extension tools in the steps that follow.
3. Resolve each namespace to a concrete server by matching the tool names used in agent bodies against the servers documented in README.md (AWS Cloud Control API, AWS Knowledge, Microsoft Learn, Azure, and Mermaid Chart). When a namespace is a gateway or alias (for example, `mcp_docker/*`), record which servers it must proxy for the agent to work. Record a finding whenever the mapping cannot be determined from repository files.
4. Search the repository for shipped MCP configuration (for example, `.mcp.json`, `.vscode/mcp.json`, or an `mcpServers` entry in plugin.json).
5. Build *mcp-support-matrix.md* with one row per server and these columns: server, purpose, agents using it, namespace used per agent, shipped configuration (yes or no), documented install steps per host (Copilot CLI, Claude Code, VS Code), auth method, read-only enforcement, documented failure path, and gaps. Take host and auth facts from repository documentation first; when the repository is silent, cite the server's official documentation or mark the cell `undocumented`.
6. Record findings for:
   * Inconsistent namespaces for the same server across agents.
   * Servers that agents depend on but that the plugin neither configures nor documents installing per host.
   * Agents whose `tools:` list omits a server their instructions require, or grants broader access than the phase needs (for example, mutation-capable tools in the read-only discovery phase).
   * Phases without a defined failure path when a server is missing, unauthenticated, or throttled.
   * Services in the aws-inventory-scan catalogue that the [Cloud Control API](https://docs.aws.amazon.com/cloudcontrolapi/latest/userguide/supported-resources.html) cannot list, and the alternative discovery source each one needs. When Step 5 also runs, Step 6 reconciles these findings with the matrix.
7. Propose a fix for each gap, including a shipped MCP configuration file per supported host when one is missing.

### Step 5: Analyze AWS Service Coverage

The target is coverage of every AWS service, with each one either automated or explicitly routed to a documented manual path. Nothing may fall through silently. Scoring every service at every stage by hand is not feasible in one run, so use two tiers.

Tier B coverage scores:

* `Full` means the owning skill gives a specific procedure for the service and a service-specific script, validator, test, or eval checks the result. Generic schema validation counts as `Partial`.
* `Partial` means the owning skill gives service-specific guidance but nothing checks the result.
* `Mapping only` means the service appears only in a table or list with no procedure.
* `None` means the service is absent from the owning skill.

#### Tier A: Catalogue-wide screening

1. Build the AWS service universe. Prefer the AWS Knowledge MCP server; otherwise use `aws cloudformation list-types --visibility PUBLIC --type RESOURCE --filters Category=AWS_TYPES` when the AWS CLI is configured (record the region queried), or the official [AWS resource and property types reference](https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/aws-template-resource-type-ref.html). Derive services from the `AWS::<Service>::<Resource>` prefixes, and record each service's resource-type count and whether the [Cloud Control API](https://docs.aws.amazon.com/cloudcontrolapi/latest/userguide/supported-resources.html) supports listing it.
2. Assign each service to one category: compute, containers, serverless, storage, databases, analytics, streaming and messaging, integration and orchestration, networking and content delivery, identity and security, management and governance, developer tools and CI/CD, machine learning and AI, IoT, media, end-user computing, or migration and transfer.
3. Screen only the Discover and Map stages for every service by searching the owning skills (aws-inventory-scan and aws-to-azure-mapping, including their `references/`) for the service name and its resource-type prefix. Score each cell `Mentioned` or `None`, use a script for the search when practical, and record the search method in the matrix header.

#### Tier B: Deep scoring

1. Select the deep-scoring set: every concrete AWS service named in the README Supported Workloads tiers (workload classes, runtimes, and IaC formats are covered elsewhere), every service in `${input:services}`, and this baseline set of commonly deployed services:
   * Compute: EC2, Auto Scaling, Elastic Beanstalk, Batch, Lightsail.
   * Containers: ECS, EKS, ECR, App Runner.
   * Databases: RDS, Aurora, ElastiCache, DocumentDB, Redshift.
   * Networking: VPC, Elastic Load Balancing, Route 53, CloudFront, Transit Gateway.
   * Integration and security: Step Functions, EventBridge, SQS, SNS, Kinesis, IAM, Secrets Manager, KMS, Cognito.
2. Determine the Azure equivalent for each service using the Microsoft Learn MCP server or the official [AWS to Azure services comparison](https://learn.microsoft.com/azure/architecture/aws-professional/services). Mark services with no direct equivalent and name the closest pattern.
3. Score stage by stage: read each stage's owning skills once and score every deep-scoring service in that pass. When Step 5 runs in the parent session (focus is `coverage`) and the `task` or `runSubagent` tool is available, stages can run as parallel subagents; give each the deep-scoring set, the Tier B scores, its stage row from the table below, and a partial path such as `coverage-stage-iac.md`, and require it to return that path and any clarifying questions. When Step 5 is itself a subagent, score stages sequentially. When context runs short, mark the remaining stages `Not scored` and list them as an open question rather than guessing.

   | Stage | Owning skills to inspect |
   |---|---|
   | Discover | aws-inventory-scan (catalogue, key-attributes, output-schemas, validator) |
   | Assess | migration-assessment |
   | Map | aws-to-azure-mapping |
   | Design | architecture-design, architecture-diagramming |
   | Cost | cost-analysis, cost-estimator |
   | IaC | bicep-generation, module-organization, parameter-management |
   | Code | lambda-to-functions, sdk-migration |
   | Security and identity | azure-auth-patterns, azure-security-patterns |
   | Pipeline | workflow-generation, github-actions-oidc, multi-env-strategy |
   | Deploy and validate | what-if-validation, smoke-testing |
   | Data migration | none today; score `None` and record the gap once |

#### Coverage outputs and recommendations

1. Write *aws-service-coverage-matrix.md* with one row per service. Include the category, resource-type count, Cloud Control support, tier, Azure equivalent (Tier B only), and one column per stage, leaving stages outside Discover and Map blank for Tier A rows. Follow it with per-category totals reported separately for Tier A and Tier B, and the list of services scored `None` at Discover or Map.
2. Evaluate breadth beyond AWS services: IaC input formats (CloudFormation, SAM, CDK, Terraform, Serverless Framework, console-created resources), Lambda runtimes (Python, Node.js, Java, .NET, Go, Ruby, custom), multi-region, and multi-account AWS Organizations. Record each unsupported dimension as a finding.
3. Compare the matrix with the tiers in the README Supported Workloads section. Flag any claim the matrix does not support and any supported capability the README omits.
4. Recommend a scalable coverage architecture rather than one skill per service. Evaluate each option below and state whether to adopt it and why:
   * A machine-readable service catalogue (for example, `skills/aws-to-azure-mapping/references/service-catalogue.yaml`) keyed by CloudFormation resource type, listing the Azure target, Azure Verified Module, migration pattern, data-migration approach, and coverage tier. Discovery, mapping, IaC, and validation skills read the same file.
   * A generic fallback path so any unrecognized resource type is inventoried, flagged in the assessment, and routed to a manual-migration checklist rather than dropped.
   * Category-level migration skills (for example, containers-to-aca-aks, rds-to-azure-databases, data-migration, networking-migration, step-functions-to-durable-functions, eventing-and-messaging) with clear trigger descriptions and owning agents.
   * Catalogue completeness tests that fail CI when a resource type in the official AWS list lacks a catalogue entry.

### Step 6: Prioritize and Build the Remediation Roadmap

1. Deduplicate findings across areas, reconcile MCP discovery-source findings with the coverage matrix, and assign final severities using the Finding Format definitions.
2. Group fixes into waves by severity in *remediation-roadmap.md*:
   * Wave 0 holds all P0 findings from every area.
   * Wave 1 holds all P1 findings from every area.
   * Wave 2 introduces the coverage architecture from Step 5. When Step 5 did not run, list Wave 2 as pending a `coverage` review.
   * Wave 3 holds P2 and P3 findings plus category-by-category coverage expansion. Order categories by the number of Tier B services scored `None`, then by Tier A resource-type count, and record that rationale in the roadmap.
3. For each wave, list the findings it closes, the files created or changed, the agents and skills affected, required updates to README.md, AGENTS.md, CHANGELOG.md, and plugin.json descriptions, the tests and evals to add, and the exit criteria.

### Step 7: Apply Fixes

Run this step only when `${input:mode}` is `apply`.

1. Present the Wave 0 and Wave 1 fix list to the user and wait for approval. Apply only the approved findings. Ask again before starting any later wave, before deleting or renaming any agent or skill, and before any change that alters the user-facing `/run-migration` contract.
2. Implement approved fixes in severity order, following [AGENTS.md](../../AGENTS.md) contribution conventions: add new skills as `skills/<name>/SKILL.md`, register them in the owning agent's Skills table, ship both `.sh` and `.ps1` script variants, and keep README, AGENTS, and plugin.json counts consistent.
3. Add entries under a `## [Unreleased]` section of [CHANGELOG.md](../../CHANGELOG.md) using the Added, Changed, and Fixed subsections described in [CONTRIBUTING.md](../../CONTRIBUTING.md), creating the section when absent. Do not bump the version in plugin.json, create tags, or create releases; releases are automated.
4. After each change, run the narrowest relevant validation, such as `bats tests/unit/<name>.bats`, `pwsh tests/unit/Run-PesterTests.ps1`, or `bats tests/unit/plugin-structure.bats`. When a test runner is not installed, record the validation as not run with the reason instead of reporting it as passed.
5. Record each change, command, and result in *apply-log.md*. Revert any change whose validation fails and cannot be fixed, and mark the finding as blocked with the reason.

### Step 8: Report to the User

Respond with:

* Links to each output artifact that was created.
* Finding counts by area and severity.
* The ten highest-impact findings, each with its one-line fix.
* When Step 5 ran, the coverage headline reported separately per tier: Tier A counts of `Mentioned` and `None` at Discover and Map, and Tier B counts of `Full`, `Partial`, `Mapping only`, `None`, and `Not scored` per stage.
* In `apply` mode, the fixes applied, validation results, and blocked items.
* A warning when `git check-ignore .copilot-tracking/` reports the output folder is not ignored.
* Open questions that need a maintainer decision, placed last.

---

Proceed with the review following the Required Steps.
