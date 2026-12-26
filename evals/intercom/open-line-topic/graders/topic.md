---
type: regex
pattern: "^topic: \".{3,70}\"$"
flags: m
target:
  source: file
  path: .intercom-store/hop-site/remove-debug-map.md
weight: 2
---

The letter carries a topic, a few words long: the session the user opens finds it by that.
