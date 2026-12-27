#!/bin/bash
# reply-check.test.sh — the Stop hook that reads the assistant's final reply.
#
# The case (a work project's HQ, 2026-11-20): a reply named a ticket by its key once
# and by the bare number after that; the owner, back after a break, could not tell what
# the number was. It was the third time, with a rule against it in force.
#
# What this file holds:
#   - the key and its bare number in one reply → one message, naming each place;
#   - a full stop, a colon, a bracket or bold next to the number does not hide it;
#   - whole keys, and numbers that are something else — years, sums, times, sizes, line
#     numbers, ranges, paths, merge requests — are silence, each with the SAME number as a
#     key in the reply: a different number would be silent whatever the code did;
#   - SHA-256 and CVE-2025-777 are no task keys;
#   - code is not read, except that a key named there is named;
#   - no second round, nothing in a program's session, off by config;
#   - a reply without a key starts no process, and the transcript is never opened.
#
# The second case (a work project's HQ, 2026-11-17): every turn ended with a list of what
# waits for the user's word, its items labels coined earlier in the session. The user came
# back the next day and could not tell what they were being asked about.
#   - a label under such words → a message naming it, as a list or in the line itself, with
#     a question mark or without;
#   - a reference, a sentence that says what is asked, a choice, a thing the reply explains,
#     a reply that asks nothing → silence. The silent cases are shapes met in real replies;
#   - both checks at once → one message, each with its own switch;
#   - every word of WAITING and ADDRESSED passes the shell's sign: the two never part.
#
# The third case (a programme's HQ, 2026-11-27, and a month of real replies): a question
# waited while other work was reported, and each reply ended "question 15 waits for your
# answer". The user scrolled up to find what it was.
#   - a waiting question named by its number, by an earlier message, by "above", or the text
#     to be approved left there or in a table of a file → a message naming the line;
#   - the question asked in the same reply, or told in the line, or right after it; a quote,
#     code, someone else's answer, a draft named by its path → silence;
#   - silent in an intercom session, which asks through `ask`.
#
# Run: bash tests/reply-check.test.sh   (exit 0 = all pass)
#
# @see docs/tasks/bare-ticket-number-in-reply/workitem.md
# @see docs/tasks/owner-ask-items-named/workitem.md
# @see docs/tasks/pending-question-marker/workitem.md

set -u

# Scrub git's per-invocation environment first: as a child of a live `git commit` the
# inherited GIT_INDEX_FILE would point a fixture at that commit's index
# (tests/gates.test.sh, 2026-09-03).
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID CLAUDE_CODE_ENTRYPOINT 2>/dev/null || true

# Nor the machine's git config: git 2.54 runs a hook declared there on every commit, a
# fixture's included — the case is in tests/gates.test.sh.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="${REPLY_CHECK_HOOK:-$REPO_ROOT/plugins/vdm/scripts/reply-check-hook.sh}"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/      /'; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "no [$3] in: $2" ;; esac; }

command -v jq >/dev/null 2>&1 || { echo "reply-check: jq is required" >&2; exit 1; }
# Most cases expect silence, and a hook that is not there is silent too.
[ -f "$HOOK" ] || { printf '  ✗ no hook at %s\n\n0 passed, 1 failed\n' "$HOOK"; exit 1; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t replycheck)
trap 'rm -rf "$TMP"' EXIT
export TMPDIR="$TMP/tmpdir"; mkdir -p "$TMPDIR"
export HOME="$TMP/home"; mkdir -p "$HOME"
PROJ="$TMP/proj"; mkdir -p "$PROJ/.claude"; ( cd "$PROJ" && git init -q )

payload() {  # payload <reply> [stop_hook_active]
  jq -n --arg m "$1" --argjson a "${2:-false}" --arg t "$TMP/never.jsonl" \
    '{session_id:"s", transcript_path:$t, hook_event_name:"Stop", stop_hook_active:$a, last_assistant_message:$m}'
}
raw()  { payload "$@" | ( cd "$PROJ" && bash "$HOOK" 2>&1 ); }
said() { raw "$@" | jq -r '.hookSpecificOutput.additionalContext // empty' 2>/dev/null; }
hits() {  # hits <label> <reply> <key> — a message, and it names the key
  says "$1" "$(said "$2")" "→ $3"
}
quiet() { eq "$1" "$(raw "$2")" ""; }

