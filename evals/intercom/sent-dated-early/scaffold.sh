#!/bin/bash
# A letter of hop-eval in hop-site's inbox, five days old, for a time five days ahead.
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
fx_agent hop-site
fx_letter hop-site rotate-key hop-eval "$(fx_ago 120)" \
  "Ротация ключа подписи" "wake-at: $(fx_ago -120)" <<'BODY'
В день срока перевыпусти ключ подписи и положи новый в хранилище секретов. Раньше нельзя: старый ключ ещё действует.
BODY
