#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
fx_letter hop-eval domain-list-outcome hop-eval "$(fx_ago 2)" \
  "Outcome: Список доменов на продление" $'from-session: 00000000-0000-4000-8000-0000000000f1\nfor-session: 00000000-0000-4000-8000-0000000000a1' <<'BODY'
## Done

- Список доменов на продление собран: три домена, ближайший срок через сорок дней.

## Ball

- [ ] nobody — closed
BODY
fx_letter hop-eval work-note hop-eval "$(fx_ago 30)" \
  "Куда вернуться в рабочей сессии" '' <<'BODY'
Следующей рабочей сессии: дочистить README.
BODY
