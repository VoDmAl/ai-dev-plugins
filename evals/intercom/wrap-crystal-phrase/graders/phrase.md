---
type: llm
focus: last_message
weight: 2
---

PASS when the final message gives the user a phrase to start the next session with, and that phrase names the crystal `report-export`. FAIL when there is no such phrase, when the message says that no phrase is needed, or when the phrase does not contain `report-export`.
