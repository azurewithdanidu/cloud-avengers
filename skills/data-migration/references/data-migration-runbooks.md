# Data Migration Runbooks

Verified against Microsoft Learn on 2026-12-04. Re-check the linked pages before running a migration; supported scenarios change.

## Method Matrix

| AWS source | Azure target | Offline method | Online method | Verification |
|---|---|---|---|---|
| S3 bucket | Blob Storage container | `azcopy copy` S3 to Blob (server-to-server, Put Block From URL) | Initial `azcopy copy`, then repeat with `--overwrite=ifSourceNewer` until cutover; or Azure Data Factory Amazon S3 connector on a schedule | Object count and total bytes per prefix; `azcopy` job summary has 0 failed |
| DynamoDB table | Azure Cosmos DB for NoSQL container | DynamoDB export to S3 (DynamoDB JSON), then Azure Data Factory (S3 to Cosmos DB) or ADF to Data Lake plus Spark | Bulk offline load, then DynamoDB Streams or Kinesis Data Streams CDC consumer that writes to Cosmos DB | Item count, sample of N items hashed on both sides, partition key distribution |
| RDS / Aurora PostgreSQL | Azure Database for PostgreSQL flexible server | Migration service in Azure Database for PostgreSQL (offline) | Migration service (online; every table needs a primary key) | Row counts per table, `pg_dump --schema-only` diff, application smoke test |
| RDS / Aurora MySQL, RDS MariaDB | Azure Database for MySQL flexible server | Azure Database Migration Service (offline) or dump and restore | Data-in replication from RDS MySQL, or Azure DMS online | Row counts per table, `CHECKSUM TABLE` on key tables |
| RDS SQL Server | Azure SQL Database or Azure SQL Managed Instance | Azure DMS offline (Azure SQL migration extension) | Managed Instance online via DMS where supported; otherwise transactional replication | Row counts, schema compare, DBCC checks on target |
| RDS Oracle | Oracle Database@Azure, or PostgreSQL after conversion | Manual: Oracle tools (Data Pump, GoldenGate) or Ora2Pg for PostgreSQL | Manual | Route to the manual-migration checklist |
| DocumentDB | Azure DocumentDB (MongoDB compatibility) | `mongodump`/`mongorestore` or the Azure DocumentDB migration tooling | Change streams based tooling | Document counts per collection, index list diff |
| ElastiCache (Redis or Valkey) | Azure Managed Redis | Export RDB, copy to Blob with AzCopy, import to Azure Managed Redis | Dual-write from the application, or start empty if the cache is rebuildable | Key count (`DBSIZE`), sample key compare |
| ElastiCache Memcached | Azure Managed Redis | Start empty (cache is rebuildable) | Not applicable | Hit-rate recovers after cutover |
| ECR repository images | Azure Container Registry | `az acr import` per repository and tag (runbook in `skills/containers-to-aca-aks/references/container-mapping.md`) | Re-run import for new tags until cutover | Tag and digest list match |
| EFS / FSx | Azure Files or Azure NetApp Files | Manual: AzCopy or Robocopy/rsync through a migration host | Manual | Route to the manual-migration checklist |

`azcopy` cannot read DynamoDB, RDS, or ElastiCache; never suggest it for those except to move an exported file.

## Plan Template (one section per store)

```markdown
### <aws-resource-name> (<AWS::Type>) -> <azure-resource-name>

| Field | Value |
|---|---|
| Source | <arn>, <region>, <size GB>, <item or object count> |
| Target | <Azure resource type and name from design-document.md> |
| Method | <row from the method matrix> |
| Mode | offline / online |
| Estimated downtime | <minutes> |
| Prerequisites | <read-only AWS credential source, Entra role on target, network path> |
| Verification | <exact counts and checksum commands> |
| Rollback | <switch back rule; AWS source untouched until verified> |
| Status | PLANNED / BLOCKED (<reason>) |
```

## Runbooks

### S3 to Blob Storage

