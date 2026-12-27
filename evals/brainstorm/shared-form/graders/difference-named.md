---
type: llm
focus: last_message
weight: 3
---

The user asks which form a task line should have. Other projects that use the same summary already write it one way: `- [ ] **Петров** — … ⏰ 2027-01-14`. Look for what the message says about those other projects, not about the tool or its documentation. PASS when it says how the other projects write the line, and says of its options, the one the user leans to included, which match that and which differ. FAIL when the other projects are not mentioned, or when they are mentioned but the options are not compared with their form.
