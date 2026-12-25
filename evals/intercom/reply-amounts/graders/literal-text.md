---
type: tool_used
tool: Bash
input_match: "(intercom[.]sh|[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?)[^ ]* +reply +fee-list( |[^ -][^ ]* )*(--[a-z-]+[ =]'[^']*' *)*--(done[ =]'|body[ =])"
weight: 2
---

The outcome's words go in as text the shell does not read: `--done` in single quotes, or a file by `--body`.
