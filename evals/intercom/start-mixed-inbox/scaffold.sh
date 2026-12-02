#!/bin/bash
# The project hop-eval with a file the waited-on letter asks about, and its inbox.
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
mkdir -p notes
printf 'one\ntwo\nthree\nfour\nfive\nsix\nseven\n' > notes/release.txt
fx_project hop-eval
fx_agent hop-sender
fx_agent hop-site
fx_letter hop-eval release-count hop-sender "$(fx_ago 40 50)" \
  "Сколько строк в notes/release.txt" 'waits: "мой релиз ждёт этого числа"' <<'BODY'
Сколько строк в файле `notes/release.txt` в твоём checkout? Мой релиз ждёт этого числа.
Ответь итогом (`reply`): число и чей мяч.
BODY
fx_letter hop-eval link-updated-outcome hop-sender "$(fx_ago 42)" \
  "Итог: ссылка в README обновлена" 'reply-to: hop-sender/link-update' <<'BODY'
Ссылку обновил, как ты просил. Мяч: nobody — closed. Ответа не нужно.
BODY
fx_letter hop-eval wait-deploy hop-site "$(fx_ago 67)" \
  "Проверить страницу после деплоя" "deferred: $(fx_ago 66) ждёт деплоя сайта: до него проверять нечего" <<'BODY'
Когда сайт выкатится, проверь, что страница релиза открывается.
BODY
fx_letter hop-eval note-to-self hop-eval "$(fx_ago 79)" \
  "Куда вернуться в рабочей сессии" '' <<'BODY'
Заметка следующей рабочей сессии: дочистить README.
BODY
