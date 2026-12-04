---
name: run-migration
description: "Orchestrate the AWS-to-Azure migration pipeline. Use to start a full run, resume from a specific phase, run a single phase in isolation, or check current status without running anything. Phases: discovery, architecture, parallel, deployment, validation."
argument-hint: "full | resume <phase> | phase <phase> | status"
agent: migration-project-manager
tools: ['read', 'edit', 'agent', 'search', 'todo', 'execute']
---

## Step 1: Collect Source and Target Details

Before doing anything else, ask the user for the following if they have not already been provided in the argument:

| Input | Description | Default |
|---|---|---|
| **AWS Account ID** | 12-digit AWS account number to migrate from | *(required, no default)* |
| **AWS Region** | Primary AWS region where resources are deployed | *(required, no default)* |
| **Azure Region** | Target Azure region (ARM location name) for every phase | *(required, no default)* |

If the user supplies all three values in their message, use them directly without asking. If any is missing, prompt for it before proceeding to Step 2.

Never infer a region from an example or silently choose one. Pass the confirmed AWS region as context; Phase 1 must still enumerate all enabled regions. The Azure subscription ID and target environment are collected before Phase 3d, also with no default.

---

## Step 2: Run the Pipeline

Run the AWS-to-Azure migration pipeline according to the argument provided, passing the confirmed **account ID**, **AWS region**, and **Azure region** to every worker agent invocation:

| Argument | Behaviour |
|---|---|
| *(none)* or `full` | Run all phases in order: Discovery → Architecture → IaC + Refactor + Pipeline (parallel) → Deployment (approval-gated) → Validation |
| `resume <phase>` | Skip completed phases and continue from `<phase>` through Validation. Valid phases: `discovery`, `architecture`, `parallel`, `deployment`, `validation` |
| `phase <phase>` | Run only the named phase in isolation; stop after it completes its artifact check |
| `status` | Read `outputs/migration-task-plan.md` and print a phase-by-phase status summary; do **not** invoke any worker agent |

Before invoking any worker agent, read `outputs/migration-task-plan.md` (if it exists) to understand the current state of the migration.

Nothing in Azure is changed without explicit human approval: the Deployment phase first shows a what-if summary and waits for approval, which is recorded in `outputs/deployment/approval-record.md`. Generated GitHub Actions workflows are written to `outputs/github-workflows/` for you to copy into your application repository.