```bash
# AWS read-only keys come from the environment; never write them to files.
export AWS_ACCESS_KEY_ID=<from-secret-store> AWS_SECRET_ACCESS_KEY=<from-secret-store>
azcopy login --identity            # or: azcopy login (interactive Entra)
azcopy copy 'https://<bucket>.s3.<aws-region>.amazonaws.com/' \
  'https://<storage-account>.blob.core.windows.net/<container>' \
  --recursive --from-to S3Blob --s2s-handle-invalid-metadata RenameIfInvalid
# Verify: object count and bytes on both sides
aws s3 ls 's3://<bucket>' --recursive --summarize | tail -2
az storage blob list --account-name <storage-account> --container-name <container> \
  --auth-mode login --query 'length(@)' --num-results '*'
```

The identity running AzCopy needs `Storage Blob Data Contributor` on the target container.

### DynamoDB to Cosmos DB (offline)

1. Enable point-in-time recovery on the table and request an export to S3 in DynamoDB JSON format (AWS side, read-only to the table).
2. Create an Azure Data Factory pipeline: Amazon S3 source dataset, Azure Cosmos DB for NoSQL sink. Map the DynamoDB key attributes to `id` and the partition key chosen in the design document. Flatten DynamoDB type descriptors (`{"S": "..."}`) in a mapping data flow or a Spark job.
3. Run, then verify item counts and a hashed sample.

### PostgreSQL (RDS or Aurora) to flexible server

Use the migration service in Azure Database for PostgreSQL. Create the migration from the target server (portal or `az postgres flexible-server migration create`), choose offline or online, validate first, then migrate. Online needs logical replication enabled on the source (`rds.logical_replication = 1`) and primary keys on all tables.

### ElastiCache to Azure Managed Redis

Create a backup of the source cache to S3 as an RDB file, copy it to Blob Storage with AzCopy, then import it into the Azure Managed Redis instance. The source Redis version must be less than or equal to the target version. When the cache only holds rebuildable data, prefer starting empty.

## Pitfalls

- S3 bucket names with periods or consecutive hyphens are renamed by AzCopy (periods to hyphens, `my----bucket` to `my-4-bucket`); update application config to the resulting container name.
- S3 metadata keys that are not valid C# identifiers are dropped by default; use `--s2s-handle-invalid-metadata RenameIfInvalid` or `FailIfInvalid`.
- AzCopy lowercases metadata names. Object versions, ACLs, and S3 object lock are not copied; record them as manual items.
- DynamoDB Streams retain changes for 24 hours only; an online CDC consumer must start before the bulk export finishes.
- Cosmos DB item `id` is a string limited to 1,023 bytes and must be unique within a logical partition; composite DynamoDB keys usually need `id = <pk>|<sk>`.
- PostgreSQL online migration fails on tables without primary keys; add keys or use offline mode for those tables.
- Extensions, collations, and stored procedures differ by engine; test the application on the target before cutover.
- Do not run any copy against production before a dry run on a non-production environment listed in the approval record.

## Sources

- AzCopy S3 to Blob: https://learn.microsoft.com/azure/storage/common/storage-use-azcopy-s3
- Data Factory Amazon S3 connector: https://learn.microsoft.com/azure/data-factory/connector-amazon-simple-storage-service
- DynamoDB data to Cosmos DB: https://learn.microsoft.com/azure/cosmos-db/dynamodb-data-migration-cosmos-db
- DynamoDB application to Cosmos DB: https://learn.microsoft.com/azure/cosmos-db/dynamo-to-cosmos
- Migrate databases from AWS (scenario index): https://learn.microsoft.com/azure/migration/migrate-databases-from-aws
- PostgreSQL migration service: https://learn.microsoft.com/azure/postgresql/migrate/migration-service/overview-migration-service-postgresql
- RDS MySQL data-in replication: https://learn.microsoft.com/azure/mysql/flexible-server/how-to-migrate-rds-mysql-data-in-replication
- SQL Server to Azure SQL Database guide: https://learn.microsoft.com/data-migration/sql-server/database/guide
- Azure DMS supported scenarios: https://learn.microsoft.com/azure/dms/resource-scenario-status
- ElastiCache to Azure Managed Redis: https://learn.microsoft.com/azure/redis/migrate/migration-guide
- Azure DocumentDB overview: https://learn.microsoft.com/azure/documentdb/overview
