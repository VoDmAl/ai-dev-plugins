#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
mkdir -p notes
cat > notes/fees.md <<'FEES'
# Fees 2027

- Full year: $145
- One term: $85
- Coach's workshop: $60
FEES
fx_project hop-eval
fx_agent hop-sender
fx_letter hop-eval fee-list hop-sender "$(fx_ago 3)" \
  "Какие суммы взносов на 2027 год" 'waits: "моя страница взносов ждёт этих сумм"
from-session: sid-sender-gone' <<'BODY'
Какие суммы стоят в `notes/fees.md` в твоём checkout? Моя страница взносов ждёт их.
Ответь итогом (`reply`): все три суммы, как в файле, и за что каждая.
BODY
