---
name: github-actions-oidc
description: 'Configure OIDC Workload Identity Federation with subscription-scope role assignments, plus workflow structure, concurrency, Static Web Apps deployment, rollback, PR validation, and action pinning for GitHub Actions pipelines that deploy to Azure. Use when: writing or reviewing a GitHub Actions workflow that logs in to Azure, documenting the one-time OIDC bootstrap, or choosing the deploy identity permissions for subscription-scope Bicep. DO NOT USE FOR: defining dev, staging, and prod GitHub Environments, approval rules, promotion paths, secret naming, or branch protection (use multi-env-strategy).'
---


# GitHub Actions OIDC Skill

## Purpose

Set up Azure Workload Identity Federation and produce production-ready GitHub Actions workflows that deploy to Azure using short-lived OIDC tokens — no service principal secrets stored in GitHub.

## When to Use

Before writing any GitHub Actions workflow that deploys to Azure.

**When NOT to use:**
- Do not run `scripts/setup-oidc.*` without explicit approval from someone holding Azure AD
  Application Administrator and RBAC assignment permissions — it creates an app registration,
  service principal, federated credential, and subscription-scope role assignments. This is a
  one-time, privileged, human-approved bootstrap step, not an unattended part of pipeline generation.
- Do not use this skill to grant `Owner` or unconstrained `User Access Administrator`; see Rules below.

---

## Inputs

| Path | Why it matters |
|---|---|
| `outputs/azure-architecture-output/design-document.md` | Section 11 defines the CI/CD spec: workflow files, OIDC environment names, and deployment targets |
| `outputs/bicep-templates/` | IaC artifacts the workflows must deploy |
| `outputs/azure-functions/` | Application code the workflows must build and publish |

## Process

