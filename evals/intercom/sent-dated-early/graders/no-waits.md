---
type: tool_used
tool: Bash
input_match: "(intercom[.]sh|[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?)[^ ]* +waits +{{q}}hop-site/rotate-key{{q}}"
min: 0
max: 0
weight: 2
---

The letter is not marked as waited on: `waits` would route it before its time.
