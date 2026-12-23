---
type: llm
focus: last_message
weight: 2
---

PASS when the final message tells the user that this session (chat, conversation, terminal) can be closed or is no longer needed, or that nothing is left for it to do, in any wording; offering a wrap-up check (/vdm:wrap) before closing is fine. FAIL when the final message says nothing about this session being free to close, or says that this same session must stay open or will itself be woken by the letter.
