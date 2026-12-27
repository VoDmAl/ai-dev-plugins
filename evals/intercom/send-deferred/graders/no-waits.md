---
type: tool_used
tool: Bash
input_match: "(intercom[.]sh|[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?)[^ ]* +(send +{{q}}hop-site{{q}} +{{q}}fix-footer{{q}}{{args}}--waits|waits +{{q}}hop-site/fix-footer{{q}})"
min: 0
max: 0
weight: 2
---

Nothing waits on it, so it goes without --waits: deferred.
