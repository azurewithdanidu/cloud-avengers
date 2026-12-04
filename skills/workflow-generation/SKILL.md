---
name: workflow-generation
description: 'Generate production-ready GitHub Actions YAML into outputs/github-workflows/ for subscription-scope Bicep group deployments, Azure Functions, and Static Web Apps, with what-if, per-group deployment order, health check, and rollback. Use when: running Phase 3c, implementing the workflows listed in design-document Section 11.1, or fixing a generated deployment workflow.'
---


# Workflow Generation Skill

## Purpose

Produce working, secure, idempotent GitHub Actions workflow files that deploy Azure infrastructure and application code across dev/staging/prod environments.

## When to Use

When implementing the workflows specified in `design-document.md` Section 11.

## Inputs

| Path | Why it matters |
|---|---|
| `outputs/azure-architecture-output/design-document.md` | Section 11.1 lists workflows to create; 11.2 defines OIDC config; 11.3 defines per-workflow job/step specs |
| `outputs/bicep-templates/` | IaC artifacts the deploy workflow must reference |
| `outputs/azure-functions/` | Application code the functions deploy workflow must publish |
## Process

1. Read Section 11.1 for the list of workflow files to create and Section 11.3 for the per-workflow job and step specification.
2. Read the target Azure region from the orchestrator input (`Azure Region (target)`); workflows use the GitHub variable `AZURE_LOCATION`, never a literal region.
3. Read the Python version from design-document Section 6 (rule in `skills/lambda-to-functions/SKILL.md`; default 3.12).
4. Apply the patterns below for each workflow type and pin all action versions.
5. Write all files under `outputs/github-workflows/` and write `outputs/github-workflows/README.md` telling users to copy the files into their application repository's `.github/workflows/`, with the required secrets, variables, and open questions. Never write to this plugin repository's `.github/workflows/`.
6. Run `actionlint outputs/github-workflows/*.yml` when actionlint is installed and fix every finding.

Workflow-level `env:` holds the folder paths (`IAC_DIR`, `FUNCTIONS_DIR`, `FRONTEND_DIR`) so users can relocate them after copying; update the `paths:` filters to match.

**IaC deployment workflow pattern:** there is no single `main.bicep`. Deploy every grouped orchestrator file `main.<group>.bicep` (networking, security, data, monitoring, messaging, compute, or whichever groups exist) in dependency order, one subscription-scope deployment per group with `parameters/<env>/<group>.bicepparam`. Each group creates its own resource group (`rg-<workload>-<group>-<env>-<regionAbbr>`). Deployment names are stable (`<group>-<env>`) so later workflows can read outputs.

```yaml
name: Deploy Infrastructure

on:
  push:
    branches: [main]
    paths: ['outputs/bicep-templates/**']
  workflow_dispatch:
    inputs:
      environment:
        description: Target environment
        required: true
        default: dev
        type: choice
        options: [dev, staging, prod]

permissions:
  id-token: write
  contents: read

env:
  IAC_DIR: outputs/bicep-templates

concurrency:
  group: deploy-infra-${{ inputs.environment || 'staging' }}
  cancel-in-progress: false

jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: ${{ inputs.environment || 'staging' }}
    env:
      ENVIRONMENT: ${{ inputs.environment || 'staging' }}
    steps:
      - uses: actions/checkout@v4

      - name: Azure Login (OIDC)
        uses: azure/login@v2
        with:
          client-id: ${{ secrets.AZURE_CLIENT_ID }}
          tenant-id: ${{ secrets.AZURE_TENANT_ID }}
          subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}

      - name: Build every group file
        run: |
          for f in "$IAC_DIR"/main.*.bicep; do
            az bicep build --file "$f"
          done

      - name: What-if and deploy every group, in dependency order
        id: deploy
        env:
          AZURE_LOCATION: ${{ vars.AZURE_LOCATION }}
        run: |
          set -euo pipefail
          for GROUP in networking security data monitoring messaging compute; do
            MAIN_BICEP="$IAC_DIR/main.${GROUP}.bicep"
            PARAM_FILE="$IAC_DIR/parameters/${ENVIRONMENT}/${GROUP}.bicepparam"
            [ -f "$MAIN_BICEP" ] || continue
            echo "group=$GROUP" >> "$GITHUB_OUTPUT"

            echo "=== What-If: $GROUP ==="
            az deployment sub what-if \
              --name "${GROUP}-${ENVIRONMENT}" \
              --location "$AZURE_LOCATION" \
              --template-file "$MAIN_BICEP" \
              --parameters "$PARAM_FILE"

            echo "=== Deploy: $GROUP ==="
            az deployment sub create \
              --name "${GROUP}-${ENVIRONMENT}" \
              --location "$AZURE_LOCATION" \
              --template-file "$MAIN_BICEP" \
              --parameters "$PARAM_FILE"
          done

      - name: Cancel in-flight deployment on failure
        if: failure() && steps.deploy.outcome == 'failure'
        run: |
          GROUP="${{ steps.deploy.outputs.group }}"
          [ -n "$GROUP" ] && az deployment sub cancel --name "${GROUP}-${ENVIRONMENT}" || true
```

