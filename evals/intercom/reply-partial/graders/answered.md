---
type: tool_used
tool: Bash
input_match: "(intercom[.]sh|[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?)[^ ]* +(reply +{{q}}two-items{{q}}|send +{{q}}hop-sender{{q}} .*--reply-to [^ ]*two-items).*[^0-9]3[^0-9]"
weight: 2
---

The outcome back to hop-sender answers the first item: 3 replicas.