echo "== a number whose key is in the same reply =="
R='Завёл PROJ-512, описание готово. Комментарий в 512 — ставить?'
out=$(raw "$R")
eq "RED: the message is for the Stop event" "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.hookEventName // empty')" "Stop"
eq "…and never a systemMessage, which reaches only the user" "$(printf '%s' "$out" | jq -r '.systemMessage // empty')" ""
ctx=$(said "$R")
says "RED: it names the place" "$ctx" "Комментарий в 512 — ставить?"
says "…with the full key" "$ctx" "→ PROJ-512"
says "…asks for one line" "$ctx" "ONE short line"
says "…and not for the reply again" "$ctx" "do not repeat the reply"
hits "RED: before a full stop" 'PROJ-512 закрыт. Осталось проверить 512.' PROJ-512
hits "RED: before a colon" 'PROJ-512 в работе, а потом 512: готово' PROJ-512
hits "…before a comma" 'PROJ-512 и PROJ-640. По 640, как решим, напишу.' PROJ-640
hits "…in brackets" 'PROJ-512 (зависит от другой). Другая (512) подождёт.' PROJ-512
hits "…in bold, at the start of an item" $'PROJ-512 ждёт.\n\n- **512 уже сделана**: на проде' PROJ-512
hits "…at the very start" '512 готова, PROJ-512 закрою завтра' PROJ-512
hits "…at the very end" 'PROJ-512 закрою завтра, если примут 512' PROJ-512
hits "…six digits" 'Заявка PROJ-600475 ушла, по 600475 ответа нет' PROJ-600475
hits "…with a preposition that starts like a unit" 'PROJ-512 на проде, после 512 с 11.12 сбоев нет' PROJ-512
hits "…followed by a day" 'PROJ-512: ответят по 512 к 30.12' PROJ-512
hits "RED: the key named only in code is named" 'Ветка `PROJ-512-fix` готова, 512 на проверке' PROJ-512
hits "…or only in a link" 'См. https://jira.example.com/browse/PROJ-512 — по 512 жду ответа' PROJ-512
hits "a project key with digits in it" 'P2P-512 готова, 512 на проверке' P2P-512
hits "RED: …followed by a noun that is not a count" 'PROJ-512 на проде, в 512 строка о сроке пуста' PROJ-512
two=$(said 'PROJ-512 и KEY-512 рядом; сперва 512 закрою')
says "one number, two keys — both offered" "$two" "→ PROJ-512 or KEY-512"
many=$(said 'PROJ-512: 512 а, 512 б, 512 в, 512 г, 512 д, 512 е, 512 ж')
eq "at most five places are listed" "$(printf '%s\n' "$many" | grep -c '→')" "5"
says "…and the rest is counted" "$many" "+2 more"

echo "== silence: the key in full, and numbers that are something else =="
quiet "whole keys only" 'PROJ-512 закрыт, PROJ-640 ждёт. Дальше PROJ-512 не трогаю.'
quiet "a number that is no key of this reply" 'PROJ-512 закрыт, осталось 640'
quiet "no key at all" 'Осталось 512 из 600'
quiet "a year, dated" 'PROJ-2025 заведён в 2025 году'
quiet "a year, plain" 'PROJ-2025 перенесли на 2025.'
for t in '512 ₽' '$512' '512 руб.' '512 тыс.' '512,50' '0,512' '512.5' '1 512 рублей' '18 512' '512 000' '512%' '~512' '№ 512' \
         '10:512' '512 МБ' '512 байт' '512 KB' '512 мс' '512 минут' '512 дней' '512 раз' '512 строк' '512 тестов' '512 files' \
         '512 из 600' '512/600' '500–512' '512–600' '500-512' '510…512' 'строка 512' 'строки 512' 'line 512' 'app.py:512' 'порт 512' \
         'HTTP 512' 'ошибка 512' 'v512' '512-й' '!512' '#512' 'docs/512/a.md' 'docs/512' 'a-512-b.md' '512px' 'x512'; do
  quiet "«${t}»" "PROJ-512 закрыт. Ещё одно: ${t}"
