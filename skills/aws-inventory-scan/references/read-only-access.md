# Read-Only AWS Access for Discovery

Phase 1 must never change the source account. That guarantee comes from AWS IAM, not from the client: the MCP proxy's `--read-only` flag only hides tools that lack the `readOnlyHint=true` annotation; it is a client-side filter, not a security boundary, and it can hide the AWS MCP Server's general API tool (`aws___run_script`) that discovery depends on. The plugin therefore starts `aws-mcp` without that flag and requires a read-only IAM principal.

## Required principal

Create a dedicated role (or IAM Identity Center permission set) used only for migration discovery, and point the `AWS_PROFILE` used by `aws-mcp` at it.

1. Attach the AWS managed policy `ReadOnlyAccess` (`arn:aws:iam::aws:policy/ReadOnlyAccess`). It covers the list, describe, and get calls discovery needs, including Cloud Control `ListResources` and `GetResource` and the tagging API.
2. Attach this inline policy so the principal cannot read application data or secret values, even though `ReadOnlyAccess` would otherwise allow some of them. Discovery needs configuration and metadata, never data.

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "DenyDataPlaneAndSecretReads",
      "Effect": "Deny",
      "Action": [
        "s3:GetObject",
        "s3:GetObjectVersion",
        "dynamodb:GetItem",
        "dynamodb:BatchGetItem",
        "dynamodb:Query",
        "dynamodb:Scan",
        "secretsmanager:GetSecretValue",
        "ssm:GetParameter",
        "ssm:GetParameters",
        "ssm:GetParametersByPath",
        "kms:Decrypt",
        "sqs:ReceiveMessage",
        "kinesis:GetRecords",
        "logs:GetLogEvents",
        "logs:FilterLogEvents"
      ],
      "Resource": "*"
    }
  ]
}
```

3. Optional, for organizations that use SCPs: allow AWS MCP Server traffic only for this role by denying `*` when `aws:CalledViaAWSMCP` equals `aws-mcp.amazonaws.com` and `aws:PrincipalArn` is not the discovery role. See [Identity-based policy examples for AWS MCP Server](https://docs.aws.amazon.com/agent-toolkit/latest/userguide/security_iam_id-based-policy-examples.html) and [Understanding IAM for managed AWS MCP servers](https://aws.amazon.com/blogs/security/understanding-iam-for-managed-aws-mcp-servers/).

Do not use an administrator, `PowerUserAccess`, or a principal with any `*:Create*`, `*:Put*`, `*:Update*`, `*:Delete*`, or `*:Tag*` permission.

## Preflight write check (Phase 1, step 1)

After `sts get-caller-identity`, convert an assumed-role ARN (`arn:aws:sts::<acct>:assumed-role/<role>/<session>`) to the role ARN (`arn:aws:iam::<acct>:role/<role>`; Identity Center roles live under the `aws-reserved/sso.amazonaws.com/` path, so read it with `iam get-role --role-name <role>`). Then simulate a representative set of write actions:

```text
aws iam simulate-principal-policy --policy-source-arn <role-or-user-arn> \
  --action-names s3:CreateBucket ec2:RunInstances iam:CreateRole lambda:UpdateFunctionCode dynamodb:DeleteTable cloudformation:CreateStack \
  --query "EvaluationResults[].[EvalActionName,EvalDecision]"
```

| Result | Action |
|---|---|
| Every decision is `implicitDeny` or `explicitDeny` | Record `read_only_verified: true` in the assessment and continue |
| Any decision is `allowed` | Stop Phase 1 as `BLOCKED`: "aws-mcp principal can write (<actions>); use a ReadOnlyAccess discovery role". Write no outputs |
| The simulation call itself is denied or unavailable | Continue, record `read_only_verified: false` and the reason as a risk in `assessment-report.md`; the orchestrator shows it to the user before Phase 2 |

## Tool names

The AWS MCP Server exposes its API through `aws___run_script` (Python with AWS SDK access; poll long tasks with `aws___get_tasks`), and some server versions also expose `aws___call_aws` (single AWS CLI-style call). Use whichever the server lists; both run with the profile's IAM permissions. `aws___list_regions` and the documentation tools are knowledge tools. Source: [Understanding the MCP Server tools](https://docs.aws.amazon.com/agent-toolkit/latest/userguide/understanding-mcp-server-tools.html).
