# AWS Services Catalogue

Scan ALL of the following service categories in every scanned region. This list is a minimum: every other resource found (for example through the tagging API baseline) is also recorded in `aws-inventory.json`, and anything unknown to the service catalogue or tiered `manual` is listed in `unmapped_resources`. Nothing is dropped or force-fitted.

**Compute:**
- AWS Lambda (functions, layers, event source mappings)
- Amazon ECS (clusters, services, task definitions)
- Amazon EKS (clusters, node groups, add-ons)
- Amazon EC2 (instances, AMIs, security groups, key pairs)
- AWS Elastic Beanstalk (environments, configurations)

**Storage:**
- Amazon S3 (buckets, versioning, lifecycle policies, replication rules)
- Amazon EBS (volumes, snapshots)
- Amazon Glacier / S3 Glacier (archives, vaults)

**Database:**
- Amazon RDS (instances, clusters, read replicas, parameter groups)
- Amazon DynamoDB (tables, GSIs, streams, TTL, backup policies)
- Amazon ElastiCache (clusters, replication groups, parameter groups)

**Networking:**
- Amazon VPC (VPCs, subnets, route tables, internet gateways, NAT gateways)
- AWS Direct Connect (connections, virtual interfaces)
- Amazon Route 53 (hosted zones, record sets)
- Elastic Load Balancing (ALB, NLB, Classic LB — listeners, target groups, rules)
- AWS VPN (customer gateways, virtual private gateways, VPN connections)

**Messaging & Events:**
- Amazon SQS (queues, FIFO queues, DLQs, visibility timeout, message retention)
- Amazon SNS (topics, subscriptions, delivery policies)
- Amazon EventBridge (event buses, rules, targets, schedules)
- AWS Kinesis (data streams, Firehose delivery streams, analytics applications)

**Security & Access:**
- AWS IAM (roles, policies, users, groups, permission boundaries)
- AWS Secrets Manager (secrets, rotation policies)
- AWS Systems Manager Parameter Store (parameters, SecureString entries)
- AWS KMS (keys, key policies, grants, aliases)
- AWS Certificate Manager (certificates, renewal status)

**Integration & API:**
- Amazon API Gateway (REST APIs, HTTP APIs, WebSocket APIs, stages, authorizers)
- AWS AppSync (GraphQL APIs, data sources, resolvers)
- AWS Step Functions (state machines, execution history)

**Monitoring & Logging:**
- Amazon CloudWatch (log groups, log retention, dashboards, alarms, metric filters)
- AWS CloudTrail (trails, S3 destination, event selectors)
- AWS X-Ray (sampling rules, groups, service maps)

**Infrastructure as Code:**
- AWS CloudFormation (stacks, stack sets, change sets, template bodies)
- AWS CDK (identify CDK-managed stacks via `aws:cdk:path` tag)

## Discovery source per item

The service catalogue (`skills/aws-to-azure-mapping/references/service-catalogue.json`) is the source of truth: its `discovery` field (`cloudcontrol` or `aws-api`) and `discovery_api` field name the read-only call for each service and resource type. Query it with `skills/aws-to-azure-mapping/scripts/lookup-service.sh <AWS::Service::Type>` (or `lookup-service.ps1 -ResourceType <type>`). The table below is a quick reference for this minimum list only; when it disagrees with the catalogue, the catalogue wins.

Make every call through the `aws-mcp` server's API tool (`aws___run_script`, or `aws___call_aws` where the server exposes it), always with an explicit region:

* `discovery: cloudcontrol` → `aws cloudcontrol list-resources --type-name <type> --region <r>`, then `get-resource` for details. Child types need the parent identifier in `--resource-model`.
* `discovery: aws-api` → the call in `discovery_api`.
* Record the source per resource in `discovery_source`: `cloudcontrol`, `aws-api`, or `tagging-api` (found only through the tagging baseline).

| Catalogue item | Cloud Control List | Read-only discovery call |
|---|---|---|
| Account ID / enabled regions | No | `sts get-caller-identity`; `aws___list_regions` (or `account list-regions`) |
| Tagged baseline, CDK stacks (`aws:cdk:path`) | No | `resourcegroupstaggingapi get-resources` |
| Organization membership | No | `organizations describe-organization` (AccessDenied is allowed; see [account-scope.md](account-scope.md)) |
| EC2 AMIs | No | `ec2 describe-images --owners self` |
| EBS snapshots | No | `ec2 describe-snapshots --owner-ids self` |
| Glacier vaults / archives | No | `glacier list-vaults --account-id -`; archives: note count only (inventory retrieval is an async job; route to manual) |
| ElastiCache clusters, replication groups | No | `elasticache describe-cache-clusters`, `describe-replication-groups` |
| Direct Connect connections, VIFs | No | `directconnect describe-connections`, `describe-virtual-interfaces` |
| Route 53 record sets | No | `route53 list-resource-record-sets --hosted-zone-id <id>` |
| Classic Load Balancers | No | `elb describe-load-balancers` |
| Kinesis Analytics (v1) applications | No | `kinesisanalytics list-applications` |
| IAM inline policies, permission boundaries | No | `iam get-account-authorization-details` |
| KMS grants | No | `kms list-grants --key-id <id>` |
| ACM certificates, renewal status | No | `acm list-certificates`, `acm describe-certificate` |
| API Gateway v2 stages | No | `apigatewayv2 get-stages --api-id <id>` |
| AppSync GraphQL APIs | No | `appsync list-graphql-apis` (then Cloud Control for data sources/resolvers with `ApiId`) |
| DocumentDB clusters | No | `docdb describe-db-clusters` |
| Step Functions executions | No | `stepfunctions list-executions --state-machine-arn <arn>` |
| X-Ray service map | No | `xray get-service-graph --start-time <t> --end-time <t>` |
| CloudFormation change sets, templates | No | `cloudformation list-change-sets`, `cloudformation get-template` |
| All other catalogue items | Yes | `cloudcontrol list-resources`, then `get-resource` |

Never read secret values (`secretsmanager get-secret-value`, SecureString `ssm get-parameter --with-decryption`). Never call a create, update, delete, put, or tag API; the discovery role is read-only in IAM (`read-only-access.md`), and the agent must not try to work around a denied call.
