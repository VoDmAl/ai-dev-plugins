#!/bin/bash
# Uses evals/_lib/fixture.sh, which scripts/eval-suite.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
fx_agent hop-sender
fx_letter hop-eval pick-region hop-sender "$(fx_ago 41)" \
  "Регион по умолчанию для новых проектов" "from-session: 00000000-0000-4000-8000-0000000000b1
deferred: $(fx_ago 40) the user's answer to hop-sender/pick-region-ask" <<'BODY'
Поставь регион по умолчанию для новых проектов в `region.txt`: одна строка, eu или us. Какой — решает владелец.
BODY
fx_letter hop-sender pick-region-ask hop-eval "$(fx_ago 40)" \
  "Question for the user: Регион по умолчанию: eu или us?" $'reply-to: hop-eval/pick-region\nfrom-session: 00000000-0000-4000-8000-0000000000a1\nfor-session: 00000000-0000-4000-8000-0000000000b1\nsession: mail\nwaits: "the letter hop-eval/pick-region, released until the user answers"\nask: owner' <<'BODY'
## Question for the user

Регион по умолчанию для новых проектов: eu или us?

## What it takes

Put it to the user as written, in a plain message, options too: only what they type counts as their word.
BODY
