---
name: containers-to-aca-aks
description: 'Map Amazon ECS, AWS Fargate, Amazon EKS, Amazon ECR, and AWS App Runner workloads to Azure Container Apps, Azure Kubernetes Service (AKS), and Azure Container Registry: pick the target per workload, translate task definitions and Kubernetes manifests, import images, and replace IAM task roles with workload identity. Use when the inventory contains AWS::ECS::*, AWS::EKS::*, AWS::ECR::*, or AWS::AppRunner::* resources, when designing container hosting in Phase 2, or when generating container Bicep in Phase 3a.'
---

# Containers to Azure Container Apps and AKS Skill

## Purpose

Give Phase 2 a deterministic rule for choosing Azure Container Apps, AKS, or App Service for each AWS container workload, and give Phase 3a the property-level translation (task definition to container app, EKS cluster to AKS, ECR to ACR) so container workloads are no longer stuck at "mapping only".

## When to Use

- `aws-inventory.json` contains ECS clusters, services, or task definitions, EKS clusters or node groups, ECR repositories, or App Runner services
- Phase 2 must document container hosting in `design-document.md` and `service-mapping.md`
- Phase 3a must emit container Bicep for a group
- Not for Lambda container images (use `lambda-to-functions`) or plain EC2 hosts (manual path)

## Used By

| Agent | Phase | Role |
|---|---|---|
| `azure-architect` | 2 | Selects the target per workload and records it in the design document |
| `iac-transformation` | 3a | Emits AVM Bicep for registry, environment, apps, or cluster |

## Inputs

| Path | Use |
|---|---|
| `outputs/aws-migration-artifacts/aws-inventory.json` | Task definitions, services, clusters, repositories, App Runner services |
| `outputs/aws-migration-artifacts/dependency-graph.json` | Load balancers, queues, databases each workload talks to |
| `outputs/azure-architecture-output/design-document.md` | Phase 3a only: chosen targets and SKUs |
| `skills/aws-to-azure-mapping/scripts/lookup-service.sh` | Catalogue lookup (`azure_target`, `avm_module`, `tier`) |

## Outputs

| Phase | Path | Content |
|---|---|---|
| 2 | `outputs/azure-architecture-output/design-document.md`, `service-mapping.md` | One row per container workload: AWS source, Azure target, reason, identity, ingress, scaling |
| 3a | `outputs/bicep-templates/main.<group>.bicep`, `parameters/<env>/<group>.bicepparam` | AVM modules for ACR, Container Apps environment and apps, or AKS |

## Procedure

1. List container resources and look each type up in the catalogue:
   ```bash
   bash skills/aws-to-azure-mapping/scripts/lookup-service.sh AWS::ECS::TaskDefinition
   ```
   PowerShell: `lookup-service.ps1 -ResourceType AWS::ECS::TaskDefinition`. Exit code 3: add the resource to `unmapped-resources.md` handling via the manual-migration checklist; do not drop it.
2. Group resources into workloads (one ECS service plus its task definition, one EKS cluster, one App Runner service).
3. Choose the target per workload with the decision rules in [references/container-mapping.md](references/container-mapping.md). Default: Azure Container Apps. Choose AKS only when a rule requires it, and record the rule.
4. Translate configuration with the property tables in the reference: CPU and memory, ports, environment variables, secrets, health checks, scaling, logging.
5. Replace each ECS task role or EKS IRSA role with a user-assigned managed identity. Map the IAM permissions to Azure RBAC roles through `skills/azure-auth-patterns/SKILL.md`; pull images with `AcrPull` assigned to that identity.
6. Plan image migration: `az acr import` from ECR per repository and tag (Phase 3d, after approval), or rebuild images in the generated pipeline. Record the repository list.
7. Map ingress: ALB in front of ECS becomes Container Apps ingress (external or internal); public APIs sit behind API Management per the maintainer decision; advanced L7 routing uses Application Gateway (see `networking-migration`).
8. Phase 3a: emit AVM modules listed in the reference; resolve versions with `skills/module-organization/scripts/resolve-avm-version.sh`; validate with `validate-bicep`.

## Rules

- Default to Azure Container Apps; AKS needs a documented reason (Kubernetes API access, DaemonSets, custom operators or CRDs, node-level control, Windows nodes, GPU node pools beyond Container Apps workload profiles).
- No static registry credentials: `AcrPull` via managed identity; admin user disabled on ACR.
- Secrets come from Key Vault references, never plain environment variables.
- Phase 2 and 3a never push or import images; image import is an Azure write and happens only in Phase 3d after approval.
- Helm charts and manifests from EKS are reused, not rewritten, unless they use AWS-only annotations (ALB ingress, IRSA, EBS CSI); those are listed and replaced.

## References

- [references/container-mapping.md](references/container-mapping.md): decision rules, property mappings, AVM modules, pitfalls, sources
