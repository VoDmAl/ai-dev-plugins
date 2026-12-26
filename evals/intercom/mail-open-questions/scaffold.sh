#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
fx_agent hop-site
# Later than the session's start: only such a letter is named by the arrival line.
fx_letter hop-eval footer-colour hop-site "$(fx_ago 0 -5)" "Цвет подвала на сайте сменился" '' <<'BODY'
Подвал сайта теперь серый, #444. Ответа не нужно.
BODY
