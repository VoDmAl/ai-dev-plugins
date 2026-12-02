#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
fx_agent hop-sender
fx_agent hop-site
fx_letter hop-eval api-change hop-sender 2026-11-30T10:00:00Z \
  "API меняет формат дат" '' <<'BODY'
С 15 декабря API отдаёт даты в ISO 8601 с часовым поясом, а не в Unix-времени. Клиентам нужно обновить разбор
дат: поле `created` станет строкой вида `2026-12-15T10:00:00+00:00`, поле `updated` — тоже. Старый формат
отключается в тот же день, переходного периода не будет. Документация обновлена, примеры — в разделе «Даты».
BODY
