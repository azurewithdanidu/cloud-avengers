# Container Mapping Reference

Verified against Microsoft Learn on 2026-12-04. AVM module paths verified in the MCR registry (`mcr.microsoft.com/v2/bicep/avm/res/<path>/tags/list`) on the same date; resolve versions with `resolve-avm-version`.

## Service Mapping

| AWS | Azure default | Alternatives | AVM module |
|---|---|---|---|
| ECS cluster (Fargate or EC2 launch type) | Container Apps environment | AKS cluster | `avm/res/app/managed-environment` |
| ECS service + task definition | Container app | AKS Deployment + Service | `avm/res/app/container-app` |
| ECS scheduled task / run-task | Container Apps job (schedule or manual trigger) | Kubernetes CronJob | `avm/res/app/job` (check availability with `resolve-avm-version`) |
| AWS Fargate (for EKS pods) | AKS virtual nodes (Azure Container Instances) | Container Apps | `avm/res/container-service/managed-cluster` |
| EKS cluster + managed node groups | AKS (Automatic or Standard) + node pools | Container Apps when no Kubernetes API use | `avm/res/container-service/managed-cluster` |
| ECR repository | Azure Container Registry repository (in one registry) | | `avm/res/container-registry/registry` |
| App Runner service | Container app (external ingress) | App Service for Linux containers | `avm/res/app/container-app` or `avm/res/web/site` |
| ECS Service Connect / Cloud Map | Container Apps built-in service discovery (optional Dapr) | Istio add-on on AKS | none |
| ECS task role / EKS IRSA | User-assigned managed identity (+ AKS workload identity) | | `avm/res/managed-identity/user-assigned-identity` |

## Decision Rules (first match wins)

| # | Condition found in the inventory or source | Target |
|---|---|---|
| 1 | EKS workload uses CRDs, operators, DaemonSets, privileged pods, host networking, or service mesh policies | AKS |
| 2 | Windows containers or node-level OS tuning required | AKS |
| 3 | EKS cluster where Helm charts are the deployment unit and the team operates Kubernetes | AKS (AKS Automatic unless node control is needed) |
| 4 | ECS service, Fargate task, or App Runner service with HTTP or TCP ingress | Container Apps |
| 5 | ECS scheduled task, batch run-task, or queue worker | Container Apps job, or a container app with a KEDA scale rule |
| 6 | Simple single-container web app with deployment slots or App Service features needed | App Service (Linux container) |
| 7 | Anything else | Container Apps; record "default" as the reason |

## ECS Task Definition to Container App

| ECS property | Container Apps property | Notes |
|---|---|---|
| `containerDefinitions[].image` | `template.containers[].image` | Rewrite registry host from `<acct>.dkr.ecr.<region>.amazonaws.com` to `<acr>.azurecr.io` |
| `cpu`, `memory` (task or container) | `resources.cpu`, `resources.memory` | Consumption profile allows fixed CPU and memory pairs (memory = 2 x CPU in Gi); round up to the nearest allowed pair or use a dedicated workload profile |
| `portMappings[].containerPort` | `ingress.targetPort` | One ingress port per app; extra ports via `additionalPortMappings` |
| `environment[]` | `env[]` | |
| `secrets[]` (Secrets Manager / SSM ARNs) | `secrets[]` with Key Vault reference + `env[].secretRef` | Identity needs `Key Vault Secrets User` |
| `healthCheck` | `probes[]` (liveness, readiness, startup) | HTTP probes preferred; command probes are not supported in Container Apps |
| `taskRoleArn` | User-assigned identity on the app | Map IAM actions to RBAC roles |
| `executionRoleArn` | Identity used for registry pull (`registries[].identity`) | `AcrPull` on the registry |
| `logConfiguration` (awslogs) | Environment `appLogsConfiguration` to Log Analytics | |
| ECS service `desiredCount`, Application Auto Scaling | `scale.minReplicas`, `scale.maxReplicas`, `scale.rules[]` | HTTP, CPU, memory, or KEDA (SQS becomes Service Bus scaler) |
| `networkMode: awsvpc`, subnets, security groups | Environment `vnetConfiguration.infrastructureSubnetId` | Subnet sizing and NSGs per `networking-migration` |
| ALB target group + listener rules | `ingress.external`, custom domains, path routing via Application Gateway or API Management | |

## EKS to AKS Checklist

| EKS item | AKS action |
|---|---|
| IRSA (`eks.amazonaws.com/role-arn` annotation) | Workload identity: federated credential on a user-assigned identity; annotate the service account with `azure.workload.identity/client-id` |
| AWS Load Balancer Controller ingress | Application Gateway for Containers or the application routing add-on (managed NGINX) |
| EBS CSI storage classes (`gp2`, `gp3`) | Azure Disk CSI (`managed-csi`, `managed-csi-premium`) |
| EFS CSI | Azure Files CSI or Azure NetApp Files |
| Cluster Autoscaler / Karpenter | AKS cluster autoscaler or node auto-provisioning |
| CloudWatch Container Insights | Azure Monitor Container insights + managed Prometheus |
| aws-auth ConfigMap | Microsoft Entra ID integration with Azure RBAC for Kubernetes |

## Image Migration (Phase 3d only)

```bash
# ECR token is valid for 12 hours; user name is AWS.
ECR_PASS=$(aws ecr get-login-password --region <aws-region>)
az acr import --name <acr-name> \
  --source <aws-account-id>.dkr.ecr.<aws-region>.amazonaws.com/<repo>:<tag> \
  --image <repo>:<tag> --username AWS --password "$ECR_PASS"
```

Import by digest (`<repo>@sha256:<digest>`) when tags are mutable. A network-restricted ACR must allow trusted services for import to work.

## Pitfalls

- Container Apps Consumption profile limits CPU and memory per replica; large ECS tasks need a dedicated workload profile.
- Container Apps exposes one primary ingress port; multi-port ECS tasks need `additionalPortMappings` or separate apps.
- ECS sidecars that rely on `links` or shared `localhost` work in Container Apps (containers in one app share network), but `dependsOn` ordering is not supported; use init containers.
- ECR lifecycle policies and image scanning settings do not migrate; configure ACR retention and Defender for Containers.
- App Runner auto-deploy from source has no direct equivalent; the generated GitHub Actions workflow (Phase 3c) builds and deploys.
- ALB Cognito authentication actions become Container Apps built-in authentication with Microsoft Entra External ID (maintainer decision for Cognito).

## Sources

- Compute comparison (ECS, Fargate, EKS, ECR, App Runner): https://learn.microsoft.com/azure/architecture/aws-professional/compute
- EKS to AKS guidance: https://learn.microsoft.com/azure/architecture/aws-professional/eks-to-aks/
- Migrate compute from AWS (scenarios): https://learn.microsoft.com/azure/migration/migrate-compute-from-aws
- Container Apps hosting comparison: https://learn.microsoft.com/azure/container-apps/compare-options
- AKS workload identity: https://learn.microsoft.com/azure/aks/workload-identity-overview
- Import images to ACR: https://learn.microsoft.com/azure/container-registry/container-registry-import-images
- Container Apps authentication: https://learn.microsoft.com/azure/container-apps/authentication
- Dapr in Container Apps: https://learn.microsoft.com/azure/container-apps/dapr-overview