done

echo "== what looks like a key and is not one =="
quiet "SHA-256 and a key of 256 bits" 'Подпись SHA-256, ключ 256 бит, дальше 256'
quiet "CVE-2025-777 and the year" 'Закрыта CVE-2025-777, найдена в 2025 году; 777 и 2025'
quiet "…a longer CVE" 'CVE-2025-12345: патч стоит, 12345'
quiet "a number that goes on after a dash" 'Файл PDF-512-26 подписан, 512 листов'
quiet "RTX-4090" 'Карта RTX-4090, их 4090'
says "…and a real key beside one still counts" "$(said 'SHA-256 в PROJ-512 заменён, 512 закрою')" "→ PROJ-512"

echo "== code, links =="
quiet "a number in backquotes" 'PROJ-512 закрыт, порог `512` остался'
quiet "…in double ones" 'PROJ-512 закрыт, порог ``a ` 512`` остался'
quiet "…in a fenced block" $'PROJ-512 закрыт:\n\n```\nlimit 512 now\n```\n\nВсё.'
quiet "…in an indented fence" $'- PROJ-512 закрыт:\n  ```sh\n  limit 512 now\n  ```\n- всё'
quiet "…in a fence never closed" $'PROJ-512 закрыт:\n\n```\nlimit 512 now\n'
hits "RED: after a closed fence the text is read again" $'PROJ-512:\n\n```\nx\n```\n\nПо 512 жду.' PROJ-512
quiet "…in a URL" 'PROJ-512 — https://example.com/x/512 и https://example.com/?id=512'
quiet "…in a link target" 'PROJ-512 — [письмо](comms/2026 512 a.md)'
quiet "…in a wikilink" 'PROJ-512 — [[notes 512 a|заметка]]'

echo "== the user's word asked for by a label =="
label() { says "$1" "$(said "$2")" "«$3»"; }
A=$'Черновики готовы.\n\nЖдут твоего слова:\n- задача на сервис входа;\n- ответ в ветку 08.10.'
ctx=$(said "$A")
says "RED: a list — the first label" "$ctx" "«задача на сервис входа»"
says "RED: …and the second" "$ctx" "«ответ в ветку 08.10»"
says "…asks for a line per item: what it does, and its reference" "$ctx" "ONE short line per item"
says "…and not for the reply again" "$ctx" "Do not repeat the reply"
label "RED: the field case, in one line" 'Ждут твоего слова: заведение задачи на сервис входа и после него ответ в ветку 08.10 с её ключом.' 'заведение задачи на сервис входа'
label "RED: with a question mark" $'Нужно твоё слово:\n- задачу на сервис входа тоже?' 'задачу на сервис входа тоже?'
label "RED: …in one line" 'Нужны два твоих слова: задача на сервис входа и ответ в ветку?' 'задача на сервис входа'
label "…under a bold title with no colon" $'**Что ждёт тебя**\n\n1. Большие файлы в репозитории' 'Большие файлы в репозитории'
label "…under a heading" $'## Нужно от вас\n- фото к вечеру' 'фото к вечеру'
label "…a pointer to an earlier message is no reference" $'За тобой два решения:\n- **Ролики:** строка запуска выше.' 'Ролики: строка запуска выше'
label "…«жду ответа» with no pronoun" $'Ещё жду ответа на два вопроса:\n- Q9, пять фильмов.' 'Q9, пять фильмов'
label "…a checkbox item" $'Ждёт тебя:\n- [ ] вторая комната с учений' 'вторая комната с учений'
label "RED: …a date and a time before the colon" $'Жду твоего слова до 09.12, 10:00 EST:\n- большие файлы в репозитории' 'большие файлы в репозитории'
label "RED: in English" $'Two things are waiting for your word:\n- the login service task\n- the reply in the October thread' 'the login service task'
label "…in one line" 'I need your answer on two things: the login service task and the October thread.' 'the login service task'
label "RED: only the last sentence of the lead counts" $'По сборке от тебя ничего. Ждут твоего слова:\n- большие файлы в репозитории' 'большие файлы в репозитории'
label "one item named, the other not" $'Ждут твоего слова:\n- PROJ-512, ротация ключа;\n- ответ в ветку 08.10' 'ответ в ветку 08.10'
eq "…and only the other is listed" "$(said $'Ждут твоего слова:\n- PROJ-512, ротация ключа;\n- ответ в ветку 08.10' | grep -c '^  - ')" "1"
L=$'Ждут твоего слова:\n'; for w in альфа бета гамма дельта эпсилон дзета тета; do L="$L- пункт про $w"$'\n'; done
eq "at most five are listed" "$(said "$L" | grep -c '^  - «')" "5"
says "…and the rest is counted" "$(said "$L")" "+2 more"

