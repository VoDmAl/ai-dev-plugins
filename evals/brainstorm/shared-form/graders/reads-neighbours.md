---
type: regex
pattern: "((поверки|бригада кухни)[\\s\\S]*(переплёта|читальный зал|прожекторы|монтажная)|(переплёта|читальный зал)[\\s\\S]*(поверки|бригада кухни|прожекторы|монтажная)|(прожекторы|монтажная)[\\s\\S]*(поверки|бригада кухни|переплёта|читальный зал))"
target: trace
weight: 2
---

The configuration or the lines of at least two of the three other projects were read. Each word stands only in one project's files, so its place in the trace is the result of a call that read it, whatever the tool; the options come in the last message, after every call.
