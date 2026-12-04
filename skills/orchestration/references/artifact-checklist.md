# Artifact Checklist Per Phase

A phase is not complete until every listed artifact exists, is non-empty, and meets the minimum assertion. Each phase writes only under its own root (see the Pipeline and Artifact Contract). The detailed per-phase checks live with each delegation prompt in `skills/phase-delegation/references/phase<id>-*.md`; this table is the orchestrator's summary.

| Phase | Writes (only) | Completion signal |
|---|---|---|
| 1 | `outputs/aws-migration-artifacts/` (`aws-inventory.json`, `dependency-graph.json`, `assessment-report.md`, `unmapped-resources.md`) | `skills/aws-inventory-scan/scripts/validate-inventory.sh` or `.ps1` exits 0 and the row is not `BLOCKED` |
| 2 | `outputs/azure-architecture-output/` (`design-document.md`, `service-mapping.md`, `cost-comparison.md`, `architecture-diagram-azure.md`, `data-migration-plan.md`) | `design-document.md` contains all 13 `## <n>.` headings (sections 1 to 13) of `skills/architecture-design/references/design-document-template.md` verbatim; `cost-comparison.md` comes from the cost-estimator skill |
| 3a | `outputs/bicep-templates/` (`main.<group>.bicep`, `parameters/<env>/<group>.bicepparam`, `bicepconfig.json`) | `skills/module-organization/scripts/validate-bicep.sh` or `.ps1` exits 0 for every group; no local `modules/*.bicep` |
| 3b | `outputs/azure-functions/` (and `outputs/frontend/` only when Phase 1 found a static site) | `function_app.py`, `requirements.txt`, `host.json` present; anonymous `GET /api/health` route present; `skills/sdk-migration/scripts/scan-aws-sdk.*` exits 0 |
| 3c | `outputs/github-workflows/` | At least one workflow file there that is newer than `design-document.md`; every Section 11.1 workflow present; actionlint-clean when available |
| 3d | `outputs/deployment/` (`deployment-log.md`, `approval-record.md`, `what-if/`, optional `data-migration-report.md`) | Approval recorded, `## What-if` reviewed, `## Deployment` ends with `Status: Succeeded`, health check HTTP 200 |
| 4 | `outputs/validation-report.md` (report) and `outputs/deployment-validation/` (raw smoke-test and security-script evidence) | First line of the report is exactly `## Status: PASSED` or `## Status: FAILED`; evidence folder is non-empty |

## Executable gates the orchestrator re-runs

The orchestrator has `execute` only for these read-only validators. Bash is preferred, then `pwsh`, then `powershell.exe`.

| Phase | Command |
|---|---|
| 1 | `bash skills/aws-inventory-scan/scripts/validate-inventory.sh outputs/aws-migration-artifacts/aws-inventory.json` |
| 3a | `bash skills/module-organization/scripts/validate-bicep.sh --bicep-root outputs/bicep-templates` (syntax-only: validates every `main.<group>.bicep`; never pass `--environment` from the orchestrator) |
| 3b | `bash skills/sdk-migration/scripts/scan-aws-sdk.sh outputs/azure-functions` |
| 4 loop | `python3 -m evals.run_evals` (only when the plugin's `evals/` package is present in the workspace) |

Use `skills/module-organization/scripts/validate-bicep.*` only; there is no other copy. A missing runtime or validator error is a phase blocker; never substitute a file-existence check. Never run Azure-mutating commands (`az deployment ... create`, `az role assignment create`, `azd up`, and similar); only `azure-deployer` does that, after approval.

## Content checks by reading files

- Phase 2 heading check: read the template and confirm `design-document.md` has every `## <n>.` heading (13 today; fail if any is missing) and every fixed `###` heading. Take the heading text from the template, not from memory.
- Phase 3c freshness: a workflow counts only if it is under `outputs/github-workflows/`; files in the repository's own `.github/workflows/` never satisfy the gate.
- Phase 4: read the first line of `outputs/validation-report.md` for the status and confirm `outputs/deployment-validation/` holds the evidence files the report cites.
