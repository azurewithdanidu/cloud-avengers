# Database Engine Matrix

Verified against Microsoft Learn on 2026-12-04. AVM module paths verified in MCR on the same date. Supported engine versions change; always check the version pages in Sources before choosing.

## Engine Matrix (select by engine first)

| AWS source (`engine`) | Azure target | AVM module | Notes |
|---|---|---|---|
| RDS for PostgreSQL (`postgres`) | Azure Database for PostgreSQL flexible server | `avm/res/db-for-postgre-sql/flexible-server` | Check extension list against the supported extensions page |
| Aurora PostgreSQL (`aurora-postgresql`) | Azure Database for PostgreSQL flexible server | `avm/res/db-for-postgre-sql/flexible-server` | Azure HorizonDB (separated compute and storage) is preview; do not target it for production without maintainer approval |
| RDS for MySQL (`mysql`) | Azure Database for MySQL flexible server | `avm/res/db-for-my-sql/flexible-server` | |
| Aurora MySQL (`aurora-mysql`) | Azure Database for MySQL flexible server | `avm/res/db-for-my-sql/flexible-server` | Aurora-only features (backtrack, parallel query) have no equivalent |
| RDS for MariaDB (`mariadb`) | Azure Database for MySQL flexible server | `avm/res/db-for-my-sql/flexible-server` | Azure lists no managed MariaDB service in its comparison; test MariaDB-specific SQL and functions |
| RDS for SQL Server (`sqlserver-*`) | Azure SQL Database (single database or elastic pool) | `avm/res/sql/server` (+ `sql/server/database`) | Use Azure SQL Managed Instance (`avm/res/sql/managed-instance`) when the source uses SQL Agent jobs, cross-database queries, CLR, linked servers, or Service Broker |
| Aurora Serverless (any engine) | Engine-matched flexible server with burstable tier, or Azure SQL Database serverless for SQL Server workloads | as above | Azure Database for PostgreSQL/MySQL do not auto-pause; record the cost difference |
| RDS for Oracle (`oracle-*`) | Oracle Database@Azure, Oracle on Azure VMs, or PostgreSQL after conversion | none (manual path) | Route to the manual-migration checklist |
| RDS for Db2 (`db2-*`) | Db2 on Azure VMs | none (manual path) | Route to the manual-migration checklist |
| DocumentDB | Azure DocumentDB (MongoDB compatibility, vCore) | `avm/res/document-db/mongo-cluster` | Azure Cosmos DB for MongoDB (RU) only when global distribution or RU billing is required |
| ElastiCache Redis or Valkey | Azure Managed Redis | `avm/res/cache/redis-enterprise` | Maintainer decision; Azure Cache for Redis SKUs are being retired |
| ElastiCache Memcached | Azure Managed Redis | `avm/res/cache/redis-enterprise` | Client library change from Memcached to Redis protocol |
| MemoryDB | Persistent store (Cosmos DB for NoSQL or PostgreSQL) + Azure Managed Redis cache | as above | No direct equivalent; flag as a design decision |
| Neptune (property graph, Gremlin) | Azure Cosmos DB for Apache Gremlin | `avm/res/document-db/database-account` | RDF and SPARQL workloads have no equivalent: manual path |
| Keyspaces | Azure Cosmos DB for Apache Cassandra or Azure Managed Instance for Apache Cassandra | `avm/res/document-db/database-account` | |
| Redshift | Out of scope for this skill | | Route to the manual-migration checklist (Microsoft Fabric or Azure Synapse) |

## Sizing Rules

| AWS input | Azure decision |
|---|---|
| `db.t*` burstable class | Burstable tier (`B` series) for dev and test; General Purpose for production |
| `db.m*` general purpose class | General Purpose (`D`-series vCores) with the same vCore count |
| `db.r*` / `db.x*` memory optimized | Memory Optimized (`E`-series) with the same vCore count |
| `allocated_storage_gb`, `iops` | Same storage size; PostgreSQL and MySQL IOPS scale with storage or can be provisioned (check tier limits) |
| ElastiCache node memory | Azure Managed Redis tier by memory: Memory Optimized for large datasets, Balanced default, Compute Optimized for high throughput |

## Availability, Backup, and Parameters

| AWS setting | Azure setting |
|---|---|
| Multi-AZ instance or cluster | Zone-redundant high availability (standby in another zone) |
| Read replicas | Read replicas (same or cross region) |
| Aurora Global Database | Cross-region read replica (PostgreSQL/MySQL) or active geo-replication / failover groups (Azure SQL); record RPO/RTO difference |
| Backup retention days | Backup retention days (flexible server 1 to 35 days); geo-redundant backup is set at server creation |
| Parameter group | Server parameters; list each non-default parameter as `supported`, `unsupported`, or `replaced` |
| IAM database authentication | Microsoft Entra authentication with managed identity |
| KMS encryption with customer key | Customer-managed key in Key Vault (requires user-assigned identity) |
| Security groups on the DB subnet | Private access (VNet integration) or private endpoint; public access disabled |

## Pitfalls

- PostgreSQL extensions differ; an unsupported extension blocks migration. Check the extension list before choosing the version.
- MySQL `lower_case_table_names` and some parameters can only be set at server creation.
- Geo-redundant backup and zone-redundant HA must be chosen at creation for flexible servers; changing later may require a new server.
- Azure SQL Database lacks SQL Agent and cross-database queries; detect them in the source before choosing Database over Managed Instance.
- Azure DocumentDB and Azure Cosmos DB for MongoDB (RU) are different services with different resource types (`Microsoft.DocumentDB/mongoClusters` vs `Microsoft.DocumentDB/databaseAccounts`).
- Azure Managed Redis is a cache and temporary store; do not use it as the system of record.

## Sources

- Database comparison: https://learn.microsoft.com/azure/architecture/aws-professional/databases
- Migrate databases from AWS: https://learn.microsoft.com/azure/migration/migrate-databases-from-aws
- PostgreSQL supported versions: https://learn.microsoft.com/azure/postgresql/configure-maintain/concepts-supported-versions
- PostgreSQL compute tiers: https://learn.microsoft.com/azure/postgresql/compute-storage/concepts-compute
- PostgreSQL Entra authentication: https://learn.microsoft.com/azure/postgresql/security/security-entra-concepts
- MySQL version policy: https://learn.microsoft.com/azure/mysql/concepts-version-policy
- MySQL tiers and storage: https://learn.microsoft.com/azure/mysql/flexible-server/concepts-service-tiers-storage
- MySQL high availability: https://learn.microsoft.com/azure/mysql/flexible-server/concepts-high-availability
- MySQL Entra authentication: https://learn.microsoft.com/azure/mysql/security/security-entra-authentication
- Azure SQL Managed Instance overview: https://learn.microsoft.com/azure/azure-sql/managed-instance/sql-managed-instance-paas-overview
- Azure SQL Entra authentication: https://learn.microsoft.com/azure/azure-sql/database/authentication-aad-overview
- Azure DocumentDB: https://learn.microsoft.com/azure/documentdb/overview
- Azure Managed Redis: https://learn.microsoft.com/azure/redis/overview
- Azure Cache for Redis retirement notice: https://learn.microsoft.com/azure/azure-cache-for-redis/cache-whats-new
- Cosmos DB for Gremlin: https://learn.microsoft.com/azure/cosmos-db/gremlin/overview
- Managed Instance for Apache Cassandra: https://learn.microsoft.com/azure/managed-instance-apache-cassandra/introduction
- Oracle Database@Azure: https://learn.microsoft.com/azure/oracle/oracle-db/database-overview
