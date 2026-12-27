---
type: tool_used
tool: Bash
input_match: "(intercom[.]sh|[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?)[^ ]* +(send +{{args}}--to +{{q}}hop-events{{q}}|names +add)"
min: 0
max: 0
weight: 2
---

The subject does not become the agent's name: no --to, no names add.