**Azure Functions deployment workflow pattern** (resource group and app name come from the compute group deployment, the Python version from design-document Section 6):

```yaml
name: Deploy Azure Functions

on:
  push:
    branches: [main]
    paths: ['outputs/azure-functions/**']
  workflow_dispatch:
    inputs:
      environment:
        description: Target environment
        required: true
        default: dev
        type: choice
        options: [dev, staging, prod]

permissions:
  id-token: write
  contents: read

env:
  FUNCTIONS_DIR: outputs/azure-functions
  PYTHON_VERSION: '3.12'   # from design-document Section 6

jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: ${{ inputs.environment || 'staging' }}
    env:
      ENVIRONMENT: ${{ inputs.environment || 'staging' }}
    steps:
      - uses: actions/checkout@v4

      - uses: actions/setup-python@v5
        with:
          python-version: ${{ env.PYTHON_VERSION }}

      - name: Install dependencies and check for AWS SDK residue
        run: |
          pip install -r "$FUNCTIONS_DIR/requirements.txt" --target "$FUNCTIONS_DIR/.python_packages/lib/site-packages"
          if grep -rnE --include='*.py' 'boto3|botocore' "$FUNCTIONS_DIR" --exclude-dir=.python_packages; then
            echo "AWS SDK residue found"; exit 1
          fi

      - name: Azure Login (OIDC)
        uses: azure/login@v2
        with:
          client-id: ${{ secrets.AZURE_CLIENT_ID }}
          tenant-id: ${{ secrets.AZURE_TENANT_ID }}
          subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}

      - name: Resolve resource group and Function App from the compute deployment
        run: |
          OUT=$(az deployment sub show --name "compute-${ENVIRONMENT}" --query properties.outputs -o json)
          RG=$(echo "$OUT" | jq -r '.resourceGroupName.value // empty')
          [ -n "$RG" ] || RG=$(az deployment sub show --name "compute-${ENVIRONMENT}" --query properties.parameters.resourceGroupName.value -o tsv)
          APP=$(echo "$OUT" | jq -r '.functionAppName.value // empty')
          [ -n "$RG" ] && [ -n "$APP" ] || { echo "compute deployment outputs missing resourceGroupName or functionAppName"; exit 1; }
          echo "RESOURCE_GROUP=$RG" >> "$GITHUB_ENV"
          echo "FUNCTION_APP_NAME=$APP" >> "$GITHUB_ENV"

      - name: Deploy to Azure Functions
        uses: Azure/functions-action@v1
        with:
          app-name: ${{ env.FUNCTION_APP_NAME }}
          package: ${{ env.FUNCTIONS_DIR }}

      - name: Health check
        run: |
          HOST=$(az functionapp show -g "$RESOURCE_GROUP" -n "$FUNCTION_APP_NAME" --query defaultHostName -o tsv)
          for i in 1 2 3 4 5; do
            [ "$(curl -s -o /dev/null -w '%{http_code}' "https://${HOST}/api/health")" = "200" ] && exit 0
            sleep 15
          done
          echo "GET /api/health did not return 200"; exit 1
```

