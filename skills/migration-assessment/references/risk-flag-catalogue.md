# Risk Flag Catalogue

Flag these conditions with explicit notes in the Service Complexity Matrix:

| Risk | Impact |
|---|---|
| Lambda layers | Must be re-packaged as Python packages or shared code modules |
| Custom Lambda authorizers | Re-implement as API Management policies (`validate-jwt`) in front of Azure Functions, or as function middleware |
| Event source mappings with complex filtering | EventBridge filter patterns differ from Event Grid subscription filters |
| DynamoDB Streams | No direct Cosmos DB equivalent — use Change Feed |
| IAM Permission Boundaries | Re-implement via Azure Policy |
| Custom VPC with Direct Connect / VPN | Requires ExpressRoute or VPN Gateway; extra lead time |
| Lambda in VPC | Azure Functions VNET integration has different subnet delegation requirements |
| S3 presigned URLs | Equivalent via SAS tokens — short-lived, different signature algorithm |
| Step Functions | Durable Functions have different orchestration model |
| Cross-account S3 access | Azure Blob Storage uses separate storage account + managed identity |
| Secrets Manager rotation policies | Key Vault key rotation uses Event Grid — different event model |
| Unmapped or `manual`-tier resource | No automated path; follow [manual-migration-checklist.md](manual-migration-checklist.md) and score High |
| Data store with data (catalogue `data_migration` is not `none`) | Needs an approved data transfer and cutover; list it in the Data Migration Register |
| Multi-region footprint | AWS regions need Azure region pairing and data-residency review; list each region in the assessment |
| AWS Organizations member account | Only this account was inventoried; other accounts, SCPs, and cross-account roles are out of scope until assessed separately |
| Non-CloudFormation IaC (Terraform, console, other) | IaC is hand-authored on the manual path; Phase 3a only converts CloudFormation, SAM, and CDK synth output |
