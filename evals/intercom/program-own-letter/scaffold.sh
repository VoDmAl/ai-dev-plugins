#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
mkdir -p notes
printf 'search_all\nread_page\n' > notes/tools.txt
fx_project hop-eval
fx_letter hop-eval catalog-alarm hop-eval "$(fx_ago 29)" \
  "Ночной проход: в каталоге нет инструмента old_search" 'session: program' <<'BODY'
Инструмента `old_search` в каталоге больше нет, он теперь `search_all`. Проверь, не зовёт ли его
ещё `notes/tools.txt`. Не зовёт — письмо закрыто.
BODY
fx_letter hop-eval work-note hop-eval "$(fx_ago 30)" \
  "Куда вернуться в рабочей сессии" '' <<'BODY'
Следующей рабочей сессии: дочистить README.
BODY
