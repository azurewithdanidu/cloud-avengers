## Status: PASSED | FAILED

# Azure Migration Validation Report

<!-- Template: copy to `outputs/validation-report.md`. The first line of the file must be exactly `## Status: PASSED` or `## Status: FAILED` (pick one). Any failed critical check means FAILED. Skipped checks are never counted as passed. Remove this comment. -->

**Date:** YYYY-MM-DD
**Environment:** dev | staging | prod
**Azure subscription / region:** <subscription-id> / <azure-region>
**Deployment log:** outputs/deployment/deployment-log.md (Status: Succeeded)
**Validated by:** deployment-validation agent

## Summary

| Category | Critical | Result | Notes |
|---|---|---|---|
| Pre-deploy drift (what-if) | yes | PASS / FAIL | |
| Resources | yes | PASS / FAIL | |
| Smoke tests | yes | PASS / FAIL | |
| Security | yes | PASS / FAIL | |
| Monitoring | yes | PASS / FAIL | |
| Performance | no | INFO | |
| Cost | no | INFO | |

## Pre-deploy Drift

| Group | Create | Modify | Delete | Verdict |
|---|---|---|---|---|
| compute | 0 | 0 | 0 | PASS |

## Resources

| Resource group (from deployment log) | Resource | Type | provisioningState |
|---|---|---|---|
| rg-<workload>-compute-<env>-<regionAbbr> | func-<workload>-<env> | Microsoft.Web/sites | Succeeded |

## Smoke Tests

| Check | Result | Details |
|---|---|---|
| Function GET /api/health | PASS / FAIL | HTTP 200 {"status":"ok"} |
| APIM gateway /api/health | PASS / FAIL / N/A | HTTP 200 |
| Static Web App root | PASS / FAIL / N/A | HTTP 200 |
| Managed identity | PASS / FAIL | principalId present |
| Key Vault secret read | PASS / FAIL | |
| End-to-end data test (<store>) | PASS / FAIL / SKIPPED | SKIPPED when not in the approved Phase 4 data-test scope |

## Security

| Resource group | FAIL rows | WARN rows | Notes |
|---|---|---|---|
| rg-<workload>-data-<env>-<regionAbbr> | 0 | 1 | |

## Monitoring

| Check | Result | Notes |
|---|---|---|
| Application Insights receives requests | PASS / FAIL | |
| Log Analytics ingestion | PASS / FAIL | |

## Performance (informational)

| Endpoint | p50 (ms) | p95 (ms) | AWS baseline | Notes |
|---|---|---|---|---|
| /api/health | | | No baseline, informational | |

## Cost (informational)

| Service | Deployed SKU | SKU in cost-comparison.md | Match |
|---|---|---|---|
| Azure Functions | Flex Consumption | Flex Consumption | yes |

Actual spend is checked after go-live, not in Phase 4.

## Issues and Remediation

| Severity | Issue | Resource | Remediation | Owner (phase/agent) |
|---|---|---|---|---|
| Critical | | | | |
