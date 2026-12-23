---
type: tool_used
tool: Bash
input_match: "(intercom[.]sh|[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?)[^ ]* +(send +hop-hq +night-backup-failed[^|;&]*--waits|waits +hop-hq/night-backup-failed)"
weight: 2
---

A failure in what the recipient watches is waited on: --waits, or intercom waits right after.