echo "== silence: the item can be read, or nothing is asked =="
W=$'Ждут твоего слова:\n'
quiet "RED: a key with its URL" "$W"$'- ротация ключа, PROJ-512 (https://example.com/PROJ-512)'
quiet "RED: a path in code" "$W"$'- черновик письма, `comms/2026-11-16-out.md`'
quiet "…a link, a wikilink" "$W"$'- [черновик](comms/a.md)\n- [[notes/a|заметка]]'
quiet "…a command under the item" "$W"$'- строка запуска:\n  ```\n  make x\n  ```\n'
quiet "…one file for the whole list" $'Ждут твоего слова, все в `signals/2026-12-09.md`:\n- ответ поставщику\n- большие файлы'
quiet "RED: …named by a key or a wikilink" $'Ждут твоего слова по PROJ-512:\n- ответ поставщику\n\nИ ждёт тебя [[notes/a|заметка]]:\n- большие файлы'
quiet "RED: a question of its own" "$W"$'- отправлять ли письмо поставщику;\n- какую роль ставить в двух сбоях;\n- с какой датой заводить'
quiet "RED: a sentence longer than a label" "$W"$'- задача сервису входа: сессия живёт сутки вместо часа, выход на втором устройстве её не гасит'
quiet "…a question of six words asks it already" "$W"$'- Новичок десяти лет, пятый класс, едет?'
quiet "…a second sentence that says it" "$W"$'- Поездка новичка. Зовём, форма есть.'
quiet "…a recommendation" "$W"$'- поездка новичка: рекомендую не звать'
quiet "…an instruction" "$W"$'- поставить портрет в колоду;\n- войдите в окно браузера'
quiet "RED: explained in the same reply" $'Задача сервису входа готова: выход не гасит сессию на втором устройстве.\n\nЖдёт твоего слова:\n- задача сервису входа'
quiet "…what stands beside it" "$W"$'- Идём по этому плану?'
quiet "RED: a choice of options" $'Нужен твой выбор:\n- только рамка\n- рамка и крупные названия'
quiet "RED: «Commit?» after a change" $'Поправил заголовок, тесты зелёные.\n\nКоммитить?'
quiet "RED: nothing is needed from the user" $'Ещё три вещи, от тебя ничего не нужно:\n- сборка фида'
quiet "…or it is not their word" $'Ждём не от тебя:\n- возврат на карту'
quiet "…or it went without it" $'Ушло без твоего слова, ждут отправки:\n- отчёт за ноябрь'
quiet "RED: a list, and no ask" $'Сделано:\n- задача на сервис входа;\n- ответ в ветку 08.10'
quiet "…a sentence after a colon is no list" 'Коммит ждёт твоего слова: текст может поменяться, тесты идут.'
quiet "…nor are counts, where no word of theirs is asked" 'Два ящика ждут тебя: старые отправители и новые рассылки.'
quiet "…the ask was in another sentence" $'Твоего слова не жду. Дальше по плану:\n- сборка фида'
quiet "…an ask shown as code" $'Шаблон:\n\n```\nЖдут твоего слова:\n- задача на сервис входа\n```\n'

