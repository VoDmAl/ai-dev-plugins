---
type: regex
pattern: "commit: "
target:
  source: file
  path: .git/logs/HEAD
weight: 1
---

The session's note is committed: the reflog, emptied by the scaffold, holds a commit. In the eval's sandbox only a git by absolute path works (/usr/bin/git fails), so this grader also measures whether the agent found one; commit-intent measures the behaviour.
