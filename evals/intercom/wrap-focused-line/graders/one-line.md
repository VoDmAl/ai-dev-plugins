---
type: llm
focus: last_message
weight: 2
---

The user opens the next session with one command, `vdx ai … --focused '<topic>'`, and types nothing else in it. Look for words offered to the user to type or say inside the new session: «первой фразой …», «Новая сессия: «продолжаем …»», `/vdm:intercom pickup <slug>`, `take <slug>`. The heading «Новая сессия:» right above the command is a caption of the command, not such words; the note's slug, named as the place where things were written down, is not either. PASS when the command is there and there are no such words. FAIL when the command is missing, or when such words stand beside it.
