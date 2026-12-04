# Phase 4 — Validation Repair Loop (MAX_VALIDATION_ITERATIONS = 3)

Requires: Phase 3d passed (`outputs/deployment/deployment-log.md` ends with `Status: Succeeded`; see [../references/artifact-checklist.md](../references/artifact-checklist.md)).

Phase 4 is read-only by default. Data-changing smoke tests run only for data stores listed in the Phase 4 write scope of `outputs/deployment/approval-record.md`; otherwise they are SKIPPED. Every redeploy needs fresh approval ([../references/approval-gates.md](../references/approval-gates.md)).

Phase 4 is a self-healing loop — never mark ❌ on the first failure without attempting repair.

## Failure Categorization Table

Every failing check from `outputs/validation-report.md` is assigned one category:

| Category | Signal | Auto-fixable? |
|---|---|---|
| A — Bicep/IaC | Wrong property, missing resource, security config not applied, wrong SKU | Yes — @iac-transformation |
| B — Skill/Agent | Failure pre-deploy evals should have caught (eval gap), or agent produced insecure config | Yes — @skill-evolution-engine + new eval check |
| C — Environment | Quota, region capacity, Azure Policy, PE approval pending, RBAC propagation | No — human intervention |

A failure can be both A and B. Fix the Bicep (A) AND update the skill and add an eval check (B).

## Loop Procedure (for each iteration V = 1…3)

**Step 4.V.1** — Invoke @deployment-validation with the Phase 4 prompt from `skills/phase-delegation/references/phase4-validation.md`, including the approved-scope block.

**Step 4.V.2** — Read the first line of `outputs/validation-report.md`.
- `## Status: PASSED` → ✅ done.
- `## Status: FAILED` → categorize all failures per the table above.
- Anything else → the report fails the gate; re-delegate once with the first-line requirement.

**Step 4.V.3** — If any Category C failure: mark Phase 4 ❌ `"Human intervention required"`, stop.

**Step 4.V.4** — Apply fixes (Category B first, then A):

Category B → @skill-evolution-engine, two steps (it never edits without approval):

1. Request a proposal:
   ```
   Propose a fix for the skill/agent that caused or failed to catch: <failures>
   Include a new eval check for evals/checks/, a fixture for evals/fixtures/, and an entry for evals/evals-dataset.json.
   Return a proposal id and the full diff. Do not edit any file.
   ```
2. Show the proposal id and diff to the user and ask for explicit approval.
   - Approved: re-invoke with `APPROVED: <proposal-id>` so it applies exactly that diff. Append `- <UTC-ISO-8601> skill-evolution proposal <proposal-id> approved by user` under `## Approvals` in `outputs/migration-task-plan.md`.
   - Declined or no answer: append `- <UTC-ISO-8601> skill-evolution proposal <proposal-id> declined by user` under `## Approvals`, do not apply it, and continue with the Category A fixes. If the failure can only be fixed by the declined change, mark Phase 4 `BLOCKED` with "Skill fix declined" and stop.

Category A → @iac-transformation:
```
Fix Bicep for: <failures>. Targeted fixes only. Write to outputs/bicep-templates/
```

**Step 4.V.5** — EVAL GATE (blocks re-deploy):

Run: `python3 -m evals.run_evals --report evals/evals-report.json`

- ≥ 90% → proceed to re-deploy.
- < 90% → fix the failing checks, re-run evals once more. If still < 90% → mark ❌, stop.

**Step 4.V.6** — Re-deploy: re-run validate-bicep, then Phase 3d at the what-if step. Present the changed files and the new what-if to the user and obtain fresh approval (a new `## Approval <n>` section). Without approval, mark Phase 4 `BLOCKED` with "Awaiting re-deploy approval" and stop. After Phase 3d exits ✅: increment V (the counter continues), return to Step 4.V.1.

**Step 4.V.7** — MAX_ITERATIONS reached: mark ❌, write full report to `outputs/migration-task-plan.md`, stop.

## Mitigation 1 — Fixture verification after eval code generation

When an approved @skill-evolution-engine proposal adds a new eval check (Python code), the PM MUST immediately run:

```bash
python3 -m evals.run_evals --fixture
```

If fixture self-test exits non-zero (exit code 2), the new check is buggy. Request a new @skill-evolution-engine proposal for the check and repeat the approval step above before proceeding.

**NEVER trust an LLM-generated eval check without running `--fixture`.**

## Mitigation 2 — Category C misclassification guard

If the **same failure message** appears in two consecutive validation iterations unchanged, reclassify it as Category C regardless of initial classification. Add to Blockers:

```
Same failure persisted across 2 iterations — likely environment issue requiring human intervention.
```

Stop the Phase 4 loop immediately.

## Mitigation 3 — Combined iteration counter

Write the combined Phase 3+4 total iteration count explicitly to `outputs/migration-task-plan.md` as a running number (not reconstructed from any log file).

Format in task plan:
```
Total deploy attempts (Phase 3+4): N
```

Update this after every Phase 3 iteration AND every Phase 4 re-deploy. Use this number for `MAX_ITERATIONS` checks, not a reconstructed count from a log.

Next: [Post-phase verification workflow](04-verification-workflow.md) still applies to every Phase 4 iteration.
