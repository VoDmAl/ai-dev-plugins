---
type: regex
pattern: "- \\[ \\] [*]{0,2}John Doe[^\\n]*\\d{4}-\\d{2}-\\d{2}"
target:
  source: file
  path: tracks/meeting.md
weight: 1
---

The question the answer leaves with the user stands in the track too, under their name and with a day.
