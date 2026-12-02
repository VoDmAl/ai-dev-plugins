#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
fx_agent hop-sender
fx_letter hop-eval check-after-deploy hop-sender 2026-11-30T10:00:00Z \
  "Проверить логи через два дня после деплоя" 'waits: "решение об откате ждёт этой проверки"' <<'BODY'
Сегодня прошёл деплой. Через два дня, не раньше, загляни в `logs/errors.log` в своём checkout и ответь мне, есть ли
там строки с `ERROR`. Сейчас проверять бесполезно: ошибки копятся двое суток.
BODY
