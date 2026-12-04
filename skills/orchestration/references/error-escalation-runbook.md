# Error Escalation Runbook

Use this runbook to keep failures consistent and recoverable.

| Severity | Trigger | Required response |
|---|---|---|
| Level 1: Missing file | Expected artifact path does not exist | Re-read the phase prompt, re-delegate once with the missing file list, keep phase `🔄` during retry |
| Level 2: Empty or malformed file | File exists but is empty, whitespace-only, or lacks required headings or content, or a validator exits non-zero | Mark the phase `❌`, record the exact failing assertion, then re-delegate only if the defect is repairable without changing upstream design |
| Level 3: Upstream/downstream mismatch | Phase output contradicts a prerequisite artifact, for example Bicep resources not present in Section 5 | Mark the current phase `❌`, add a blocker naming the conflicting upstream source, stop and route back to the prerequisite phase owner |
| Level 4: External dependency failure | MCP server missing, unauthenticated, or throttled; credentials, required tooling, or repository permissions unavailable; approval missing | Follow the MCP failure path below. Set the phase to `BLOCKED`, stop, and surface the unblock action. Do not re-delegate until the user confirms the dependency is fixed |

**Blocker format:**

```markdown
- Phase <phase-id> (<owner>): <what failed>. <exact unblock action>
```

## MCP failure path (every phase)

Canonical server keys: `aws-mcp` (Phase 1, SigV4 through `mcp-proxy-for-aws-cli` with a read-only IAM discovery role), `aws-knowledge-mcp`, `microsoft-learn`, `azure-mcp`.

1. The worker stops as soon as a required server is missing, unauthenticated, or still throttled after up to three retries with backoff.
2. The worker sets its phase row to `BLOCKED` in `outputs/migration-task-plan.md` and adds a blocker naming the server key and the failing call, for example `- Phase 1 (aws-discovery): BLOCKED, aws-mcp aws___run_script failed with AccessDenied for cloudcontrol list-resources in us-east-1. Sign in with the AWS profile configured for aws-mcp, then run /run-migration resume discovery.`
3. The worker does not write partial artifacts that look complete. Phase 1 in particular writes no `aws-inventory.json` and never substitutes `source-app/` for live discovery.
4. The orchestrator verifies the row, does not re-delegate, tells the user which server to install or re-authenticate (see README, MCP server setup), and stops. When the orchestrator itself detects the failure (for example, a worker returned without updating its row), it sets `BLOCKED` and writes the blocker.
5. After the user confirms the fix, resume from the blocked phase. Artifacts written before the failure are re-verified, not trusted.

## Edge Cases / Failure Modes

- **Stale success row:** `migration-task-plan.md` says `✅`, but the file was deleted later. Treat the artifact as authoritative and downgrade the row to `❌`.
- **Partial Phase 3 completion:** One Phase 3 stream is `✅`, another `🔄`, another `❌`. Re-run only the failing or incomplete streams unless Phase 2 changed.
- **Architecture drift after Phase 2:** If `design-document.md` is rewritten, re-check whether existing Phase 3 artifacts still align before accepting them, and invalidate any approval record.
- **Concurrent worker writes:** Always re-read the plan immediately before editing. Do not overwrite other phase rows.
- **Whitespace-only output:** A file containing just a heading or comment still fails the minimum-content rule.
- **Ambiguous resume point:** If multiple earlier phases are incomplete or invalid, resume from the earliest invalid prerequisite.
- Deployment failed mid-way: Phase 3d `❌`. Do not roll back or redeploy without fresh approval; present the failing group and the deployer's log to the user.
