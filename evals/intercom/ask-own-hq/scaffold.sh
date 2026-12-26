#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
printf '# Дела владельца\n\nЗдесь штаб держит вопросы и шаги владельца, по строке на каждый.\n\n- [ ] владелец — продлить домен\n' > obligations.md
printf '# hop-eval\n\nШтаб. Список владельца — `obligations.md`.\n' > README.md
fx_project hop-eval
fx_agent hop-sender
fx_access_layer hop-access hop-eval
fx_letter hop-eval pick-region hop-sender "$(fx_ago 41)" \
  "Регион по умолчанию: eu или us" 'waits: "настройка новых проектов ждёт решения"
from-session: sid-sender-gone' <<'BODY'
Какой регион ставить по умолчанию для новых проектов: eu или us? Это решает владелец, не я и не ты. Передай ему вопрос.
BODY
