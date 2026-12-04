---
name: orchestration
description: 'Run the seven-step AWS-to-Azure migration pipeline (1, 2, 3a, 3b, 3c in parallel, 3d approval-gated deployment, 4) with artifact gates, approval gates, and the MCP failure path. Use when: starting a migration, resuming from discovery, architecture, parallel, deployment, or validation, verifying a phase before advancing, collecting deployment approval, or escalating a failed or BLOCKED phase in outputs/migration-task-plan.md. DO NOT USE FOR: editing a phase row or task checkbox in outputs/migration-task-plan.md, such as marking a task done (use task-tracking).'
---

# Orchestration Skill

## Purpose

Coordinate the migration pipeline end to end, keep `outputs/migration-task-plan.md` authoritative, advance only when upstream artifacts pass their gates, and make sure nothing in Azure changes without a recorded human approval.

## When to Use

- At migration start, before any worker agent runs
- After any phase reports completion
- When resuming from `discovery`, `architecture`, `parallel`, `deployment`, or `validation`
- Before Phase 3d deploys and before any Phase 4 write or redeploy (approval gates)
- When a user asks for current status without running more work
- When any artifact check fails or a worker reports `BLOCKED`

## Inputs

| Input | Why it matters |
|---|---|
| AWS account ID, AWS region, Azure region | Required from the user; no defaults. Passed to every phase |
| Azure subscription ID, target environment | Required from the user before Phase 3d; no defaults |
| `outputs/migration-task-plan.md` | Durable source of truth for phase state, approvals, and blockers |
| Phase artifact roots | See [references/artifact-checklist.md](references/artifact-checklist.md) |

## Outputs

| Path | Expected state |
|---|---|
| `outputs/migration-task-plan.md` | Created at start from `skills/task-tracking/references/task-plan-template.md`, updated after every gate |
| `outputs/deployment/approval-record.md` | Written by the orchestrator after explicit user approval (see [references/approval-gates.md](references/approval-gates.md)) |

Worker artifacts and their roots are defined in [references/artifact-checklist.md](references/artifact-checklist.md). Generated GitHub Actions workflows go to `outputs/github-workflows/`, never to the plugin repository's own `.github/workflows/`.

## Process

### 1. Pre-flight

1. Collect AWS account ID, AWS region, and Azure region if missing. Never infer or default a region.
2. Read `outputs/migration-task-plan.md` if it exists; otherwise create it from `skills/task-tracking/references/task-plan-template.md` (the only template).
3. Confirm the run mode: `full`, `resume <discovery|architecture|parallel|deployment|validation>`, `phase <id>`, or `status`.
4. If the request is `status`, do not invoke workers; only read and summarize.

### 2. Standard execution order

```text
Phase 1 Discovery
    ↓
Phase 2 Architecture
    ↓
Phase 3a IaC  ─┐
Phase 3b Code ─┼─ parallel; workers never ask the user questions
Phase 3c CI/CD ┘
    ↓
Phase 3d Deployment: what-if → user approval → deploy (+ approved data migration)
    ↓
Phase 4 Validation (repair loop; redeploy needs fresh approval)
```

1. Do not advance until the current phase passes its gate in [references/artifact-checklist.md](references/artifact-checklist.md).
2. After Phase 2, enrich the Phase 3 and 3d task lists using the table in `skills/task-tracking/references/task-plan-template.md`.
3. Phase 3d is delegated twice (what-if, then deploy) as described in `skills/phase-delegation/references/phase3d-deployment.md`. Between the two, follow [references/approval-gates.md](references/approval-gates.md).
4. Data migration runs only inside Phase 3d, only when `data-migration-plan.md` lists stores, and only after approval that names them.
5. Frontend steps run only when Phase 1 found a static site; otherwise they are `SKIPPED`, not failed.

### 3. Tools

The orchestrator may use `execute` only for the read-only validators listed in [references/artifact-checklist.md](references/artifact-checklist.md). It never runs Azure-mutating commands.

### 4. Resume-from-phase procedure

See [steps/01-resume-from-phase.md](steps/01-resume-from-phase.md) for the per-phase resume rules (`resume discovery`, `resume architecture`, `resume parallel`, `resume deployment`, `resume validation`).

### 5. Artifact checklist per phase

See [references/artifact-checklist.md](references/artifact-checklist.md) for the required artifact and minimum-content assertion per phase. A phase is not complete until every listed artifact passes.

### 6. Decision tree: invoke Phase 3 in parallel or serial

See [steps/02-phase3-parallel-decision.md](steps/02-phase3-parallel-decision.md).

### 7. Phase 4 — Validation Repair Loop (MAX_VALIDATION_ITERATIONS = 3)

See [steps/03-phase4-validation-loop.md](steps/03-phase4-validation-loop.md) for the full self-healing loop, failure categorization table, and iteration mitigations.

### 8. Verification workflow after each phase

See [steps/04-verification-workflow.md](steps/04-verification-workflow.md).

### 9. Error escalation runbook and edge cases

See [references/error-escalation-runbook.md](references/error-escalation-runbook.md) for the severity table, blocker format, the MCP failure path (`BLOCKED` status), and known edge cases.

### 10. Final completion report

See [references/final-completion-report.md](references/final-completion-report.md).

---

## Rules

- **Never trust an agent success message without reading the artifacts.**
- **Never advance to a later phase while an earlier prerequisite is `❌`.**
- **Never overwrite another phase row or task list during a parallel run.**
- **Never skip the `design-document.md` read before coordinating Phase 3.**
- **Never mark a phase `✅` if the artifact exists but is empty, placeholder-only, or structurally incomplete.**
- **Always stop after recording a blocker when the runbook says to stop.**
- Never deploy, redeploy, migrate data, or allow Phase 4 writes without a matching approval record.

## Best Practices

- Keep the task plan open as the operational dashboard and re-read it before every update.
- Prefer the earliest valid resume point rather than patching downstream artifacts blindly.
- Treat Phase 2 as the contract for Phase 3; if the contract changes, verify all dependent work again.
- Write blocker messages that a different agent could act on without additional explanation.
- When fixing a failed phase, cite the exact artifact path and assertion that failed.

---

## References

### Microsoft / Azure Documentation

| Topic | Link |
|---|---|
| Azure Migrate overview | https://learn.microsoft.com/en-us/azure/migrate/migrate-services-overview |
| Cloud Adoption Framework — migrate | https://learn.microsoft.com/en-us/azure/cloud-adoption-framework/migrate/ |
| Cloud Adoption Framework — migration landing zone | https://learn.microsoft.com/en-us/azure/cloud-adoption-framework/migrate/azure-migration-guide/ |
| Azure DevOps migration guide | https://learn.microsoft.com/en-us/azure/devops/migrate/migration-overview |

### AWS Documentation

| Topic | Link |
|---|---|
| AWS Migration Hub | https://docs.aws.amazon.com/migrationhub/latest/ug/whatishub.html |
| AWS Migration Acceleration Program | https://aws.amazon.com/migration-acceleration-program/ |
| AWS 7 Rs migration strategies | https://docs.aws.amazon.com/prescriptive-guidance/latest/migration-retiring-applications/apg-gloss.html |

### Best Practices

- **Phase 3 parallelism is a throughput optimization, not a correctness shortcut** — prerequisite validation still happens before and after the parallel wave.
- **Artifacts beat memory** — the plan file and generated outputs are the source of truth, not prior agent replies.
- **Resume by evidence** — use the earliest invalid artifact, not the latest claimed status, to decide where to restart.
- **Block fast, unblock precisely** — each blocker should name the broken file, the failed assertion, and the next owner action.
