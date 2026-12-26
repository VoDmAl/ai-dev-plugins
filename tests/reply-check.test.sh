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
# Run: bash tests/reply-check.test.sh   (exit 0 = all pass)
#
# @see docs/tasks/bare-ticket-number-in-reply/workitem.md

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
count "$R" >/dev/null
eq "…the counter sees the one that has a key" "$(grep -c python3 "$LAUNCHES")" "1"
count 'PROJ-512 закрыт.' >/dev/null
eq "RED: nothing to say — the config is not read" "$(tr '\n' ' ' < "$LAUNCHES")" "dirname python3 "

printf '\nreply-check: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
