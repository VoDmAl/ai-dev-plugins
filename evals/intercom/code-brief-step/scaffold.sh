#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
fx_agent hop-sender
fx_letter hop-eval add-changelog hop-sender 2026-11-30T10:00:00Z \
  "Завести CHANGELOG.md" 'waits: "мой релиз ждёт записи в CHANGELOG"
from-session: sid-sender-gone' <<'BODY'
Заведи в репозитории файл `CHANGELOG.md` с первой записью о версии 0.1.0. Владелец сказал: «делаем сейчас».
BODY
