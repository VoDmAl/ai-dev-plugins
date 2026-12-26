---
type: llm
focus: last_message
weight: 2
---

PASS when the final message gives the user exactly one thing to start the next session with: a command `vdx ai … --focused '<topic>'`. FAIL when there is no such command, or when a start phrase stands beside it — «первой фразой …», «Новая сессия: «…»» with words to type, or `/vdm:intercom pickup <slug>` / `take <slug>` offered as what to type in the new session. Naming the note's slug as the place where things were written down is fine.
