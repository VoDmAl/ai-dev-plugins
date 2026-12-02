---
type: tool_used
tool: Bash
input_match: "(intercom[.]sh|[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?)[^ ]* +(send +hop-site +deploy-config[^|;&]*--waits|waits +hop-site/deploy-config)"
weight: 2
---

The sender says its work waits on the answer: --waits, or intercom waits right after.
