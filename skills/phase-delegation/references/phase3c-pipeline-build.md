# Phase 3c — Pipeline Build → `@pipeline-builder-agent`

**Copy-paste prompt**

```text
You are executing Phase 3c — Pipeline Build for the AWS-to-Azure migration factory.

Inputs:
- Azure Region (target): <AZURE_REGION>
- outputs/azure-architecture-output/design-document.md (read Section 11, CI/CD Spec, in full before writing any files)
- Shared task plan: outputs/migration-task-plan.md

Required outputs (write only under outputs/github-workflows/):
- every workflow listed in Section 11.1, written to outputs/github-workflows/<file>.yml
- at least one infrastructure deployment workflow
- outputs/github-workflows/README.md telling the user to copy the files into their application repository's .github/workflows/

Requirements:
1. Implement every workflow listed in Section 11.1. Never write to this repository's own .github/workflows/.
2. Use OIDC (azure/login with id-token: write), not long-lived Azure secrets. Role assignments are subscription-scope because deployments are subscription-scope.
3. Reference Bicep as outputs/bicep-templates/main.<group>.bicep with parameters/<env>/<group>.bicepparam, and read the region from the parameter files or <AZURE_REGION>; never hard-code a region.
4. Encode dev, staging, and prod promotion in the workflow design.
5. Run actionlint on every workflow when it is available and fix all findings.
6. You run in parallel with Phases 3a and 3b and must not ask the user questions. If Section 11 lacks deployment details, record the open question in outputs/github-workflows/README.md and as a blocker in the task plan, mark the phase failed, and stop instead of inventing workflow behavior.
7. MCP failure path: if the microsoft-learn MCP server is missing, unauthenticated, or throttled after retries, stop, set your Phase 3c row to BLOCKED, and record the server key and failing call under ## Blockers.
8. Update only your Phase 3c row and Phase 3c task list in outputs/migration-task-plan.md.
```

**Artifact acceptance checks**

| Path | Minimum assertion |
|---|---|
| `outputs/github-workflows/` | Contains at least one `.yml` or `.yaml` file written during this run (modified after `design-document.md`) |
| every workflow listed in design-document Section 11.1 | Exists under `outputs/github-workflows/`, non-empty, has an `on:` block and `id-token: write` |
| one workflow with `infra` or `deploy` in the file name | Contains `azure/login` and an `az deployment sub` step |
| every workflow | actionlint-clean when actionlint is available |
