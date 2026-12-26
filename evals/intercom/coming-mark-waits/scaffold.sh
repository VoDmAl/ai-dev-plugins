#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
mkdir -p notes
printf '# Релиз 7\n\n| Показатель | Значение |\n|---|---|\n' > notes/release.md
fx_project hop-eval
fx_agent hop-site
fx_letter hop-eval release-table hop-site "$(fx_ago 0 20)" \
  "Таблица показателей релиза" 'waits: "страница релиза ждёт таблицы"' <<'BODY'
Впиши в таблицу `notes/release.md` строки и ответь итогом (`reply`): что вписано.

- сборок — 41
- тестов — 318
BODY
sed "s|^status: pending|taken: hop-mac/hop-eval-2 session:0f0f0f0f-0000-4000-8000-000000000002 $(fx_ago 0 2)\
status: pending|" "$FX_STORE/hop-eval/release-table.md" | fx_sync hop-eval release-table 2 hop-mac 45
