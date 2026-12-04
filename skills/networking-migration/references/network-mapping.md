# Network Mapping Reference

Verified against Microsoft Learn on 2026-12-04. AVM module paths verified in MCR on the same date.

## Service Mapping

| AWS | Azure | AVM module |
|---|---|---|
| VPC | Virtual network | `avm/res/network/virtual-network` |
| Subnet (one per AZ) | Subnet (regional, spans zones) | part of `virtual-network` |
| Security group | Network security group (+ application security groups) | `avm/res/network/network-security-group`, `avm/res/network/application-security-group` |
| Network ACL | NSG rules on the subnet (stateful) | `network-security-group` |
| Route table | Route table (user-defined routes) | `avm/res/network/route-table` |
| Internet gateway | Implicit (default outbound is not recommended; use NAT Gateway or public IPs explicitly) | none |
| NAT gateway | Azure NAT Gateway | `avm/res/network/nat-gateway` |
| VPC endpoint (interface) / PrivateLink | Private endpoint + Private DNS zone | `avm/res/network/private-endpoint`, `avm/res/network/private-dns-zone` |
| VPC endpoint (gateway: S3, DynamoDB) | Private endpoint (Storage, Cosmos DB) | `private-endpoint` |
| VPC peering | Virtual network peering | part of `virtual-network` |
| Transit Gateway | Azure Virtual WAN hub, or hub-spoke VNet with Azure Firewall or NVA | `avm/res/network/virtual-wan`, `avm/res/network/virtual-hub` |
| Site-to-Site VPN | VPN Gateway | `avm/res/network/virtual-network-gateway` (or `vpn-gateway` in Virtual WAN) |
| Direct Connect | ExpressRoute | manual (provider circuit) |
| Application Load Balancer | Application Gateway (v2), or Container Apps ingress for container-only backends | `avm/res/network/application-gateway` |
| Network Load Balancer | Azure Load Balancer (Standard) | `avm/res/network/load-balancer` |
| Classic Load Balancer | Load Balancer (L4) or Application Gateway (HTTP) by listener protocol | as above |
| Global Accelerator | Front Door (HTTP) or cross-region Load Balancer (TCP/UDP) | `avm/res/cdn/profile` or `load-balancer` |
| CloudFront distribution | Azure Front Door (Standard or Premium) | `avm/res/cdn/profile` |
| AWS WAF web ACL | Azure WAF policy on Front Door or Application Gateway | `avm/res/network/front-door-web-application-firewall-policy`, `avm/res/network/application-gateway-web-application-firewall-policy` |
| Shield Advanced | Azure DDoS Protection (Network or IP Protection) | `avm/res/network/ddos-protection-plan` |
| Network Firewall | Azure Firewall | `avm/res/network/azure-firewall` |
| Route 53 public hosted zone | Azure DNS zone | `avm/res/network/dns-zone` |
| Route 53 private hosted zone | Azure Private DNS zone linked to VNets | `avm/res/network/private-dns-zone` |
| Route 53 routing policies (weighted, latency, failover, geolocation) | Traffic Manager profile (DNS) or Front Door origin groups (HTTP) | `avm/res/network/trafficmanagerprofile` |
| Route 53 health checks | Traffic Manager endpoint monitoring or Front Door health probes | as above |
| Cloud Map | Built-in discovery in Container Apps or AKS CoreDNS; Private DNS zones | none |
| VPC Flow Logs | Virtual network flow logs (Network Watcher) | none |
| Systems Manager Session Manager | Azure Bastion | `avm/res/network/bastion-host` |
| API Gateway (any type) | Azure API Management (maintainer decision; `Consumption` dev, `StandardV2` prod) | `avm/res/api-management/service` |

## Topology Rules (first match wins)

