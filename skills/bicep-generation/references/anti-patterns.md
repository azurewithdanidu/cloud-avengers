# Anti-Patterns to Reject

Do not accept any of the following:

- Hardcoded subscription IDs, tenant IDs, secrets, or passwords
- Inline string interpolation directly in resource `name:` properties
- API versions older than 2023 without a documented exception
- Any local `modules/*.bicep` wrapper file or shared naming/helper `.bicep` file (rule owned by `skills/module-organization/SKILL.md`)
- One group file that mixes unrelated responsibilities; split per the default groups in `module-organization`
- Public network access enabled on sensitive data services without an explicit design exception
- Missing `resourceGroupName` output, or missing `resourceId`, `name`, or `principalId` on any resource another group may need
- Environment-specific literals embedded in a group file when they belong in parameter files
- A resource group name that does not follow `rg-<workload>-<group>-<env>-<regionAbbr>`, or a free-form `resourceGroupName` parameter
- A `location` parameter with a hardcoded default region
- `targetScope = 'resourceGroup'` in any `main.<group>.bicep`; every group file creates its own resource group, so it must be subscription-scoped
- Instructions or scripts that deploy group files at resource-group scope; deployment is subscription-scope and belongs to Phase 3d
- AVM module calls without `scope: rg` (or `scope: resourceGroup(<owning RG>)` for cross-group role assignments)
- `resourceGroup().location` inside a subscription-scoped template; use the `location` parameter
- Passing values between group files via module outputs or cross-file `dependsOn`; use `existing` lookups with matching naming formulas

See [subscription-scope-pattern.md](subscription-scope-pattern.md) for the correct pattern.
