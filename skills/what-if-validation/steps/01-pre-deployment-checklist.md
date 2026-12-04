# Step 1: Pre-Deployment Checklist

Requires: the subscription-scope gate in `../SKILL.md`.

`scripts/run-what-if.sh` (or `.ps1`) automates sections 1, 2, and 4 for every `main.<group>.bicep`, in deployment order (networking, security, data, monitoring, messaging, compute). Use the commands below only to investigate a BLOCKED line. `<azure-region>` is the orchestrator's Azure region; there is no default.

## 1. Syntax and ARM Validation

```bash
for f in outputs/bicep-templates/main.*.bicep; do
  az bicep build --file "$f" --stdout > /dev/null
done

az deployment sub validate \
  --location <azure-region> \
  --template-file outputs/bicep-templates/main.<group>.bicep \
  --parameters outputs/bicep-templates/parameters/<env>/<group>.bicepparam
```

Gate: no deployment if `bicep build` or `validate` fails for any group. `validate` also evaluates Deny policies.

## 2. What-If Dry Run

```bash
az deployment sub what-if \
  --location <azure-region> \
  --template-file outputs/bicep-templates/main.<group>.bicep \
  --parameters outputs/bicep-templates/parameters/<env>/<group>.bicepparam \
  --output json > outputs/deployment/what-if/what-if-<group>-<env>.json
```

Blocking: `Delete` on a data resource (Storage Account, Key Vault, database server, Service Bus, Cosmos DB, Redis); `publicNetworkAccess` changed to `Enabled`; a failed or unparseable what-if. Review manually as well: subscription-scope role assignment changes and removal of NSG Deny rules.

Warnings: new resources, tag changes, SKU changes (cost), and a downstream group's `existing` lookup that targets a resource not yet deployed (fix the order; do not ignore).

## 3. Policy Compliance

```bash
az policy state summarize --subscription <subscription-id>
```

- [ ] Resources carry the required tags: `Environment`, `Application`, `Owner`, `CostCenter`
- [ ] No public IPs on services that should be private
- [ ] Private endpoints for PaaS services that need network isolation
- [ ] Encryption at rest on all data services
- [ ] Managed identity on all compute
- [ ] TLS 1.2+ on all endpoints

## 4. Regional Availability and Quota

The script blocks any created resource type that `az provider show --namespace <ns>` does not list for the target region, and warns when storage accounts in the region approach 250 per subscription. Also check, for the chosen SKUs:

- [ ] Each SKU is offered in the region (for example `az functionapp list-flexconsumption-locations`, `az postgres flexible-server list-skus --location <azure-region>`)
- [ ] vCPU and other usage has headroom (`az vm list-usage --location <azure-region>`, `az quota usage list` where supported)
- [ ] Record any limit close to exhaustion in the what-if summary

Next (after approval and a successful deploy): [Step 2: Post-Deployment Checklist](02-post-deployment-checklist.md).