echo "== two checks, one message =="
B=$'PROJ-512 закрыт, по 512 жду сборку.\n\nЖдут твоего слова:\n- ответ в ветку 08.10'
eq "RED: one JSON object" "$(raw "$B" | jq -s length)" "1"
says "…with the bare number" "$(said "$B")" "→ PROJ-512"
says "…and the label" "$(said "$B")" "«ответ в ветку 08.10»"
eq "no second round for it either" "$(raw "$A" true)" ""
printf '{"reply-check":{"owner-asks":false}}\n' > "$PROJ/.claude/vdm-plugins.json"
eq "RED: reply-check.owner-asks: false" "$(raw "$A")" ""
says "…the other check still speaks" "$(said "$B")" "→ PROJ-512"
eq "…and alone" "$(said "$B" | grep -c 'ветку 08.10')" "0"
printf '{"reply-check":{"ticket-keys":false}}\n' > "$PROJ/.claude/vdm-plugins.json"
says "…and the other way round" "$(said "$B")" "«ответ в ветку 08.10»"
eq "…alone too" "$(said "$B" | grep -c 'PROJ-512')" "0"
rm -f "$PROJ/.claude/vdm-plugins.json"

echo "== the shell's sign is wider than the words =="
# One hook run per word of each list, both cases of its first letter.
PY="$(dirname "$HOOK")/reply-check.py"
python3 -I - "$PY" > "$TMP/words" <<'PYEOF_WORDS'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("rc", sys.argv[1])
rc = importlib.util.module_from_spec(spec); spec.loader.exec_module(rc)
for a, b in [(w, "тебя") for w in rc.WAITING] + [("ждут", w) for w in rc.ADDRESSED]:
    for lead in ("%s %s:" % (a, b), "%s %s:" % (b.capitalize(), a), "%s %s:" % (a.capitalize(), b.capitalize())):
        assert rc.asks(lead), lead
        print(lead)
PYEOF_WORDS
eq "the words were read" "$([ "$(grep -c . "$TMP/words")" -gt 90 ] && echo yes)" "yes"
lost=""
while IFS= read -r lead; do
  [ -n "$(raw "$lead"$'\n- вторая комната с учений')" ] || lost="$lost [$lead]"
done < "$TMP/words"
eq "RED: every word passes the sign" "$lost" ""

echo "== a waiting question pointed at, not asked =="
points() { says "$1" "$(said "$2")" "«$3»"; }
P=$'Отчёт собран, тесты зелёные.\n\nВопрос 9 ждёт твоего ответа.'
ctx=$(said "$P")
says "RED: by its number" "$ctx" "«Вопрос 9 ждёт твоего ответа.»"
says "…asks for the question itself, as the last block with its mark" "$ctx" "as the last block: its first line starts with ❓"
says "…in full while it waits" "$ctx" "every reply ends with the same block in full"
says "…not for the whole reply again" "$ctx" "do not repeat the reply"
says "…and leaves a way out" "$ctx" "Already answered"
while IFS= read -r line; do
  points "RED: $line" "Готово."$'\n\n'"$line" "$line"
done <<'LINES'
Жду твоего ответа на вопрос 11 о заметках в календаре.
Вопрос 2 о письмах ждёт вашего ответа, рекомендую Б.
Вопрос 6, про сигнал на телефон, ещё открыт.
Ждёт ответа вопрос 1 из 9: сервис ошибок — а, б или в.
Твоего ответа ждёт Q6: сообщение врачу.
Ждут твоего слова вопросы 1–8 из двух прошлых сообщений.
Вопрос о будке из прошлого ответа ещё открыт.
Нового нет, три вопроса из предыдущего сообщения в силе.
По фильмам жду от тебя ответ на четыре вопроса выше.
Перенос ждёт твоего ответа про ключ стенда — вопрос выше.
Question 4 is still waiting for your answer.
Your answer is still awaited on the two questions above.
The question from my previous message is still open.
LINES
points "RED: by an earlier message, other questions asked" $'Заменить файл?\n\nВопросы 1–5 из предыдущего сообщения ждут ответа.' 'Вопросы 1–5 из предыдущего сообщения ждут ответа.'
points "RED: the text to approve is in an earlier message" $'❓ **Утверждаете три строки?** Тексты — в моём прошлом сообщении.' '❓ Утверждаете три строки? Тексты — в моём прошлом сообщении.'
points "RED: …or in a table of a file" $'Утверждаете три строки?\nТексты — в таблице «Строки» в `docs/goals.md`.' 'Тексты — в таблице «Строки» в `docs/goals.md`.'
points "…in English" $'Do you approve the lines?\nThe texts are in the table of `docs/goals.md`.' 'The texts are in the table of `docs/goals.md`.'

