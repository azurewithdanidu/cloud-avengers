# Workflow Structure Patterns

## File Naming Convention

Generated files go to `outputs/github-workflows/`. Users copy them into their application repository's `.github/workflows/`; never write them into this plugin repository's `.github/workflows/`.

```
outputs/github-workflows/
  README.md                # copy instructions, required secrets and variables, open questions
  deploy-infra.yml         # Bicep IaC (one subscription-scope deployment per group)
  deploy-functions.yml     # Azure Functions
  deploy-frontend.yml      # Static Web Apps (only when outputs/frontend/ exists)
  deploy-containers.yml    # Container Apps / AKS (if applicable)
  validate-pr.yml          # PR validation (lint + what-if, no deploy)
```

## Multi-Environment Trigger Pattern

```yaml
on:
  push:
    branches:
      - main        # → deploy to staging
    paths:
      - 'outputs/azure-functions/**'
      - '.github/workflows/deploy-functions.yml'
  pull_request:
    branches: [main]   # → validate only (no deploy)
  workflow_dispatch:
    inputs:
      environment:
        description: 'Target environment'
        required: true
        type: choice
        options: [dev, staging, prod]
```

## Concurrency Control (Prevents Overlapping Deploys)

```yaml
concurrency:
  group: deploy-${{ github.ref }}-${{ inputs.environment || 'auto' }}
  cancel-in-progress: false   # Do NOT cancel in-progress deploys — let them finish
```

## Resource Tagging on Every Deploy

`RESOURCE_GROUP` comes from a previous step that reads the group deployment's `resourceGroupName` output (see `skills/workflow-generation/SKILL.md`).

```yaml
- name: Tag deployment
  run: |
    az tag update --operation merge \
      --resource-id "/subscriptions/${{ secrets.AZURE_SUBSCRIPTION_ID }}/resourceGroups/${RESOURCE_GROUP}" \
      --tags environment=${{ vars.ENV }} deployedBy=github-actions repo=${{ github.repository }} runId=${{ github.run_id }}
```
