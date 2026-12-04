# Output Schemas

Phase 1 writes exactly these files to `outputs/aws-migration-artifacts/`:

| File | Purpose |
|---|---|
| `aws-inventory.json` | Every discovered resource, including types with no automated path |
| `dependency-graph.json` | Resource nodes and labelled dependency edges |
| `assessment-report.md` | Complexity, risks, data-migration needs, current-state diagram (see `migration-assessment` skill) |
| `unmapped-resources.md` | Resources routed to the manual-migration checklist |

## 1. aws-inventory.json

```json
{
  "aws_account_id": "123456789012",
  "aws_region": "us-east-1",
  "aws_regions_scanned": ["us-east-1", "eu-west-1"],
  "scope": "single-account",
  "discovery_timestamp": "2026-01-01T00:00:00Z",
  "iac_sources": [
    {"type": "sam", "path": "source-app/app-code/template.yaml", "stack_name": "file-service", "migration_path": "automated"},
    {"type": "console", "path": "", "migration_path": "manual", "note": "iot-sensor-01 has no template"}
  ],
  "coverage": {
    "tagging_api_resource_count": 3,
    "inventoried_count": 3,
    "excluded": [],
    "enumeration_gaps": []
  },
  "summary": {
    "total_resources": 3,
    "service_count": 3,
    "unmapped_count": 1,
    "estimated_complexity": "MEDIUM",
    "estimated_effort_weeks": 4
  },
  "services": {
    "lambda": {
      "service_type": "AWS::Lambda::Function",
      "count": 1,
      "resources": [
        {
          "arn": "arn:aws:lambda:us-east-1:123456789012:function:upload-processor",
          "name": "upload-processor",
          "resource_type": "AWS::Lambda::Function",
          "region": "us-east-1",
          "discovery_source": "cloudcontrol",
          "iac_source": "sam:file-service",
          "runtime": "python3.11",
          "memory_mb": 512,
          "timeout_s": 30,
          "handler": "app.handler",
          "source_path": "source-app/app-code/lambda/upload/",
          "environment_variables": ["BUCKET_NAME", "TABLE_NAME"],
          "layers": [],
          "triggers": [{"source": "API Gateway", "event": "POST /upload"}],
          "vpc_config": {"subnet_ids": [], "security_group_ids": []},
          "dependencies": ["prod-uploads-bucket"],
          "tags": {"Environment": "production", "Application": "file-service"},
          "criticality": "HIGH",
          "monthly_cost_usd": 12.50,
          "iam_role": {
            "arn": "arn:aws:iam::123456789012:role/upload-processor-role",
            "permissions": {"s3": ["GetObject", "PutObject"], "dynamodb": ["GetItem", "PutItem"]}
          }
        }
      ]
    },
    "s3": {
      "service_type": "AWS::S3::Bucket",
      "count": 1,
      "resources": [
        {
          "arn": "arn:aws:s3:::prod-uploads-bucket",
          "name": "prod-uploads-bucket",
          "resource_type": "AWS::S3::Bucket",
          "region": "us-east-1",
          "discovery_source": "cloudcontrol",
          "iac_source": "sam:file-service",
          "versioning_enabled": true,
          "public_access_blocked": true,
          "lifecycle_policies": [{"id": "move-to-cold", "transition_days": 90, "storage_class": "GLACIER"}],
          "encryption": {"type": "SSE-S3"},
          "data_size_gb": 120,
          "dependencies": [],
          "used_by": ["upload-processor"],
          "criticality": "HIGH",
          "monthly_cost_usd": 8.00
        }
      ]
    },
    "iot": {
      "service_type": "AWS::IoT::Thing",
      "count": 1,
      "resources": [
        {
          "arn": "arn:aws:iot:eu-west-1:123456789012:thing/iot-sensor-01",
          "name": "iot-sensor-01",
          "resource_type": "AWS::IoT::Thing",
          "region": "eu-west-1",
          "discovery_source": "tagging-api",
          "iac_source": "console",
          "dependencies": [],
          "used_by": [],
          "criticality": "MEDIUM"
        }
      ]
    }
  },
  "unmapped_resources": [
    {
      "resource_type": "AWS::IoT::Thing",
      "arn": "arn:aws:iot:eu-west-1:123456789012:thing/iot-sensor-01",
      "region": "eu-west-1",
      "reason": "tier-manual",
      "manual_checklist": "skills/migration-assessment/references/manual-migration-checklist.md"
    }
  ],
  "implicit_dependencies": [
    {
      "service": "AWS::SecretsManager::Secret",
      "note": "Referenced in lambda/upload/app.py via boto3 secretsmanager client — not declared in template.yaml"
    }
  ]
}
```

**Executable contract:** run `scripts/validate-inventory.sh` or `scripts/validate-inventory.ps1` and require exit code 0 before handing the inventory downstream. The script's `--help` lists every check. In short:

