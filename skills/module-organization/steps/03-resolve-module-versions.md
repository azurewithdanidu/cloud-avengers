# Step 3: Resolve Module Versions

Requires: AVM module identified in [Step 2](02-select-avm-modules.md).

Never pin a version without verifying it exists. Resolve it from the module CHANGELOG with the shipped read-only script. Paths below are relative to the plugin root that contains `skills/`:

```bash
bash skills/module-organization/scripts/resolve-avm-version.sh storage/storage-account   # res/ implied
bash skills/module-organization/scripts/resolve-avm-version.sh ptn/authorization/resource-role-assignment
pwsh -File skills/module-organization/scripts/resolve-avm-version.ps1 -ModulePath api-management/service
```

Exit codes: 0 prints the version, 1 fetch failure or no version heading, 2 usage error. On exit 1, check the path in the [AVM Bicep index](https://azure.github.io/Azure-Verified-Modules/indexes/bicep/bicep-resource-modules/); do not guess a version.

Versions observed in December 2026 (starting point only; always run the script):

| Module | Version |
|---|---|
| `avm/res/operational-insights/workspace` | `0.16.2` |
| `avm/res/insights/component` | `0.8.0` |
| `avm/res/web/serverfarm` | `0.7.1` |
| `avm/res/web/site` | `0.24.1` |
| `avm/res/api-management/service` | `0.16.0` |
| `avm/res/key-vault/vault` | `0.15.0` |
| `avm/res/web/static-site` | `0.9.6` |
| `avm/res/storage/storage-account` | `0.33.3` |
| `avm/res/cache/redis-enterprise` | `0.5.2` |
| `avm/ptn/authorization/resource-role-assignment` | `0.1.2` |

Read the CHANGELOG between the version in [Step 5](05-pitfalls-checklist.md) item 7 and the resolved version for breaking parameter changes.

## After Writing Bicep: Restore and Build

Run the shared validator in syntax-only mode (no `--environment`). It restores and builds every `main.*.bicep` with the Azure CLI, or with the standalone Bicep CLI when `az` is absent, and deploys nothing:

```bash
bash skills/module-organization/scripts/validate-bicep.sh --bicep-root <workspace>/outputs/bicep-templates
```

Exit code 0 is required for every group file.

Next: [Step 4: Group Assignment](04-group-assignment.md)