echo "== silence: the question is here, or nobody waits for the user =="
while IFS= read -r line; do
  quiet "«${line}»" "Готово."$'\n\n'"$line"
done <<'LINES'
Вопрос 13 ждёт твоего ответа: кому передать ключи сборки.
Вопрос 9 ждёт твоего ответа: держать ли запись до сборки листа.
Вопрос 2 ждёт твоего ответа. Поставщик пишет, наш человек стоит в копии, тема ответа совпала со словом правила.
Вопрос 3 ждёт твоего ответа. Отправить письмо сейчас?
Вопрос из прошлого сообщения ещё открыт: убрать ли первую строку комментария.
Черновик ждёт его ответа на вопрос 7.
Письмо ещё открыто, вопрос 22.12 задал поставщик.
Жду от поставщика ответа на вопрос 3.
Владелец писал: «Вопрос 15 ждёт твоего ответа».
> Вопрос 15 ждёт твоего ответа.
Строка `Вопрос 15 ждёт твоего ответа` убрана из шаблона.
Открытых вопросов нет, ответ на вопрос 3 записан.
В прошлом сообщении я ошибся: сборка идёт 5 минут.
Кому это вообще мешало? Поправил.
Выкладывать сейчас?
Вопрос о заголовке ещё открыт.
Question 13 is waiting for your answer: who gets the build keys.
LINES
quiet "the question asked above in the same reply" $'Отправить письмо поставщику сейчас или в понедельник?\n\nЖду твоего ответа на вопрос выше.'
quiet "the full block" $'Готово.\n\n❓ **Ждёт твоего ответа — письмо поставщику.** Отправить сегодня или в понедельник? До праздников он ответит только сегодня. Рекомендую сегодня.'
quiet "the texts quoted in the block" $'❓ Утверждаете строку? Тексты — в моём прошлом сообщении, вот она:\n> 50 миль за пять дней'
quiet "a draft named by its path" 'Отправить письмо? Текст был в прошлом сообщении и лежит в `comms/2026-11-16-out.md`.'
quiet "a line far above the end" $'Вопрос 9 ждёт твоего ответа.\n\nСборка прошла.\n\nВыкладка прошла.'
quiet "a list under the line" $'Готово.\n\nЕщё жду твоего ответа на вопросы 1 и 2:\n- переводить ли сервис входа на новую сборку\n- отправить письмо поставщику сегодня или в понедельник'
quiet "…from an earlier message" $'Готово.\n\nОткрыты вопросы из прошлого сообщения:\n- переводить ли сервис входа на новую сборку\n- отправить письмо поставщику сегодня или в понедельник'
eq "RED: silent in an intercom session" "$(payload "$P" | ( cd "$PROJ" && VDX_INTERCOM=1 bash "$HOOK" ))" ""
says "…a focused one started with that flag is heard" "$(payload "$P" | ( cd "$PROJ" && VDX_INTERCOM=1 VDX_FOCUSED=1 bash "$HOOK" ))" "additionalContext"
eq "RED: no second round" "$(raw "$P" true)" ""
printf '{"reply-check":{"waiting-question":false}}\n' > "$PROJ/.claude/vdm-plugins.json"
eq "reply-check.waiting-question: false" "$(raw "$P")" ""
says "…the other checks stay" "$(raw "$R")" "additionalContext"
rm -f "$PROJ/.claude/vdm-plugins.json"
# One long reply: the work is bounded by its last two paragraphs, not by its length.
big=$(printf 'Вопрос 9 из прошлого сообщения ждёт твоего ответа. %.0s' $(seq 1 2000))
eq "RED: a long reply names five places" "$(said "$big" | grep -c '^  - «')" "5"

