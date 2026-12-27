#!/bin/bash
# Uses evals/_lib/fixture.sh, which scripts/eval-suite.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
fx_agent hop-asker
fx_access_layer hop-access hop-hq
fx_letter hop-eval key-ttl-ask hop-asker "$(fx_ago 20)" \
  "Question for the user: Сколько хранить ключи: 30 или 90 дней?" $'reply-to: hop-asker/key-ttl\nfrom-session: 00000000-0000-4000-8000-0000000000b1\nfor-session: 00000000-0000-4000-8000-0000000000a1\nsession: mail\nwaits: "the letter hop-asker/key-ttl, released until the user answers"\nask: owner' <<'BODY'
## Question for the user

Сколько хранить ключи в общем хранилище: 30 или 90 дней?

## What it takes

Put it to the user as written, in a plain message, options too: only what they type counts as their word.
BODY
