# CloudFormation to Bicep Syntax Mapping

Template-level and intrinsic-function equivalents used when converting a CloudFormation or SAM template into `main.<group>.bicep` files. Resource-type mapping is not here: resolve each `AWS::*` type with `skills/aws-to-azure-mapping/scripts/lookup-service.*` and [aws-to-avm-module-mapping.md](aws-to-avm-module-mapping.md).

## Template sections

| CloudFormation | Bicep | Notes |
|---|---|---|
| `AWSTemplateFormatVersion`, `Description`, `Metadata` | Removed (keep the description in the file header comment) | Not needed in Bicep |
| `Transform: AWS::Serverless-2016-10-31` | Expand SAM resources first | See `skills/iac-transformation/references/cfn-template-parsing.md` |
| `Globals` (SAM) | Merge into each function before conversion | Function-level values win |
| `Parameters` | `param` in the group file that uses it, plus a value in each `parameters/<env>/<group>.bicepparam` | Only if the value differs by environment or deployment; otherwise a `var` |
| Parameter `NoEcho: true` | `@secure() param` with no value in `.bicepparam` | Secret supplied at deploy time or from Key Vault |
| Parameter `AllowedValues` / `MinLength` / `MaxLength` / `MinValue` / `MaxValue` | `@allowed` / `@minLength` / `@maxLength` / `@minValue` / `@maxValue` | Keep the constraint |
| `Mappings` + `Fn::FindInMap` | `var` object literal and indexing (`regionMap[location].ami`) | Re-key AWS regions to Azure regions |
| `Conditions` | `var isProd = environment == 'prod'` | Conditions keyed on AWS pseudo parameters need re-expression |
| Resource `Condition` | `module x '...' = if (isProd) { ... }` | Outputs that read it need the `?` safe-dereference operator |
| `Resources` | AVM `module` calls (raw `resource` only when no AVM module exists) | One group file per group, see [steps/04-group-assignment.md](../steps/04-group-assignment.md) |
| `DependsOn` | Implicit dependencies via symbolic references | Use `dependsOn` only inside one group file; never across group files |
| `DeletionPolicy: Retain` / `UpdateReplacePolicy: Retain` | AVM `lock: { kind: 'CanNotDelete' }` for prod data resources | Record in the README |
| `Outputs` | `output` | Every group file also outputs `resourceGroupName` |
| `Outputs.Export` + `Fn::ImportValue` (cross-stack) | Owning group emits an `output`; the consuming group declares an `existing` resource with the same naming formula | Never pass module outputs across group files |
| `AWS::CloudFormation::Stack` (nested stack) | Flatten the child template's resources into the parent's groups | Child template must be available locally; otherwise an open question |

## Intrinsic functions and pseudo parameters

| CloudFormation | Bicep | Notes |
|---|---|---|
| `!Ref <Parameter>` | `paramName` | |
| `!Ref <Resource>` | `module.outputs.name` or `module.outputs.resourceId` | Depends on what the AWS type returns for `Ref` |
| `!GetAtt Resource.Attr` | `module.outputs.<output>` (or `existingRes.properties.<prop>`) | Check the AVM module's outputs |
| `!Sub '${Var}text'` | `'${varName}text'` | Bicep string interpolation |
| `!Join ['', [a, b]]` | `'${a}${b}'` or `join([a, b], '')` | |
| `!Split [',', s]` | `split(s, ',')` | |
| `!Select [i, list]` | `list[i]` | |
| `!If [cond, a, b]` | `cond ? a : b` | |
| `!Equals [a, b]` / `!And` / `!Or` / `!Not` | `a == b` / `&&` / `\|\|` / `!` | |
| `!Base64 s` | `base64(s)` | |
| `!Cidr [block, count, bits]` | `cidrSubnet(block, newPrefixLength, index)` | Recompute prefix lengths for Azure subnets |
| `!GetAZs` | `availabilityZones` parameter (`[1, 2, 3]`) | Zone support varies by region and SKU |
| `AWS::Region` | `location` parameter | Azure region comes from the orchestrator; never default it |
| `AWS::AccountId` | `subscription().subscriptionId` | |
| `AWS::StackName` | `workload` parameter | |
| `AWS::Partition`, `AWS::URLSuffix` | `az.environment()` properties | Only if a URL is built from them |
| `AWS::NoValue` | `null` (or omit the property) | |
| `Fn::Transform` (macros), custom resources (`Custom::*`, `AWS::CloudFormation::CustomResource`) | No equivalent | Manual item in the README; may become a deployment script or Function |