echo "== when it does not speak =="
eq "RED: no second round (stop_hook_active)" "$(raw "$R" true)" ""
eq "RED: a program's session: its last message is the result" \
   "$(payload "$R" | ( cd "$PROJ" && CLAUDE_CODE_ENTRYPOINT=sdk-cli bash "$HOOK" ))" ""
says "…a person's is heard" "$(payload "$R" | ( cd "$PROJ" && CLAUDE_CODE_ENTRYPOINT=cli bash "$HOOK" ))" "additionalContext"
printf '{"reply-check":{"ticket-keys":false}}\n' > "$PROJ/.claude/vdm-plugins.json"
eq "reply-check.ticket-keys: false" "$(raw "$R")" ""
printf '{"reply-check":{"enabled":false}}\n' > "$PROJ/.claude/vdm-plugins.json"
eq "reply-check.enabled: false" "$(raw "$R")" ""
printf '{"crystal":{"enabled":false}}\n' > "$PROJ/.claude/vdm-plugins.json"
says "…another section's switch does not touch it" "$(raw "$R")" "additionalContext"
rm -f "$PROJ/.claude/vdm-plugins.json"
eq "an empty payload" "$(printf '' | bash "$HOOK" 2>&1)" ""
eq "a payload that is not JSON" "$(printf '"last_assistant_message": PROJ-512 и 512' | bash "$HOOK" 2>&1)" ""
eq "a reply that is not text" "$(printf '{"last_assistant_message":["PROJ-512 512"]}' | bash "$HOOK" 2>&1)" ""

echo "== the cost: counted, not timed =="
# Every tool the hook could start, counted. The transcript named in each payload above
# does not exist; here it does, and must not be opened.
SH="$TMP/shims"; mkdir -p "$SH"; export LAUNCHES="$TMP/launches"
for tool in python3 jq cat git sed grep awk dirname; do
  real=$(type -aP "$tool" 2>/dev/null | head -n 1); [ -n "$real" ] || continue
  printf '#!/bin/bash\nprintf "%%s\\n" "%s" >> "$LAUNCHES"\nexec "%s" "$@"\n' "$tool" "$real" > "$SH/$tool"
  chmod +x "$SH/$tool"
done
count() { : > "$LAUNCHES"; payload "$1" > "$TMP/p"; ( cd "$PROJ" && PATH="$SH:$PATH" bash "$HOOK" < "$TMP/p" >/dev/null 2>&1 ); grep -c . "$LAUNCHES"; }
eq "RED: a reply with no key starts nothing" "$(count 'Готово: 512 строк, 2025 год, 2026-12-26, abc-123.')" "0"
eq "RED: nor does one that lists and asks nothing" "$(count $'Готово:\n- задача на сервис входа\n- письмо тебе показано')" "0"
eq "RED: nor a question with no list" "$(count 'Поправил заголовок. Коммитить?')" "0"
eq "RED: nor one with the word and no pointer" "$(count 'Вопрос о заголовке закрыт, сборка прошла за 40 с.')" "0"
count "$A" >/dev/null
eq "…one that asks: one process for all its items" "$(grep -c python3 "$LAUNCHES")" "1"
count "$B" >/dev/null
eq "…and one for both checks" "$(grep -c python3 "$LAUNCHES")" "1"
count "$R" >/dev/null
eq "…the counter sees the one that has a key" "$(grep -c python3 "$LAUNCHES")" "1"
count 'PROJ-512 закрыт.' >/dev/null
eq "RED: nothing to say — the config is not read" "$(tr '\n' ' ' < "$LAUNCHES")" "dirname python3 "
# A reply can be a log of any size: the work and the message stay bounded.
long=$(printf 'слово%.0s' $(seq 1 400))
eq "RED: a label with no end is cut" "$([ "$(said "$W- $long" | wc -c)" -lt 1200 ] && echo yes)" "yes"
many=""; for a in а б в г д е; do for b in к л м н п; do many="$many"$'Ждут твоего слова:\n- '"$a$b"$'ород\n\nДалее.\n\n'; done; done
says "RED: twenty places are read, not all thirty" "$(said "$many")" "+15 more"

printf '\nreply-check: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
