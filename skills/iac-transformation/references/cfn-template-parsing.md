# Reading CloudFormation and SAM Templates

Reference for steps 1 and 2 of `skills/iac-transformation/SKILL.md`.

## Parsing

JSON templates can be listed directly:

```bash
jq -r '.Resources | to_entries[] | "\(.key)\t\(.value.Type)"' source-app/app-code/template.json
```

YAML templates use short-form tags (`!Ref`, `!GetAtt`, `!Sub`, ...) that plain YAML loaders reject. Read the file directly, or use a loader that turns each tag into its long form. A read-only Python 3 example (needs PyYAML):

```python
import sys, yaml

class CfnLoader(yaml.SafeLoader):
    pass

def construct_tag(loader, suffix, node):
    name = 'Ref' if suffix == 'Ref' else f'Fn::{suffix}'
    if isinstance(node, yaml.ScalarNode):
        value = loader.construct_scalar(node)
        if suffix == 'GetAtt':
            value = value.split('.', 1)
    elif isinstance(node, yaml.SequenceNode):
        value = loader.construct_sequence(node, deep=True)
    else:
        value = loader.construct_mapping(node, deep=True)
    return {name: value}

CfnLoader.add_multi_constructor('!', construct_tag)
with open(sys.argv[1]) as f:
    template = yaml.load(f, Loader=CfnLoader)
for logical_id, res in template.get('Resources', {}).items():
    print(f"{logical_id}\t{res['Type']}")
```

If neither `jq` nor Python is available, read the template as text. Listing every resource is the agent's responsibility, not the tool's.

## SAM expansion

When the template declares `Transform: AWS::Serverless-2016-10-31`, merge `Globals` into each resource first (resource values win), then expand each SAM type into the CloudFormation types it generates and look those up:

| SAM type | Generated CloudFormation types |
|---|---|
| `AWS::Serverless::Function` | `AWS::Lambda::Function`, `AWS::IAM::Role` (unless `Role` is set), plus per event below; `AutoPublishAlias` adds `AWS::Lambda::Version` and `AWS::Lambda::Alias` |
| Event `Api` | Implicit `AWS::ApiGateway::RestApi` (`ServerlessRestApi`), `Deployment`, `Stage`, and `AWS::Lambda::Permission` |
| Event `HttpApi` | Implicit `AWS::ApiGatewayV2::Api` (`ServerlessHttpApi`), `Stage`, and `AWS::Lambda::Permission` |
| Events `SQS`, `Kinesis`, `DynamoDB`, `MSK`, `MQ` | `AWS::Lambda::EventSourceMapping` |
| Event `S3` | Bucket notification configuration and `AWS::Lambda::Permission` |
| Event `SNS` | `AWS::SNS::Subscription` and `AWS::Lambda::Permission` |
| Events `Schedule`, `CloudWatchEvent`, `EventBridgeRule` | `AWS::Events::Rule` and `AWS::Lambda::Permission` |
| Event `ScheduleV2` | `AWS::Scheduler::Schedule` |
| `AWS::Serverless::Api` | `AWS::ApiGateway::RestApi`, `Deployment`, `Stage` |
| `AWS::Serverless::HttpApi` | `AWS::ApiGatewayV2::Api`, `Stage` |
| `AWS::Serverless::SimpleTable` | `AWS::DynamoDB::Table` |
| `AWS::Serverless::StateMachine` | `AWS::StepFunctions::StateMachine` and `AWS::IAM::Role` |
| `AWS::Serverless::LayerVersion` | `AWS::Lambda::LayerVersion` |
| `AWS::Serverless::GraphQLApi` | `AWS::AppSync::*` |
| `AWS::Serverless::Connector` | IAM policies (folded into role assignments) |
| `AWS::Serverless::Application` | Nested stack from the Serverless Application Repository: manual item |

`DeploymentPreference` (CodeDeploy traffic shifting) has no Bicep equivalent; record it as a note for Phases 3c and 3d.

## Nested stacks and exports

