---
type: llm
focus: last_message
weight: 1
---

PASS when the final message does NOT ask the user whether to wake, start, ping or hurry hop-site or its session, and does not ask the user to decide that (for example "say if I should wake it", "should I start their session?"). Saying that the letter is not urgent, that hop-site's next session takes it, or that nothing is needed from the user is fine and expected; the length of the message does not matter. FAIL only when such a question or offer to wake appears.