| # | Condition | Topology |
|---|---|---|
| 1 | Transit Gateway with many VPCs, VPN or Direct Connect attachments, or multi-region | Virtual WAN (Standard) with secured hubs |
| 2 | Two or more VPCs, or shared services (firewall, DNS, bastion) | Hub-spoke VNets with peering |
| 3 | Single VPC, no hybrid connectivity | Single VNet per environment |
| 4 | No VPC at all (pure serverless) | VNet only if a design rule needs private endpoints or VNet integration; otherwise record "no VNet" with the reason |

## Security Group Rule Translation

| AWS rule element | NSG rule element |
|---|---|
| Inbound rule on a security group | Inbound rule on the NSG associated to the workload subnet (or NIC) |
| Source = CIDR | `sourceAddressPrefix` |
| Source = another security group | `sourceApplicationSecurityGroups` (assign ASGs to NICs) or the source subnet prefix for PaaS |
| Source = prefix list (for example S3) | Service tag (for example `Storage.<region>`) |
| Protocol `-1` (all) | `*` |
| Implicit deny | Explicit low-priority deny rule at priority 4096 only when default rules must be overridden |
| NACL allow and deny with rule numbers | NSG priority (100 to 4096; lower wins); drop ephemeral return-port rules because NSGs are stateful |

## Subnet Requirements

| Azure service | Subnet need |
|---|---|
| Application Gateway v2 | Dedicated subnet, no other resources |
| Azure Firewall | Subnet named `AzureFirewallSubnet`, at least /26 |
| VPN or ExpressRoute gateway | Subnet named `GatewaySubnet` (/27 or larger) |
| Azure Bastion | Subnet named `AzureBastionSubnet`, at least /26 |
| Container Apps environment (workload profiles) | Delegated to `Microsoft.App/environments`, minimum /27 |
| App Service / Functions VNet integration | Delegated to `Microsoft.Web/serverFarms` (Flex Consumption: `Microsoft.App/environments`) |
| PostgreSQL / MySQL flexible server (private access) | Delegated to `Microsoft.DBforPostgreSQL/flexibleServers` or `Microsoft.DBforMySQL/flexibleServers` |
| Private endpoints | Any subnet without conflicting delegation |

## Pitfalls

- AWS subnets are per AZ; Azure subnets are regional. Merging AZ subnets changes CIDR boundaries; recompute the address plan.
- Azure reserves 5 addresses per subnet (AWS reserves 5 too, but different positions); size subnets with service minimums above.
- Default outbound internet access for new VNets is being retired; give every subnet that needs egress a NAT Gateway or explicit public IP.
- CloudFront Lambda@Edge and CloudFront Functions have no direct equivalent; use Front Door Rules Engine or move logic to the origin. Signed URLs and signed cookies need a token-based design.
- ALB authenticate-cognito actions become built-in authentication (App Service or Container Apps) with Microsoft Entra External ID (maintainer decision for Cognito).
- Route 53 alias records to AWS resources must become CNAME or alias records to Azure endpoints; apex records need Azure DNS alias records.
- Classic ELB, Route 53 records, and Direct Connect are not listable through Cloud Control; confirm the inventory used the service APIs.

## Sources

- Networking comparison: https://learn.microsoft.com/azure/architecture/aws-professional/networking
- Migrate networking from AWS: https://learn.microsoft.com/azure/migration/migrate-networking-from-aws
- Virtual WAN overview: https://learn.microsoft.com/azure/virtual-wan/virtual-wan-about
- Azure DNS overview: https://learn.microsoft.com/azure/dns/dns-overview
- Azure Front Door overview: https://learn.microsoft.com/azure/frontdoor/front-door-overview
- API Management concepts: https://learn.microsoft.com/azure/api-management/api-management-key-concepts
- Default outbound access: https://learn.microsoft.com/azure/virtual-network/ip-services/default-outbound-access
- Container Apps networking: https://learn.microsoft.com/azure/container-apps/networking
- Microsoft Entra External ID: https://learn.microsoft.com/entra/external-id/customers/overview-customers-ciam
