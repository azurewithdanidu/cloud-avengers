# Account Scope and AWS Organizations

One Phase 1 run inventories exactly one AWS account: the account returned by `sts get-caller-identity`. The plugin does not discover, merge, or migrate multiple accounts automatically.

## Step

1. After authentication, call `organizations describe-organization` through the `aws-mcp` API tool (`aws___run_script` or `aws___call_aws`).
2. If it succeeds, set `"scope": "organization"` and `"organization_id": "<o-...>"` in `aws-inventory.json`. If it returns `AWSOrganizationsNotInUseException`, set `"scope": "single-account"`. If it returns AccessDenied, set `"scope": "single-account"` and note "organization membership unknown" in `assessment-report.md` under Open Questions.
3. Do not call other accounts, assume cross-account roles, or list member accounts' resources.
4. When `scope` is `organization`, add the "AWS Organizations member account" risk flag and point the user to the AWS Organizations section of `skills/migration-assessment/references/manual-migration-checklist.md`.

## Manual path for multi-account estates

* Run Phase 1 once per in-scope account, with that account's read-only credentials. Each run produces its own inventory; keep each account's `outputs/aws-migration-artifacts/` separately before the next run.
* Map organizational units, SCPs, Control Tower, cross-account roles, and shared VPCs to management groups, Azure Policy, and a landing zone by hand.