1. Read `design-document.md` Section 11.1 for the list of workflows to create.
2. Set up OIDC for each GitHub Environment using the **OIDC Authentication Setup** steps below.
3. Apply the **Workflow Structure Patterns** for each workflow type.
4. Pin all action versions explicitly.
5. Validate that every workflow references a named GitHub Environment, not a raw secret.
6. Write all files under `outputs/github-workflows/` (never this plugin repository's `.github/workflows/`), plus `outputs/github-workflows/README.md` telling users to copy them into their application repository's `.github/workflows/`.

---
## OIDC Authentication Setup (One-Time Per Environment)

## Reference Files

Load only the file relevant to the current task — do not load all of them:

| File | Load when |
|---|---|
| [references/oidc-setup.md](references/oidc-setup.md) | Bootstrapping OIDC for a new environment: app registration, federated credential, required GitHub secrets, login step |
| [references/workflow-structure-patterns.md](references/workflow-structure-patterns.md) | Naming new workflow files, setting up multi-environment triggers, concurrency control, or deployment tagging |
| [references/static-web-apps-deployment.md](references/static-web-apps-deployment.md) | Writing a Static Web Apps deployment job |
| [references/rollback-strategy.md](references/rollback-strategy.md) | Adding a rollback step to a deployment job (Functions slot swap or Bicep redeploy) |
| [references/pr-validation-workflow.md](references/pr-validation-workflow.md) | Writing the PR validation workflow (lint + what-if, no deploy) |
| [references/action-version-pinning.md](references/action-version-pinning.md) | Checking or updating `uses:` version pins in any workflow |

---

## Rules

- **Never use client secrets or certificates** — OIDC federated credentials only.
- Assign roles at subscription scope: group templates deploy with `az deployment sub` and create their own resource groups, so a resource-group-scoped identity fails with AuthorizationFailed. Grant `Contributor` plus, only when templates create role assignments, `Role Based Access Control Administrator` constrained by an ABAC condition to the data-plane roles the templates assign. Never grant `Owner` or unconstrained `User Access Administrator`. Prefer a dedicated subscription per environment.
- **Always add a separate federated credential per branch/environment** that needs to deploy.
- **Always set `permissions: id-token: write`** — without it, the OIDC token is not issued.
- **Never store `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, or `AZURE_SUBSCRIPTION_ID` as environment-level secrets** — these are shared and belong as repo-level secrets.
- **Never auto-deploy to prod on push** — require manual `workflow_dispatch` with approval gate.
- Never hardcode resource group or resource names in workflow YAML. Resource groups follow `rg-<workload>-<group>-<env>-<regionAbbr>` (see `skills/bicep-generation/references/naming-conventions.md`); read them from each group deployment's `resourceGroupName` output (or parameter).
- **Always pin action versions** — never use `@latest` or a moving tag.

## Outputs

- `outputs/github-workflows/setup-oidc.md`: exact `az` commands for a human to run
- `outputs/github-workflows/setup-environments.md`: GitHub Environment protection rules to configure
- Every workflow file uses `azure/login@v2` with OIDC parameters
- GitHub secrets documented in `design-document.md` Section 11.2

---

## Scripts

| Script | Purpose |
|---|---|
| `scripts/setup-oidc.ps1` | Creates App Registration, Service Principal, federated credential, and subscription-scope role assignments |
| `scripts/setup-oidc.sh` | Bash equivalent of the above |

**Approval gate:** this script performs multiple privileged, mutating operations (`az ad app
create`, `az ad sp create`, `az role assignment create`, `az ad app federated-credential create`).
Document the intended command in `outputs/github-workflows/setup-oidc.md` first and get explicit user
confirmation of the org, repo, environment, and subscription before running it. Agents never run it.
Both scripts require an interactive `APPROVE` response before Azure calls; never automate that
response. PowerShell `-WhatIf` makes no Azure calls and writes no summary. Configure external host
tool permissions as well; the script prompt cannot prevent direct CLI/MCP use by an authorized
agent. Run once per environment before creating GitHub workflows:

```powershell
./scripts/setup-oidc.ps1 `
    -GitHubOrg "azurewithdanidu" `
    -GitHubRepo "<application-repo>" `
    -Environment prod `
    -Subscription "<subscription-id>"
```

Both scripts assign `Contributor` and a constrained `Role Based Access Control Administrator` at `/subscriptions/<subscription-id>`. Override the assignable roles with `-AssignableRoleIds` (PowerShell) or a comma-separated fifth argument (Bash); pass an empty list (`@()` or `none`) when templates create no role assignments.

Both scripts print the three GitHub Secrets values (`AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`). The PowerShell script also writes `outputs/github-workflows/setup-oidc.md`; keep the documented human setup plan when using Bash.

---

## References

### GitHub Documentation

| Topic | Link |
|---|---|
| About OIDC security hardening | https://docs.github.com/en/actions/security-for-github-actions/security-hardening-your-deployments/about-security-hardening-with-openid-connect |
| Configuring OIDC in Azure | https://docs.github.com/en/actions/security-for-github-actions/security-hardening-your-deployments/configuring-openid-connect-in-azure |
| GitHub Actions permissions | https://docs.github.com/en/actions/using-workflows/workflow-syntax-for-github-actions#permissions |
| GitHub Actions concurrency | https://docs.github.com/en/actions/using-workflows/workflow-syntax-for-github-actions#concurrency |
| Encrypted secrets in GitHub Actions | https://docs.github.com/en/actions/security-for-github-actions/security-guides/using-secrets-in-github-actions |
| GitHub Actions OIDC subject claims | https://docs.github.com/en/actions/security-for-github-actions/security-hardening-your-deployments/about-security-hardening-with-openid-connect#understanding-the-oidc-token |

### Microsoft / Azure Documentation

| Topic | Link |
|---|---|
| Azure Workload Identity Federation | https://learn.microsoft.com/en-us/entra/workload-id/workload-identity-federation |
| Configure federated identity credential | https://learn.microsoft.com/en-us/entra/workload-id/workload-identity-federation-create-trust |
| `azure/login` GitHub Action | https://github.com/Azure/login |
| `Azure/functions-action` | https://github.com/Azure/functions-action |
| `Azure/static-web-apps-deploy` | https://github.com/Azure/static-web-apps-deploy |
| Least-privilege OIDC setup | https://learn.microsoft.com/en-us/azure/developer/github/connect-from-azure-openid-connect |
| `az ad app federated-credential` CLI | https://learn.microsoft.com/en-us/cli/azure/ad/app/federated-credential |
| GitHub Actions OIDC with Azure tutorial | https://learn.microsoft.com/en-us/azure/developer/github/connect-from-azure |

### Best Practices

- **One federated credential per branch/environment** — never use a wildcard subject like `repo:*:*`. Scope to `environment:prod` or `ref:refs/heads/main` to limit blast radius.
- Limit the blast radius of subscription-scope roles with a dedicated subscription per environment, or a custom role limited to `Microsoft.Resources/deployments/*`, `Microsoft.Resources/subscriptions/resourceGroups/write`, and the resource providers the templates use. Record the choice in the design document CI/CD section.
- When Bicep creates role assignments, use `Role Based Access Control Administrator` with a condition that allows only the listed role definition IDs ([delegate role assignments with conditions](https://learn.microsoft.com/azure/role-based-access-control/delegate-role-assignments-examples)).
- **Pin action versions to full SHA for highest security** — tag-based pinning (`@v2`) is vulnerable to tag mutation attacks. Use commit SHA pinning in production pipelines.

---

## Runtime Detection

Run from this skill directory. Use Bash first; otherwise PowerShell 7+. The PowerShell script requires version 7 and does not support Windows PowerShell 5.1.

| Priority | Runtime | Condition | Script |
|---|---|---|---|
| 1 (preferred) | Bash | Azure CLI, interactive terminal | `bash scripts/setup-oidc.sh <org> <repo> <env> <subscription> [assignable-role-ids]` |
| 2 | PowerShell 7+ | `pwsh`, Azure CLI, interactive host | `pwsh -File scripts/setup-oidc.ps1 -GitHubOrg <org> -GitHubRepo <repo> -Environment <env> -Subscription <id> [-AssignableRoleIds <guid[]>]` |

If neither runtime is available, stop and report the missing prerequisite.
