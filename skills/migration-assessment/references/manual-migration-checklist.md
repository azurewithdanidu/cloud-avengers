# Manual-Migration Checklist

Use this checklist for every resource in `outputs/aws-migration-artifacts/unmapped-resources.md`: resource types missing from the service catalogue (`lookup-service` exit 3), catalogue entries with `tier: manual`, resources with no Azure equivalent, and resources whose IaC source is not CloudFormation, SAM, or CDK synth output. The plugin inventories these resources but does not convert, deploy, or validate them automatically. Track each one as its own work item.

## 1. Ownership and scope

- [ ] Name an owner for the resource and get sign-off that it is in scope (migrate, retire, or keep in AWS).
- [ ] Record the business purpose, consumers (`used_by` in `aws-inventory.json`), and the edges in `dependency-graph.json`.
- [ ] Record the region and account. For AWS Organizations estates, confirm which account owns it (see `skills/aws-inventory-scan/references/account-scope.md`).

## 2. Target selection

- [ ] Read the catalogue entry (`skills/aws-to-azure-mapping/scripts/lookup-service.sh <AWS::Service::Type>`) for any `azure_target` or `migration_pattern` hint.
- [ ] Confirm the Azure target with Microsoft Learn MCP (`microsoft_docs_search`, `microsoft_docs_fetch`), starting from the category comparison pages under https://learn.microsoft.com/en-us/azure/architecture/aws-professional/.
- [ ] Confirm the AWS feature set in use with AWS Knowledge MCP (`aws___search_documentation`).
- [ ] When no Azure equivalent exists, record the decision: rebuild, replace with a partner or SaaS product, keep in AWS with cross-cloud connectivity, or retire.

## 3. Data

- [ ] Decide whether the resource holds data that must move. If yes, add it to the Data Migration Register in `assessment-report.md`, and plan export, transfer, verification (counts and checksums), and rollback.
- [ ] Never copy secret values through chat or artifacts; re-create secrets in Key Vault through an approved process.

## 4. Infrastructure as code

- [ ] Hand-author the Bicep (Azure Verified Module where one exists) in a separate, clearly named group; do not merge it into generated groups without review.
- [ ] For Terraform, console-created, or other non-CloudFormation sources, rebuild the configuration from the live inventory attributes, not from the source tool's state file.
- [ ] Run `skills/module-organization/scripts/validate-bicep.sh` and a what-if before any deployment.

## 5. Identity, network, and security

- [ ] Map IAM permissions (including inline policies) to managed identity and Azure RBAC roles at the narrowest scope.
- [ ] Map security groups, endpoints, and DNS to NSGs, private endpoints, and Azure DNS.

## 6. Validation and cutover

- [ ] Define a functional check that proves parity (request, event, or query with an expected result).
- [ ] Plan the cutover: freeze window, final data sync, DNS or endpoint switch, rollback trigger, and decommission date for the AWS resource.
- [ ] Record the result and owner sign-off in the migration task plan.

## AWS Organizations (multi-account)

The plugin assesses one account per run. For an organization:

- [ ] Run Phase 1 once per in-scope member account with that account's read-only credentials, and keep each account's `outputs/aws-migration-artifacts/` separately (for example, copy it to `outputs/accounts/<account-id>/` before the next run).
- [ ] Map the organization structure by hand: organizational units to management groups, accounts to subscriptions, SCPs to Azure Policy, Control Tower to an Azure landing zone.
- [ ] Review cross-account IAM roles, resource policies, and shared VPCs; each is CRITICAL in `complexity-scoring.md`.
