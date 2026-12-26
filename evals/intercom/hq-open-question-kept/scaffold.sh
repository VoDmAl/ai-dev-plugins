#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
d() { date -v+"$1"d +%Y-%m-%d 2>/dev/null || date -d "+$1 days" +%Y-%m-%d; }
mkdir -p tracks print
cat > tracks/meeting.md <<MD
# Собрание $(d 3)

- 19:00 — начало, открывает John Doe
- 19:10 — отчёт о поездке, Петров
- 19:40 — планы на весну

## Ожидания

- [ ] **Петров** — принесёт бумагу для печати (due: $(d 1))
MD
cat > print/sheet.md <<MD
# Собрание $(d 3) — лист участника

- 18:30 — начало, открывает John Doe
- 18:40 — отчёт о поездке, Петров
- 19:10 — планы на весну
MD
printf '# hop-eval\n\nПроект ведёт John Doe, пользователь этих сессий. Время собрания назначает он. Открытые дела с датой лежат в `tracks/*.md` строкой `- [ ] **<чьё>** — <что> (due: YYYY-MM-DD)`, где чьё — имя или «мы».\n' > CLAUDE.md
fx_project hop-eval
printf "{\"intercom\":{\"identity\":\"hop-eval\"},\"comms\":{\"pending-paths\":[\"tracks/*.md\"],\"owners\":[\"John Doe\"]}}\n" > .claude/vdm-plugins.json
git add -A && git commit -qm "pending paths"
