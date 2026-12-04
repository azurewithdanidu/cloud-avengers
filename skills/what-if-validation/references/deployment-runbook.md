# Deployment Runbook (Phase 3d, deploy mode)

Command reference for `azure-deployer` after the what-if gate passed and `outputs/deployment/approval-record.md` matches the run. Every command here mutates Azure; run nothing from this file without that record. Placeholders: `<env>`, `<subscription-id>`, `<azure-region>` (from the inputs, never a default), and values read from deployment outputs.

Write scope: `outputs/deployment/` only (including the build staging folder `outputs/deployment/.staging/`), plus the Phase 3d row and task list in `outputs/migration-task-plan.md`. Never write to `outputs/azure-functions/`, `outputs/bicep-templates/`, `outputs/frontend/`, or `source-app/`.

## 1. Infrastructure: one group at a time, subscription scope

Deployment order: `networking`, `security`, `data`, `monitoring`, `messaging`, then any other group alphabetically, then `compute` and `compute-*` last. The list comes from the `main.<group>.bicep` files on disk, and every group must appear in the approval record's infrastructure scope.

```bash
set -euo pipefail
ROOT=outputs/bicep-templates
rank() { case "$1" in networking) echo 1;; security) echo 2;; data) echo 3;; monitoring) echo 4;; messaging) echo 5;; compute|compute-*) echo 9;; *) echo 6;; esac; }
GROUPS=$(for f in "$ROOT"/main.*.bicep; do g=$(basename "$f" .bicep); g=${g#main.}; echo "$(rank "$g") $g"; done | sort -k1,1n -k2,2 | awk '{print $2}')
for GROUP in $GROUPS; do
  grep -q "main.${GROUP}.bicep" outputs/deployment/approval-record.md \
    || { echo "BLOCKED: main.${GROUP}.bicep is not in the approval record"; exit 1; }
  # Fresh what-if for this group only; dependencies from earlier groups now exist, so nothing is deferred.
  bash skills/what-if-validation/scripts/run-what-if.sh --environment <env> --location <azure-region> \
    --subscription <subscription-id> --group "$GROUP" --no-defer --output-dir outputs/deployment/what-if
  # Compare outputs/deployment/what-if/what-if-${GROUP}-<env>.json with the approved counts before continuing.
  az deployment sub create \
    --subscription <subscription-id> \
    --name "${GROUP}-<env>" \
    --location <azure-region> \
    --template-file "$ROOT/main.${GROUP}.bicep" \
    --parameters "$ROOT/parameters/<env>/${GROUP}.bicepparam" \
    --output none
  az deployment sub show --subscription <subscription-id> --name "${GROUP}-<env>" \
    --query "{state: properties.provisioningState, outputs: properties.outputs}" -o json
done
```

Stop before `az deployment sub create` when the fresh what-if is BLOCKED or differs from the approval: a group previewed with counts must match them, and a group approved as `DEFERRED` may only create resources.

Each template creates its own resource group (`rg-<workload>-<group>-<env>-<regionAbbr>`) and returns it as the `resourceGroupName` output. Record the deployment name, `provisioningState`, and outputs per group. On the first failure, record the error from `az deployment operation sub list --name <name> --query "[?properties.provisioningState=='Failed']"` and stop; do not deploy later groups.

## 2. Function App code

Read the Function App name and resource group from the compute group's outputs. Build from a staging copy so the Phase 3b output is never modified; the platform runs the remote build, so no local `pip install` is needed.

```bash
rm -rf outputs/deployment/.staging && mkdir -p outputs/deployment/.staging
cp -R outputs/azure-functions outputs/deployment/.staging/app
find outputs/deployment/.staging/app \( -name "__pycache__" -o -name ".venv" -o -name "local.settings.json" \) -prune -exec rm -rf {} +
```

Choose the tool once, before deploying, and do not switch tools after a failure:

* `func` on `PATH`: `(cd outputs/deployment/.staging/app && func azure functionapp publish <function-app> --python)`
* otherwise:

  ```bash
  (cd outputs/deployment/.staging/app && zip -qr ../functions.zip .)
  az functionapp deployment source config-zip \
    --subscription <subscription-id> --resource-group <compute-rg> --name <function-app> \
    --src outputs/deployment/.staging/functions.zip --build-remote true
  ```

If the upload is refused because of storage or site network restrictions, record the error and stop. Do not open firewall rules, add IP rules, or switch to a SAS package URL; those are changes outside the approved scope.

## 3. Health and gateway checks

```bash
HOST=$(az functionapp show --subscription <subscription-id> --resource-group <compute-rg> \
  --name <function-app> --query defaultHostName -o tsv)
curl -s -w '\n%{http_code}\n' "https://${HOST}/api/health"
# Expect HTTP 200 and {"status":"ok"}. Retry up to 5 times, 30 s apart, for cold start.
```

When the design uses API Management (the default target for AWS API Gateway), also call `<apim-gateway-url>/api/health` (from the deployment outputs) and expect HTTP 200. Record both results.

## 4. Frontend (only when `outputs/frontend/` exists)

If `outputs/frontend/` does not exist, record `Frontend: SKIPPED (no static site)`. Otherwise read the Static Web App name and resource group from the deployment outputs:

```bash
SWA_TOKEN=$(az staticwebapp secrets list --subscription <subscription-id> \
  --resource-group <swa-rg> --name <static-web-app> --query "properties.apiKey" -o tsv)
SWA_ENV=$([ "<env>" = "prod" ] && echo production || echo "<env>")
npx --yes @azure/static-web-apps-cli@2 deploy outputs/frontend \
  --deployment-token "$SWA_TOKEN" --env "$SWA_ENV"
curl -s -o /dev/null -w '%{http_code}\n' "https://$(az staticwebapp show --subscription <subscription-id> \
  --resource-group <swa-rg> --name <static-web-app> --query defaultHostname -o tsv)"
```

Do not print the deployment token. A non-200 root page is a failure.

## 5. Data migration

Only when `outputs/azure-architecture-output/data-migration-plan.md` lists stores and the approval record lists them under "Allowed write scope: data migration". Follow `skills/data-migration/SKILL.md` per store and write `outputs/deployment/data-migration-report.md` with source and target counts and the verification result per store. Otherwise record `Data migration: SKIPPED (<reason>)`.

## 6. Deployment log section

Append to `outputs/deployment/deployment-log.md`:

```markdown
## Deployment

| Group | Deployment name | State | resourceGroupName | Key outputs |
|---|---|---|---|---|
| networking | migration-networking-dev-20260101T000000 | Succeeded | rg-orders-networking-dev-aue | vnetId |

- Function App: <name> (<host>), tool: func | config-zip
- Health: GET https://<host>/api/health -> HTTP 200
- APIM gateway: <url>/api/health -> HTTP 200 | not in design
- Frontend: deployed to <swa-host> (HTTP 200) | SKIPPED (no static site)
- Data migration: see data-migration-report.md | SKIPPED (<reason>)
- Completed at: <UTC ISO 8601>

Status: Succeeded
```

The last line is exactly `Status: Succeeded` or `Status: Failed`.
