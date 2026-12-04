# Step 2 — Post-Deployment Checklist

Requires: [Step 1 — Pre-Deployment Checklist](01-pre-deployment-checklist.md) passed and the deployment completed.

Resource groups are not guessed: read each group's `resourceGroupName` from `outputs/deployment/deployment-log.md` and repeat the checks per resource group (`$RESOURCE_GROUP` below).

## 1. Resource Deployment Status

```bash
az resource list --resource-group $RESOURCE_GROUP \
  --query "[?provisioningState!='Succeeded'].[name,type,provisioningState]" \
  --output table
# Expected: empty table
```

- [ ] All resources: `provisioningState == Succeeded`
- [ ] Every resource the design document requires exists

## 2. Connectivity Verification

Run `skills/smoke-testing/scripts/smoke-test.sh` (or `.ps1`); it covers these checks:

- [ ] Function App anonymous `GET /api/health` returns HTTP 200 `{"status":"ok"}` (404 means the Phase 3b health route is missing: FAIL)
- [ ] API Management gateway `<gateway-url>/api/health` returns HTTP 200 when the design uses APIM
- [ ] Every other HTTP route listed in design-document section 6 responds without 5xx (401 is acceptable for authenticated routes)
- [ ] Static Web App root returns HTTP 200, only when a frontend was deployed
- [ ] Private data hosts resolve to private IPs from inside the VNet

## 3. Managed Identity Verification

```bash
FUNC_PRINCIPAL_ID=$(az webapp identity show \
  --resource-group $RESOURCE_GROUP \
  --name $FUNCTION_APP_NAME \
  --query principalId -o tsv)

az role assignment list --assignee $FUNC_PRINCIPAL_ID --output table
```

- [ ] System-assigned Managed Identity enabled on Function App
- [ ] `Storage Blob Data Contributor` role assigned on storage account
- [ ] `Key Vault Secrets User` role assigned on Key Vault
- [ ] No access key credentials in app settings (all auth via Managed Identity)

## 4. Key Vault Access Verification

```bash
az keyvault secret list --vault-name $KEY_VAULT_NAME --query "[].name" -o tsv
```

- [ ] All required secrets exist in Key Vault
- [ ] Key Vault references resolving correctly in Function App settings
- [ ] Soft delete and purge protection enabled on Key Vault
- [ ] No secrets visible as plain-text app settings

Next: [Step 3 — Security Validation](03-security-validation.md).
