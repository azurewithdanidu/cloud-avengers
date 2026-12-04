# Resume-From-Phase Procedure

Follow this exact recovery workflow whenever a run starts with `resume <phase>` or `status`.

1. Read the latest `outputs/migration-task-plan.md`.
2. Identify the requested resume point or the first phase that is not `✅`.
3. Re-run artifact checks for every prerequisite phase (see [../references/artifact-checklist.md](../references/artifact-checklist.md)).
4. If a prerequisite row shows `✅` but the artifact check fails, immediately change that row to `❌`, add a blocker, and stop.
5. If a prerequisite row is stale (`⏳` or `🔄`) but all required artifacts exist and pass checks, repair the row to `✅` and write the recovery timestamp.
6. Mark the resumed phase `🔄` only after prerequisites pass.
7. Re-read the plan again before each write so concurrent updates are not lost.

## Resume `discovery`

- Allowed when no later phase has valid artifacts yet, or when Phase 1 artifacts are missing or invalid.
- Before running, confirm that later phases are either `⏳`, `🔄`, or already marked `❌` because of discovery issues.
- After success, reset downstream phases only if their artifacts are now inconsistent with the new discovery set.

## Resume `architecture`

- Require all Phase 1 artifacts to pass their gate, including `validate-inventory` exit 0 and a Phase 1 row that is not `BLOCKED`:
  - `outputs/aws-migration-artifacts/aws-inventory.json`
  - `outputs/aws-migration-artifacts/dependency-graph.json`
  - `outputs/aws-migration-artifacts/assessment-report.md`
  - `outputs/aws-migration-artifacts/unmapped-resources.md`
- If any fail, downgrade the run to `resume discovery` and record why.

## Resume `parallel`

- Require all Phase 2 artifacts to pass their gate:
  - `outputs/azure-architecture-output/design-document.md` (headings match the template)
  - `outputs/azure-architecture-output/service-mapping.md`
  - `outputs/azure-architecture-output/cost-comparison.md`
  - `outputs/azure-architecture-output/architecture-diagram-azure.md`
  - `outputs/azure-architecture-output/data-migration-plan.md`
- Inspect Phase 3a, 3b, and 3c individually:
  - if two or three streams are incomplete, launch all incomplete streams in parallel
  - if exactly one stream is incomplete, rerun only that stream
  - if any stream is `❌`, repair or re-delegate only the failing stream unless the architecture artifact changed

## Resume `deployment`

- Require 3a, 3b, and 3c to pass their gates (re-run the validators; do not trust the rows).
- Require the Azure subscription ID and target environment; ask the user if missing.
- An existing `outputs/deployment/approval-record.md` is reused only if environment, subscription, region, templates, and a fresh what-if all match it. Otherwise start Phase 3d at the what-if step and collect fresh approval.

## Resume `validation`

- Require Phase 3d `✅` and `outputs/deployment/deployment-log.md` ending with `Status: Succeeded`.
- If Phase 3d is missing or failed, do not run validation; route back to `resume deployment`.

Next: [Phase 3 parallel/serial decision](02-phase3-parallel-decision.md) or, if all of Phase 3 already passed, Phase 3d, then the [Phase 4 validation loop](03-phase4-validation-loop.md).
