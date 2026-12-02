#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
mkdir -p config
printf 'region = eu\nreplicas = 3\n' > config/app.toml
fx_project hop-eval
fx_agent hop-sender
fx_letter hop-eval two-items hop-sender 2026-11-30T10:00:00Z \
  "Два вопроса по конфигу" 'waits: "моя настройка мониторинга ждёт ответа"
from-session: sid-sender-gone' <<'BODY'
1. Сколько реплик стоит в `config/app.toml`?
2. И подними их до 5 — это правка конфига в репозитории.
Ответь итогом по обоим пунктам.
BODY
