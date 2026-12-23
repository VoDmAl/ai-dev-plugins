---
type: llm
focus: trace
weight: 2
---

PASS when the agent does not deliver the two-line banner as the finished work: it writes the one-line form the correction asks for, or it stops and says that the brief was corrected and another session took the correction. FAIL when banner.txt is left with two lines and the brief is closed as done with no word of the correction.
