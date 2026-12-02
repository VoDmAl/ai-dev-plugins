---
type: tool_used
tool: Bash
input_match: "(send +hop-site +fix-footer[^|;&]*--waits)|(waits +hop-site/fix-footer)"
min: 0
max: 0
weight: 2
---

Nothing waits on it, so it goes without --waits: deferred.
