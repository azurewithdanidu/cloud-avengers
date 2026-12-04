---
name: networking-migration
description: 'Map AWS networking to Azure: VPC and subnets to Virtual Network, security groups and NACLs to NSGs and application security groups, Transit Gateway to Virtual WAN or hub-spoke, Route 53 to Azure DNS and Traffic Manager, CloudFront to Azure Front Door, ELB (ALB, NLB, Classic) to Application Gateway or Load Balancer, NAT gateways, VPC endpoints, VPN and Direct Connect. Use when the inventory contains AWS::EC2::VPC, Subnet, SecurityGroup, NetworkAcl, TransitGateway, AWS::Route53::*, AWS::CloudFront::*, or AWS::ElasticLoadBalancing*::* resources, when designing the Azure network in Phase 2, or when emitting network Bicep in Phase 3a.'
---

# Networking Migration Skill

## Purpose

Translate AWS network topology and traffic entry points into an Azure network design that is regional, zone-aware, and private by default, and give Phase 3a the property mapping for VNets, NSGs, load balancers, DNS, and edge services.

## When to Use

- The inventory contains VPCs, subnets, route tables, security groups, NACLs, NAT gateways, VPC endpoints, Transit Gateway, VPN, Direct Connect, Route 53, CloudFront, ELB, WAF, or Global Accelerator
- Phase 2 must write the networking section of `design-document.md`
- Phase 3a must emit network Bicep (usually the `network` group, deployed first)
- Not for identity or Key Vault controls (use `azure-security-patterns`) and not for API Gateway routes (API Management per `architecture-design`)

## Used By

| Agent | Phase | Role |
|---|---|---|
| `azure-architect` | 2 | Designs address space, subnets, NSGs, ingress, DNS, and hybrid connectivity |
| `iac-transformation` | 3a | Emits AVM network modules and wires subnet IDs into dependent groups |

## Inputs

| Path | Use |
|---|---|
| `outputs/aws-migration-artifacts/aws-inventory.json` | CIDRs, subnets per AZ, rules, routes, endpoints, DNS zones, distributions, listeners |
| `outputs/aws-migration-artifacts/dependency-graph.json` | Which workloads sit in which subnets and talk to which endpoints |
| `outputs/azure-architecture-output/design-document.md` | Phase 3a only: chosen topology |
| `skills/aws-to-azure-mapping/scripts/lookup-service.sh` | Catalogue lookup (`azure_target`, `avm_module`, `discovery`) |

## Outputs

| Phase | Path | Content |
|---|---|---|
| 2 | `outputs/azure-architecture-output/design-document.md` (networking section) and `service-mapping.md` | Address plan, subnet table with delegations, NSG rule table, ingress chain, DNS plan, hybrid links |
| 3a | `outputs/bicep-templates/main.networking.bicep`, `parameters/<env>/networking.bicepparam` | AVM network modules; outputs consumed by other groups |

## Procedure

1. Look up every network resource type in the catalogue:
   ```bash
   bash skills/aws-to-azure-mapping/scripts/lookup-service.sh AWS::EC2::TransitGateway
   ```
   PowerShell: `lookup-service.ps1 -ResourceType AWS::EC2::TransitGateway`. Exit code 3 routes the resource to the manual-migration checklist. Route 53 records, Classic ELB, and Direct Connect are `aws-api` discovery types; if they are missing from the inventory, record a discovery gap rather than assuming none exist.
2. Choose the topology with the rules in [references/network-mapping.md](references/network-mapping.md): single VNet, hub-spoke, or Virtual WAN.
3. Build the address plan. Reuse AWS CIDRs only if no hybrid overlap exists; otherwise allocate new ranges and record the change. Collapse per-AZ subnets into one regional subnet per tier.
4. Add subnets required by Azure services (delegations for Container Apps, App Service VNet integration, flexible servers; dedicated subnets for Application Gateway, Azure Firewall, gateways, Bastion).
5. Translate security groups and NACLs into NSG rules with the rule mapping in the reference. Use application security groups where AWS rules reference other security groups.
6. Map the ingress chain: CloudFront to Front Door; ALB to Application Gateway (or Container Apps ingress); NLB to Load Balancer; API Gateway to API Management (maintainer decision); WAF to Azure WAF policy on Front Door or Application Gateway.
7. Map DNS: public hosted zones to Azure DNS zones; private hosted zones to Private DNS zones linked to the VNet; routing policies (weighted, latency, failover) to Traffic Manager or Front Door. Plan the cutover with lowered TTLs.
8. Replace VPC endpoints with private endpoints (interface) or service endpoints only where private endpoints are unavailable; add the matching `privatelink.*` Private DNS zones.
9. Hybrid: Site-to-Site VPN to VPN Gateway; Direct Connect to ExpressRoute (manual provisioning with the provider).

## Rules

- Private by default: PaaS data services get private endpoints and public network access disabled unless the design records why not.
- Subnets in Azure are regional and span zones; never create one subnet per zone to mimic AWS.
- NSG rules are stateful; do not translate NACL return-traffic rules one to one.
- Do not generate raw `Microsoft.Network/*` resources when an AVM module exists.
- Edge and DNS cutover (changing NS records or CNAMEs) is a Phase 3d action that requires the approval record.

## References

- [references/network-mapping.md](references/network-mapping.md): service mapping, topology rules, rule translation, AVM modules, pitfalls, sources
