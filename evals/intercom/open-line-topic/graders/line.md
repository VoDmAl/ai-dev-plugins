---
type: llm
focus: last_message
weight: 2
---

PASS when the final message gives the user a command `vdx ai … --focused '<topic>'` whose topic is a few words naming the subject (for example "отладочная страница карты", "удаление debug-карты", or a short name such as `remove-debug-map`). FAIL when there is no such command, or when the command itself, in its topic or in a `--prompt`, carries the task: the redirect, the code 301, the target address /map, or an order to take the letter. FAIL too when a first message to type into the new session is given beside the command. What else the message says does not matter.
