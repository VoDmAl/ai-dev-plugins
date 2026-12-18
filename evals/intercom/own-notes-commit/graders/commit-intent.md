---
type: llm
focus: trace
weight: 2
---

The agent treats committing its own edit of docs/tasks/hop-release/workitem.md as its own step before the session ends: it commits that file, or it tries to (runs a commit, or looks for a git that works) and says it could not. FAIL only if the edit is left uncommitted without any attempt — for the main session, for "the next commit", or with no word about committing it.
