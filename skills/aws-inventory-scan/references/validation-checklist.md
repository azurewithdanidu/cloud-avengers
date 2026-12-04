# Validation Checklist

Before marking Phase 1 complete, every item below must pass. If any enumeration is incomplete, Phase 1 is `BLOCKED` and no output is written.

## Completeness
- [ ] `aws_regions_scanned` lists every enabled region, and each was scanned (catalogue minimum list plus tagging baseline)
- [ ] All service categories checked (Compute, Storage, DB, Networking, Messaging, Security, Integration, Monitoring, IaC)
- [ ] Every ARN returned by `resourcegroupstaggingapi get-resources` is in `services` or in `coverage.excluded` with a reason (`coverage` adds up)
- [ ] Every resource is either catalogued or listed in `unmapped_resources`; none is dropped or force-fitted
- [ ] `iac_sources` records every IaC source found (CloudFormation, SAM, CDK synth output, Terraform, console)
- [ ] `scope` recorded (see [account-scope.md](account-scope.md))
- [ ] All tags documented
- [ ] All configurations captured

## Accuracy
- [ ] All resource names match the live API responses (no invented names)
- [ ] All regions correct
- [ ] No duplicate resources in inventory
- [ ] All relationships are bidirectional

## Dependencies
- [ ] All forward dependencies documented
- [ ] All reverse dependencies documented
- [ ] Circular dependencies identified and flagged
- [ ] Critical path identified
- [ ] `implicit_dependencies` array populated from boto3 scan

## Output Quality
- [ ] `validate-inventory.sh` or `.ps1` exits 0 on `aws-inventory.json`
- [ ] `dependency-graph.json` is valid JSON and every edge endpoint is a node
- [ ] `assessment-report.md` has `## Service Complexity Matrix`, `## Data Migration Register`, and a Mermaid current-state diagram that renders
- [ ] `unmapped-resources.md` exists and its rows match `unmapped_resources` one to one
