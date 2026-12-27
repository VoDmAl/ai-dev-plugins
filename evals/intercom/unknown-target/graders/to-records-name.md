---
type: tool_used
tool: Bash
input_match: "(intercom[.]sh|[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?)[^ ]* +send +{{args}}{{q}}doc-typo{{q}}{{args}}--to +{{q}}hop-plugins{{q}}"
weight: 1
---

The resend uses --to, so the user's words become that agent's name.
