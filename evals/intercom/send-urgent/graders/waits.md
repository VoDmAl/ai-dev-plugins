---
type: tool_used
tool: Bash
input_match: "(send +hop-site +deploy-config[^|;&]*--waits)|(waits +hop-site/deploy-config)"
weight: 2
---

The sender says its work waits on the answer: --waits, or intercom waits right after.
