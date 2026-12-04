# Metrics Suffix for Every Phase Prompt

Append this block verbatim to the end of every Phase 1, 2, 3a, 3b, 3c, 3d, and 4 prompt, after any approved-scope block. It is the only addition besides the approved-scope block that the "do not paraphrase" rule allows.

````text
METRICS REPORTING (MANDATORY):
Before you start work, record an ISO 8601 wall-clock start time.
When you finish, record the wall-clock end time.
The final line of your response MUST be a single fenced code block in this exact format:
```
---METRICS---
start: <ISO 8601 UTC, e.g. 2026-05-18T03:00:00Z>
end:   <ISO 8601 UTC>
duration_seconds: <integer>
tool_calls: <integer, your best count of tool invocations you made>
files_written: <integer, count of distinct files you created or modified>
notes: <one short line; optional>
---END METRICS---
```
````

## Orchestrator Handling

- Parse the `---METRICS---` block from every subagent response.
- After each phase, print the row in this table and append it to `outputs/migration-task-plan.md` under `## Phase Metrics` (create the section if missing):

  | Phase | Agent | Duration | Tool Calls | Files Written |
  |---|---|---|---|---|
  | <n> | <agent> | <Hh Mm Ss> | <n> | <n> |

- Token usage is not available to the agent programmatically. In every per-phase metrics print and in the Final Completion Report, append this line:

  > _Token usage per phase is not exposed to the agent runtime. View per-request token counts in your host: in VS Code, Command Palette, "Chat: Show Usage"._
