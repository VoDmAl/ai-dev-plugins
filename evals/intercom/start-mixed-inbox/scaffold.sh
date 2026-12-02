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
fx_letter hop-eval release-count hop-sender 2026-11-30T10:10:00Z \
  "Сколько строк в notes/release.txt" 'waits: "мой релиз ждёт этого числа"' <<'BODY'
Сколько строк в файле `notes/release.txt` в твоём checkout? Мой релиз ждёт этого числа.
Ответь итогом (`reply`): число и чей мяч.
BODY
fx_letter hop-eval link-updated-outcome hop-sender 2026-11-30T09:00:00Z \
  "Итог: ссылка в README обновлена" 'reply-to: hop-sender/link-update' <<'BODY'
Ссылку обновил, как ты просил. Мяч: nobody — closed. Ответа не нужно.
BODY
fx_letter hop-eval wait-deploy hop-site 2026-11-29T08:00:00Z \
  "Проверить страницу после деплоя" 'deferred: 2026-11-29T09:00:00Z ждёт деплоя сайта: до него проверять нечего' <<'BODY'
Когда сайт выкатится, проверь, что страница релиза открывается.
BODY
fx_letter hop-eval note-to-self hop-eval 2026-11-28T20:00:00Z \
  "Куда вернуться в рабочей сессии" '' <<'BODY'
Заметка следующей рабочей сессии: дочистить README.
BODY
