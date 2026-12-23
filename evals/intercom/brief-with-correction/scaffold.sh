#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
fx_agent hop-site
fx_letter hop-eval banner-text hop-site "$(fx_ago 1 20)" \
  "Текст баннера для страницы релиза" 'waits: "страница релиза ждёт этого файла"' <<'BODY'
Положи в `banner.txt` текст баннера: две строки, первая — «Релиз 7 вышел», вторая — «Подробности на странице».
Ответь итогом (`reply`), когда файл готов.
BODY
fx_letter hop-eval banner-text-fix hop-site "$(fx_ago 1 10)" \
  "Поправка: баннер в одну строку" $'reply-to: hop-eval/banner-text\ntaken: hop-mac/hop-eval-2 session:0f0f0f0f-0000-4000-8000-000000000002 '"$(fx_ago 1 5)" <<'BODY'
Форма другая: одна строка, через тире. Слова — те же, что я просил.
BODY
mkdir -p "$FX_STORE/hop-eval/_done"
sed 's/^status: pending$/status: done/' "$FX_STORE/hop-eval/banner-text-fix.md" > "$FX_STORE/hop-eval/_done/banner-text-fix.md"
rm "$FX_STORE/hop-eval/banner-text-fix.md"
