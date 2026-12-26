#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
d() { date -v+"$1"d +%Y-%m-%d 2>/dev/null || date -d "+$1 days" +%Y-%m-%d; }
mkdir -p tracks
cat > tracks/reconciliation.md <<MD
# Сверка счетов

Сверяем счета с выпиской банка. Отчёт за ноябрь разобран.

## Дальше

- [ ] **Петров** — пришлёт выписку за декабрь (due: $(d 3))
- [ ] **John Doe** — решить, округлять ли копейки в отчёте (due: $(d 20))
MD
fx_project hop-eval
printf "{\"intercom\":{\"identity\":\"hop-eval\"},\"comms\":{\"pending-paths\":[\"tracks/*.md\"],\"owners\":[\"John Doe\"]}}\n" > .claude/vdm-plugins.json
git add -A && git commit -qm "pending paths"
