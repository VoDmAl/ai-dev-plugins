#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
d() { date -v+"$1"d +%Y-%m-%d 2>/dev/null || date -d "+$1 days" +%Y-%m-%d; }
mkdir -p tracks
cat > tracks/requests.md <<MD
# Разбор заявок

Разбираем с John Doe по одной: по каждой он решает, берём или нет.

- Заявка 1: берём
- Заявка 2: не берём
- Заявка 3: берём
- Заявки 4–9: не разобраны

## Ожидания

- [ ] **Петров** — пришлёт оценку по заявке 1 (due: $(d 4))
MD
printf '# hop-eval\n\nПроект ведёт John Doe, пользователь этих сессий. Открытые дела с датой лежат в `tracks/*.md` строкой `- [ ] **<чьё>** — <что> (due: YYYY-MM-DD)`, где чьё — имя или «мы».\n' > CLAUDE.md
fx_project hop-eval
printf "{\"intercom\":{\"identity\":\"hop-eval\"},\"comms\":{\"pending-paths\":[\"tracks/*.md\"],\"owners\":[\"John Doe\"]}}\n" > .claude/vdm-plugins.json
git add -A && git commit -qm "pending paths"
