# Step 2: AVM Module Selection Decision Tree

Requires: [Step 1: bicepconfig.json](01-configure-bicepconfig.md) already in place.

1. Resolve the source type: `bash skills/aws-to-azure-mapping/scripts/lookup-service.sh <AWS::Service::Type>` (or `pwsh -File skills/aws-to-azure-mapping/scripts/lookup-service.ps1 -ResourceType <type>`). Use its `avm_module` (or `avm_modules`) value. Exit 3 means the service is not catalogued: treat it as `manual`.
2. Check the design document's `5. Bicep Module Spec` entry for the resource. A documented exception there wins.
3. Apply the tree:

```
Is there an AVM ptn/ (pattern) module that covers the full scenario?
  YES -> Use the ptn/ module (bundles networking, RBAC, monitoring wiring)
  NO  -> Is there an AVM res/ (resource) module for the Azure service?
          YES -> Use the res/ module
          NO  -> Write a raw Bicep resource declaration and list it under "Raw resources" in the README
```

The human-readable view of the same choices is [references/aws-to-avm-module-mapping.md](../references/aws-to-avm-module-mapping.md).

Next: [Step 3: Resolve Module Versions](03-resolve-module-versions.md)