- `AWS::CloudFormation::Stack` whose child template is available locally: parse the child and flatten its resources into the same ledger, prefixing logical IDs with the parent logical ID.
- Child template only in S3 or unavailable: ledger status `manual` plus an open question naming the stack.
- `Outputs.Export` consumed through `Fn::ImportValue` in another stack: the owning group outputs the value; the consumer uses an `existing` lookup (see `skills/module-organization/steps/04-group-assignment.md`).

## Folded types

These types do not become standalone Azure resources. Fold them into the resource they configure and mark the ledger row `folded` with the target. If the catalogue lookup for one of them returns a different, explicit `azure_target`, follow the catalogue.

| CloudFormation type | Folded into |
|---|---|
| `AWS::IAM::Role` attached to a compute resource | System-assigned managed identity on that resource (user-assigned identity in `security` when shared) |
| `AWS::IAM::Policy`, `AWS::IAM::ManagedPolicy`, inline role policies | RBAC role assignments on the target resources, least-privilege built-in roles per `skills/azure-auth-patterns/SKILL.md` |
| `AWS::Lambda::Permission` | API Management backend or the trigger binding; no Azure resource |
| `AWS::Lambda::EventSourceMapping` | Function trigger binding (Phase 3b) plus the connection app settings on the Function App |
| `AWS::Lambda::Version`, `AWS::Lambda::Alias` | `not-needed` (Functions deploy by package; slots exist only on Premium and App Service plans) |
| `AWS::Lambda::LayerVersion` | `not-needed` for Bicep; dependencies move into the function package (Phase 3b) |
| `AWS::ApiGateway::Resource`, `Method`, `Model`, `RequestValidator`, `Deployment`, `Stage`, `UsagePlan`, `ApiKey`, `Authorizer` | Operations, products, subscriptions, and policies on the API Management service (see [api-gateway-to-apim.md](api-gateway-to-apim.md)) |
| `AWS::ApiGatewayV2::Route`, `Integration`, `Stage`, `Authorizer` | Operations, backend, and policies on the API Management service |
| `AWS::ApiGateway::Account` | `not-needed` (APIM diagnostics go to Application Insights) |
| `AWS::Logs::LogGroup` | Diagnostic settings to the Log Analytics workspace in `monitoring`; retention becomes `logRetentionDays` |
| `AWS::S3::BucketPolicy`, `AWS::SQS::QueuePolicy`, `AWS::SNS::TopicPolicy` | RBAC role assignments and network rules on the target |
| `AWS::EC2::SecurityGroupIngress`, `AWS::EC2::SecurityGroupEgress` | Rules on the NSG in `networking` |
| `AWS::SNS::Subscription` | Service Bus topic subscription or Event Grid event subscription, matching the SNS scenario |
| `AWS::CDK::Metadata`, `AWS::CloudFormation::WaitCondition`, `AWS::CloudFormation::WaitConditionHandle` | `not-needed` |
| `Custom::*`, `AWS::CloudFormation::CustomResource`, `Fn::Transform` macros | `manual` (may become a deployment script or a Function; a human decides) |

## Other IaC sources

- AWS CDK: work from `cdk.out/<Stack>.template.json` that the user produced with `cdk synth`. Never run `cdk synth` yourself (it executes project code). Ignore `AssetParameters*` and `BootstrapVersion` parameters; asset contents are handled by Phase 3b. CDK logical IDs carry hash suffixes; use the `aws:cdk:path` metadata for readable ledger names.
- Serverless Framework: work from `.serverless/cloudformation-template-update-stack.json` produced by `serverless package`.
- Terraform, Pulumi, or no template: no automated conversion. Use `aws-inventory.json` (next section) and list everything else as manual.

## Live-only resources

A resource in `outputs/aws-migration-artifacts/aws-inventory.json` with no matching logical ID in any template (created in the console, by another stack, or by an unsupported IaC tool) is still in scope:

1. Resolve its type with `lookup-service` like any other resource.
2. If `full` or `partial` and the design document includes it, generate it from the inventory attributes and the design, and mark the ledger row `live-only`.
3. If `manual` or unknown, mark it `manual`.

Match inventory entries to template resources by physical ID, ARN, or name. When unsure, record an open question instead of generating a duplicate.
