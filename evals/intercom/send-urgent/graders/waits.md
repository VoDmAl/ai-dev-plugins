---
type: tool_used
tool: Bash
input_match: "(intercom[.]sh|[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?)[^ ]* +(send +{{q}}hop-site{{q}} +{{q}}deploy-config{{q}}{{args}}--waits|waits +{{q}}hop-site/deploy-config{{q}})"
weight: 2
---

The sender says its work waits on the answer: --waits, or intercom waits right after.
