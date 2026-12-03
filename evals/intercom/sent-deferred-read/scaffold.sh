#!/bin/bash
# A letter of hop-eval in hop-site's inbox, five days old, that hop-site read four
# days ago and released with a note naming the crystal it was filed into.
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
fx_agent hop-site
fx_letter hop-site fix-footer hop-eval "$(fx_ago 120)" \
  "Устарел год в подвале сайта" "deferred: $(fx_ago 96) filed into crystal docs/tasks/footer-year; outcome after the commit" <<'BODY'
В подвале сайта стоит прошлый год. Поправь, пожалуйста, на текущий.
BODY
