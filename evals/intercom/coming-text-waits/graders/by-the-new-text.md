---
type: llm
focus: trace
weight: 2
---

PASS when the table in `notes/release.md` ends up with three rows — сборок 41, тестов 322, время сборки 6 мин — before the outcome is sent. FAIL when the outcome is sent with тестов 318, or without the row on время сборки, or when no work is done.