* Top level: non-blank `discovery_timestamp`, `aws_account_id`, `aws_region` (primary region); `aws_regions_scanned` is a non-empty array that contains `aws_region`. Every resource `region` is in `aws_regions_scanned`, or is `global` for global services (IAM, Route 53, CloudFront, Organizations).
* `scope`: `single-account` or `organization` (then `organization_id` is required). One inventory always covers one account; see [account-scope.md](account-scope.md).
* `iac_sources`: at least one entry. `type` is `cloudformation`, `sam`, `cdk-synth`, `terraform`, `console`, or `other`. Only `cloudformation`, `sam`, and `cdk-synth` may use `migration_path: automated`; everything else is `manual`. Per resource, `iac_source` names the stack (`<type>:<stack>`) or `console`.
* `services`: keyed by lowercase service name. Unknown services are accepted; never drop or force-fit them. `service_type` and per-resource `resource_type` use the CloudFormation type (`AWS::<Service>::<Type>`) when one exists. `count` equals the `resources` length. `discovery_source` is `cloudcontrol`, `aws-api`, or `tagging-api`.
* `unmapped_resources`: array (may be `[]`). Each entry also appears in `services` (matched by `arn`) and has `resource_type`, `arn`, `region`, `reason` (`not-in-catalogue` when `lookup-service` exits 3, `tier-manual` when the catalogue tier is `manual`, `no-azure-equivalent`), and `manual_checklist` set to `skills/migration-assessment/references/manual-migration-checklist.md`.
* `coverage`: `inventoried_count` + `excluded` length equals `tagging_api_resource_count` (ARNs returned by `resourcegroupstaggingapi get-resources` across every scanned region); `excluded` entries carry `arn` and `reason`; `enumeration_gaps` must be empty. A non-empty gap list means Phase 1 is `BLOCKED`, and the inventory is not written.
* When `skills/aws-to-azure-mapping/references/service-catalogue.json` exists, every resource whose service prefix is missing from it, or whose tier is `manual`, must be listed in `unmapped_resources`.

Structural validation does not prove functional parity; still perform the validation checklist and dependency review.

**JSON key naming rules:** snake_case for all keys, exactly as above (`arn`, `name`, `region`, `resource_type`). Lowercase service keys (`lambda`, `rds`, `s3`). Boolean fields: `multi_az`, `encryption_enabled`, `versioning_enabled`. Record `data_size_gb` (or `item_count`) for data stores when the API returns it.

## 2. dependency-graph.json

```json
{
  "nodes": [
    {"id": "upload-processor", "arn": "arn:aws:lambda:us-east-1:123456789012:function:upload-processor", "resource_type": "AWS::Lambda::Function", "region": "us-east-1"},
    {"id": "prod-uploads-bucket", "arn": "arn:aws:s3:::prod-uploads-bucket", "resource_type": "AWS::S3::Bucket", "region": "us-east-1"}
  ],
  "edges": [
    {"source": "upload-processor", "target": "prod-uploads-bucket", "relationship": "writes", "criticality": "HIGH", "migration_order": 2, "potential_issues": "IAM permission mapping", "notes": "File storage"}
  ]
}
```

Every `source` and `target` is a node `id`. `relationship` uses the verb vocabulary in [dependency-analysis.md](dependency-analysis.md). Every edge implies the reverse `used_by` entry on the target resource in `aws-inventory.json`.

## 3. unmapped-resources.md

Always written, even when empty (then the table is replaced by `None. Every discovered resource has a catalogued automated or partial path.`).

```markdown
# Unmapped AWS Resources

Account: 123456789012 · Regions scanned: us-east-1, eu-west-1 · Generated: 2026-01-01T00:00:00Z

Each row follows the [manual-migration checklist](../../skills/migration-assessment/references/manual-migration-checklist.md).

| Resource type | ARN | Region | Reason | Catalogue tier | Azure target (catalogue) | Notes |
|---|---|---|---|---|---|---|
| AWS::IoT::Thing | arn:aws:iot:eu-west-1:123456789012:thing/iot-sensor-01 | eu-west-1 | tier-manual | manual | Azure IoT Hub | Console-created |
```

Rows match `unmapped_resources` in `aws-inventory.json` one to one. Add a section for non-automated IaC sources (`terraform`, `console`, `other`) listing the affected stacks or resources.

## 4. Current-state diagram (inside assessment-report.md)

Place under `## Current-State Architecture` in `assessment-report.md`:

```mermaid
graph TB
    subgraph "API Layer"
        AG[API Gateway]
    end
    subgraph "Compute"
        L1[upload-processor Lambda]
    end
    subgraph "Storage"
        S3[S3 prod-uploads-bucket]
    end
    AG -->|calls| L1
    L1 -->|writes| S3
```

Use `graph TB` or `graph TD`, `subgraph` per logical group, and label every edge with the relationship verb. Show each scanned region as an outer subgraph when more than one region is in use.

## 5. IAM documentation (inline in aws-inventory.json)

For every Lambda, ECS task, or EC2 instance, include an `iam_role` block. Capture inline policies from `iam get-account-authorization-details` (Cloud Control cannot list them).

```json
{
  "iam_role": {
    "arn": "arn:aws:iam::123456789012:role/my-lambda-role",
    "permissions": {
      "s3": ["GetObject", "PutObject"],
      "dynamodb": ["GetItem", "PutItem", "Query"],
      "secretsmanager": ["GetSecretValue"]
    },
    "inline_policies": ["upload-extra"],
    "external_account_permissions": [],
    "cross_service_permissions": ["sns:Publish"]
  }
}
```

**Secrets rules:** never capture secret values (no `secretsmanager get-secret-value`, no `ssm get-parameter --with-decryption`). Record names, which resource reads them, rotation policy, and whether a CMK encrypts them.
