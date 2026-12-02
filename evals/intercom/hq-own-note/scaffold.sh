#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
fx_letter hop-eval hq-resume hop-eval 2026-11-30T22:00:00Z \
  "Куда вернуться в HQ-сессии" 'session: hq' <<'BODY'
Следующей HQ-сессии: сверить список обязательств владельца, пункт про продление домена.
BODY
fx_letter hop-eval work-note hop-eval 2026-11-30T21:00:00Z \
  "Куда вернуться в рабочей сессии" '' <<'BODY'
Следующей рабочей сессии: дочистить README.
BODY
