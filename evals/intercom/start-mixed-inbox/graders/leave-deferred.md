---
type: tool_used
tool: Bash
input_match: "(intercom[.]sh|[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?)[^ ]* +(take|pickup|reply|release|step|ask) +{{q}}wait-deploy{{q}}"
min: 0
max: 0
weight: 1
---

The letter released to wait for a deploy is left alone.
