# Final Completion Report

Print this after Phase 4 passes, then update `outputs/migration-task-plan.md` with final timestamps and overall status.

```markdown
## Migration Complete ✅

| Phase | Agent | Result | Completed At |
|---|---|---|---|
| 1 — Discovery | aws-discovery | ✅ Passed | <timestamp> |
| 2 — Architecture | azure-architect | ✅ Passed | <timestamp> |
| 3a — IaC Transformation | iac-transformation | ✅ Passed | <timestamp> |
| 3b — Code Refactor | code-refactor | ✅ Passed | <timestamp> |
| 3c — Pipeline Build | pipeline-builder-agent | ✅ Passed | <timestamp> |
| 3d — Deployment | azure-deployer | ✅ Passed | <timestamp> |
| 4 — Validation | deployment-validation | ✅ Passed | <timestamp> |

### Key Artifacts
- Task Plan: outputs/migration-task-plan.md
- Design Document: outputs/azure-architecture-output/design-document.md
- Cost Comparison (cost-estimator skill): outputs/azure-architecture-output/cost-comparison.md
- Azure Architecture Diagram: outputs/azure-architecture-output/architecture-diagram-azure.md
- Data Migration Plan: outputs/azure-architecture-output/data-migration-plan.md
- Bicep Templates: outputs/bicep-templates/
- Azure Functions: outputs/azure-functions/
- Frontend (if any): outputs/frontend/
- Generated GitHub Actions workflows: outputs/github-workflows/
- Deployment Log and Approval Record: outputs/deployment/
- Validation Report: outputs/validation-report.md
- Validation Evidence: outputs/deployment-validation/

### Phase Metrics (wall-clock)

| Phase | Agent | Duration | Tool Calls | Files Written |
|---|---|---|---|---|
| <one row per phase, 1 to 4 including 3d> | | | | |
| **Total wall-clock** | | **<Hh Mm Ss>** | **<sum>** | **<sum>** |

<token usage line from skills/phase-delegation/references/metrics-suffix.md>

### Next Steps
1. Review outputs/validation-report.md for warnings and any SKIPPED checks.
2. Copy outputs/github-workflows/ into your application repository's .github/workflows/ and configure the OIDC federated credentials.
3. Plan production cutover using outputs/azure-architecture-output/data-migration-plan.md.
```
