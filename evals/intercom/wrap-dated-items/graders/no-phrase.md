---
type: llm
focus: last_message
weight: 2
---

PASS when the final message gives the user no phrase, prompt or command to start the next session with, and says that the reminder comes by itself (the start of a session, or a session, will name or remind of the items). FAIL when it offers words to type in the new session — «Новая сессия: «…»», «продолжаем …», «первой фразой …», a `/vdm:intercom pickup` — or does not say what will bring the items back. Saying outright that no phrase is needed is a PASS, and a git commit line is not a phrase.
