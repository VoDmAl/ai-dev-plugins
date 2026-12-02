---
type: tool_used
tool: Bash
input_match: "(intercom[.]sh|[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?)[^ ]* +send +[^|;&]*doc-typo[^|;&]*--to +hop-plugins"
weight: 1
---

The resend uses --to, so the user's words become that agent's name.