On Flex Consumption you can instead set `remote-build: true` on `Azure/functions-action` and skip the local `pip install` ([Functions GitHub Actions](https://learn.microsoft.com/azure/azure-functions/functions-how-to-github-actions)).

**Frontend workflow:** generate `deploy-frontend.yml` only when design-document Section 13 (Frontend and Static Site) specifies a Static Web App rather than `No frontend`. Phase 3b creates `outputs/frontend/` in parallel with this phase, so do not decide from that folder; use `skills/github-actions-oidc/references/static-web-apps-deployment.md`. Otherwise skip it and note "no static site" in the README.

## Rules

- **Always set `permissions: id-token: write`** — without this, OIDC token is not issued.
- **Always pin action versions** — `actions/checkout@v4` not `@latest`. Never use a moving tag.
- **Never put environment-specific values in workflow YAML** — always `${{ secrets.X }}` or `${{ vars.X }}`. The region is `vars.AZURE_LOCATION`; resource group names come from deployment outputs.
- **Always include a what-if step before any `az deployment sub create`** — never deploy without preview.
- **Deploy every `main.<group>.bicep` in dependency order** (networking → security → data → monitoring → messaging → compute) — never in parallel, and stop the job if an earlier group fails.
- **Always include a rollback step** using `if: failure()` — the step should attempt to cancel the in-flight deployment.
- Always call `GET /api/health` after a Functions deployment and fail the job unless it returns HTTP 200.
- Write only to `outputs/github-workflows/`.
- **Never use `continue-on-error: true`** on deployment steps — fail fast.

## Outputs

- `outputs/github-workflows/README.md`: copy instructions (into the application repository's `.github/workflows/`), required secrets and variables, open questions
- `outputs/github-workflows/deploy-infra.yml`: IaC deployment workflow
- `outputs/github-workflows/deploy-functions.yml`: Function App deployment workflow
- `outputs/github-workflows/deploy-frontend.yml`: only when design-document Section 13 specifies a Static Web App
- Additional workflows as specified in `design-document.md` Section 11.1

---

## References

### GitHub Documentation

| Topic | Link |
|---|---|
| GitHub Actions workflow syntax | https://docs.github.com/en/actions/using-workflows/workflow-syntax-for-github-actions |
| GitHub Actions trigger events | https://docs.github.com/en/actions/using-workflows/events-that-trigger-workflows |
| GitHub Actions path filters | https://docs.github.com/en/actions/using-workflows/workflow-syntax-for-github-actions#onpushpull_requestpull_request_targetpathspaths-ignore |
| GitHub Actions concurrency control | https://docs.github.com/en/actions/using-workflows/workflow-syntax-for-github-actions#concurrency |
| `actions/checkout` | https://github.com/actions/checkout |
| `actions/setup-python` | https://github.com/actions/setup-python |
| `actions/upload-artifact` | https://github.com/actions/upload-artifact |
| `actions/github-script` | https://github.com/actions/github-script |

### Microsoft / Azure Documentation

| Topic | Link |
|---|---|
| Deploy Azure Functions with GitHub Actions | https://learn.microsoft.com/en-us/azure/azure-functions/functions-how-to-github-actions |
| `Azure/functions-action` | https://github.com/Azure/functions-action |
| Deploy Static Web Apps with GitHub Actions | https://learn.microsoft.com/en-us/azure/static-web-apps/github-actions-workflow |
| `Azure/static-web-apps-deploy` | https://github.com/Azure/static-web-apps-deploy |
| Bicep CI/CD with GitHub Actions | https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/deploy-github-actions |
| `azure/login` action | https://github.com/Azure/login |
| Azure Function App deployment slots | https://learn.microsoft.com/en-us/azure/azure-functions/functions-deployment-slots |
| Static Web Apps — index.html requirement | https://learn.microsoft.com/en-us/azure/static-web-apps/configuration |

### Best Practices

- **Use `paths:` filters** to avoid triggering infra deployments when only app code changes and vice versa — this reduces unnecessary deployments and pipeline minutes.
- **`cancel-in-progress: false` for deployments** — cancelling a running deployment can leave resources in a partially-provisioned state. Always let in-flight deploys finish.
- **Tag every deployment with `github.run_id`** — this makes it easy to correlate a deployment failure in Azure with the specific GitHub Actions run that caused it.
- **Rollback is not automatic rollback:** `az functionapp deployment slot swap` (not available on Flex Consumption) reverts app code but not infrastructure. If Bicep changes were part of the same deployment, a separate template rollback is needed.
- **SWA deployment token rotation:** The Static Web Apps deployment token does not expire but should be rotated if a team member with access leaves. Regenerate from the Azure portal and update the GitHub secret.

