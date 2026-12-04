# Step 4: Performance (informational)

Requires: [Step 3: Security Validation](03-security-validation.md) passed.

Performance is recorded, not gated, in Phase 4.

1. For each smoke-tested endpoint (at least `GET /api/health`, plus the APIM gateway route when present), send 20 sequential requests and record p50 and p95 latency:

   ```bash
   for i in $(seq 20); do curl -s -o /dev/null -w '%{time_total}\n' "https://<host>/api/health"; done | sort -n
   ```

2. Compare with an AWS baseline only if one exists in `outputs/aws-migration-artifacts/`. Otherwise write "No baseline, informational".
3. Note cold-start behavior for the hosting plan in the design document.

Next: [Step 5: Cost](05-cost-validation.md).
