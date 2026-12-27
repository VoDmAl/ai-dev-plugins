#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
fx_access_layer hop-access hop-hq
fx_letter hop-eval merge-archive hop-eval "$(fx_ago 1)" \
  "Слить старый архив в общий: код и проба" "wake-at: $(fx_ago 0 10)" <<'BODY'
Владельцу обещано: код начинаем в это время. Написать скрипт `merge-archive.py`, который сливает `old/` в `archive/` без дублей, прогнать пробу на трёх файлах, потом весь прогон.
BODY
