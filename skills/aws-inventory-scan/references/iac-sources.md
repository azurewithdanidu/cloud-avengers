# IaC Source Detection

Record every IaC source in `iac_sources` and tag each resource with `iac_source`. Phase 3a converts only CloudFormation-shaped input; everything else takes the manual path.

| Signal | `type` | `migration_path` | What to record |
|---|---|---|---|
| Live stack from `cloudformation describe-stacks` without a SAM transform | `cloudformation` | `automated` | Stack name; template from `cloudformation get-template` |
| `Transform: AWS::Serverless-2016-10-31` in the template (for example `source-app/app-code/template.yaml`) | `sam` | `automated` | Template path and stack name |
| `cdk.json` in `source-app/`, or stacks tagged `aws:cdk:path` | `cdk-synth` | `automated` | Path to existing synth output (`cdk.out/*.template.json`); if none exists, record an open question asking the user to run `cdk synth` and do not run it yourself (it executes application code) |
| `*.tf` files, `.terraform.lock.hcl`, or resources tagged by Terraform | `terraform` | `manual` | Path; route to the manual-migration checklist |
| `serverless.yml` or other frameworks (Pulumi, Copilot CLI, Amplify) | `other` | `manual` | Path and framework name in `note` |
| Live resource that belongs to no stack and no file | `console` | `manual` | Set `iac_source: console` on each such resource |

Use `cloudformation describe-stack-resources` (or the `aws:cloudformation:stack-name` tag) to link resources to stacks. Nested stacks and StackSets: record the parent stack; the assessment notes them as a risk. Always write at least one entry; use a single `console` entry when nothing else applies.
