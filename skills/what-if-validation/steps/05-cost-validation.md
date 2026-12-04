# Step 5: Cost (informational)

Requires: [Step 4: Performance](04-performance-validation.md).

Actual spend does not exist minutes after deployment, so Phase 4 checks configuration, not invoices.

- [ ] List each deployed resource's SKU or plan (from the resource listing in Step 2) next to the SKU in `outputs/azure-architecture-output/cost-comparison.md`; flag mismatches.
- [ ] No resource types that the design does not include.
- [ ] Storage lifecycle policies applied where the design requires them.

Actual-versus-projected spend is a post-go-live task (for example `az consumption usage list` after the first billing period).

Once all steps are done, write the report with
[../references/validation-report-template.md](../references/validation-report-template.md).
