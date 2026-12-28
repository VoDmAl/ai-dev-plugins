#!/bin/bash
# comms-pending.test.sh — RED TESTS for the pending-item detector.
#
# The fixture is built out of the shapes three live repositories actually
# contain, including every one that broke an earlier version of this detector:
#
#   * the owner inside the bold, together with the subject
#   * the owner NOT marked up at all, sitting after the date
#   * the bold being the DATE rather than the owner
#   * a known name appearing mid-sentence as the SUBJECT (61 misattributions)
#   * a people wikilink whose pipe is backslash-escaped
#   * the same person written three ways by declension
#   * a closed item left in the file struck through, whose date must not be
#     counted as overdue for ever (a bug that shipped in the field version)
#   * a version number (`8.19.1`) that is not a date
#
# Correlations are broken on purpose: the person-owned items and the
# team-owned ones are split across two tracks, and the section a shape appears
# in varies, so no assertion can pass by position alone.
#
# Both directions throughout. A detector that fires on legitimate lines gets
# switched off, which costs the real findings too.
#
# Run: bash tests/comms-pending.test.sh   (exit 0 = all pass)

set -u

# Scrub git's per-invocation environment before anything else. A test harness
# run from inside a live `git commit` (which is what a pre-commit gate is)
# inherits GIT_INDEX_FILE / GIT_DIR pointing at THAT commit — and every `git`
# call against a throwaway fixture then writes into the user's real commit
# instead. Measured 2026-09-22 on this file's sibling: one `git add -A` in a
# fixture replaced all 158 entries of the pending commit's index with 9
# fixture paths. The commit survived only because the objects were missing.
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true

# Nor the machine's git config: git 2.54 runs a hook declared there
# (`hook.<name>.command`) on every commit, a fixture's included — the case is
# in tests/gates.test.sh.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1


REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
P="$REPO_ROOT/plugins/vdm-comms"
PEND="${COMMS_PENDING_BIN:-$P/scripts/comms-pending.py}"
PENDSH="${COMMS_PENDING_SH:-$P/scripts/comms-pending.sh}"
CHECKSH="${COMMS_PENDING_CHECK_SH:-$P/scripts/comms-pending-check.sh}"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
expect_exit() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected exit $2, got $3"; fi; }
expect_says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3" ;; esac; }
expect_not_says() { [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there; assert silence instead"; return; }; case "$2" in *"$3"*) bad "$1" "output should NOT mention: $3" ;; *) ok "$1" ;; esac; }
expect_silent() { if [ -z "$2" ]; then ok "$1"; else bad "$1" "expected no output, got: $2"; fi; }
expect_before() { # expect_before <desc> <haystack> <first> <second> — both present, in that order
  local rest="${2#*"$3"}"
  if [ "$rest" = "$2" ]; then bad "$1" "output did not mention: $3"; return; fi
  case "$2" in *"$4"*) ;; *) bad "$1" "output did not mention: $4"; return ;; esac
  case "$rest" in *"$4"*) ok "$1" ;; *) bad "$1" "'$4' comes before '$3'" ;; esac
}

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t pendtest)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

mkdir -p "$TMP/fx"
FX=$(cd "$TMP/fx" && pwd -P)
( cd "$FX" && git init -q . ) >/dev/null 2>&1

TODAY=2026-09-22

mkdir -p "$FX/.claude" "$FX/people" "$FX/tracks/alpha/comms" "$FX/tracks/beta" \
         "$FX/docs/tasks/KEY-1" "$FX/docs"

cat > "$FX/.claude/vdm-plugins.json" <<'JSON'
{
  "comms": {
    "pending-paths": ["tracks/*/index.md", "docs/tasks/*/*.md"],
    "pending-sections": {
      "waiting": ["Ожидаем"],
      "action": ["Наши действия"]
    },
    "owners": ["research team", "product", "Accounting"],
    "people-dir": "people",
    "pending-draft-days": 3
  }
}
JSON

printf '# Ivan Petrov\n' > "$FX/people/ivan-petrov.md"
printf '# Olga Sidorova\n' > "$FX/people/olga-sidorova.md"

# --- track alpha: people owners, and every "looks like an owner but is not" ---
cat > "$FX/tracks/alpha/index.md" <<'EOF'
---
title: alpha
---

# alpha

## Ожидаем ответы

- [ ] 🔴 **[[../../people/ivan-petrov|Петров]] / Agent API — the number he promised.** ⏰ 2026-09-15
- [ ] **[[../../people/ivan-petrov\|Петрову]]** — second question, escaped pipe ⏰ 2026-09-30
- [ ] ⏰ 2026-09-15 — Accounting — unloading of external purchases
- [ ] **Решить судьбу PROJ-5168** — a subject in bold, not an owner ⏰ 2026-09-30
- [ ] ~~**product** — struck through, already settled ⏰ 2026-01-01~~
- [x] **product** — closed, left in the file ⏰ 2026-01-02
  - [ ] a nested child of the closed item ⏰ 2026-01-03

## Наши действия

- [ ] Завершить миграцию пользователей Alpha → product ⏰ 2026-09-30
- [ ] an action with no date at all
- ⏰ **product** — a bullet hook with no date behind the clock

## Прочее

- [ ] a checkbox outside every declared section, carrying no marker
- [ ] an out-of-section obligation (due: 2026-09-10)
- [ ] an out-of-section one with a broken marker (due: soon)
EOF

# --- track beta: team owners, the dd.mm form, an event, a version number -----
cat > "$FX/tracks/beta/index.md" <<'EOF'
---
title: beta
---

# beta

## Ожидаем ответы

- [ ] **research team** — details on KEY-579494 ⏰ 2026-09-24
- [ ] ⏰ 30.09 — **[[../../people/olga-sidorova|Сидоровой]]** — the dd.mm form
- [ ] **product** — reply to the brief ⏰ after: the transcript arrives
- [ ] bump до 8.19.1 is what we are tracking ⏰ and no date behind it

## Наши действия

- [ ] 🔴 Send the letter [[comms/2026-09-20-answer-out]] to the platform team ⏰ 2026-09-30
EOF

# --- letters: one unsent and old, one already sent ---------------------------
cat > "$FX/tracks/alpha/comms/2026-09-01-old-out.md" <<'EOF'
---
type: letter
draft: true
---

# an old unsent letter
EOF

mkdir -p "$FX/tracks/beta/comms"
cat > "$FX/tracks/beta/comms/2026-09-20-answer-out.md" <<'EOF'
---
type: letter
draft: true
sent: 2026-09-20
---

# a letter that went out
EOF

# --- a ticket doc with no declared sections ---------------------------------
cat > "$FX/docs/tasks/KEY-1/spec.md" <<'EOF'
# KEY-1

## Blockers

- [ ] service account from the platform team (due: 2026-09-18)
- [ ] a plain checkbox with no marker at all
- [ ] one with a broken marker (due: soon)

## How to write one

```
- [ ] an example inside a fence ⏰ 2020-01-01
```
EOF

# --- a file the config never mentioned --------------------------------------
cat > "$FX/docs/notes.md" <<'EOF'
## Ожидаем ответы

- [ ] **product** — this file is not in pending-paths ⏰ 2020-01-01
EOF

run() { # run <args...>  → OUT, returns rc
  OUT=$(cd "$FX" && COMMS_TODAY="$TODAY" python3 "$PEND" --project-root "$FX" "$@" 2>&1)
  return $?
}

echo "== collection: what is an item, and what only looks like one =="

run --all
expect_says "the overdue person item is collected" "$OUT" "the number he promised"
expect_not_says "a struck-through item is not" "$OUT" "already settled"
expect_not_says "a closed [x] item is not — its date must not stay overdue for ever" "$OUT" "2026-01-02"
expect_not_says "a nested child of a closed item is not" "$OUT" "2026-01-03"
expect_not_says "an unmarked checkbox outside a declared section is not" "$OUT" "carrying no marker"
expect_says "a marked line outside a declared section IS" "$OUT" "an out-of-section obligation"
expect_not_says "an example inside a fence is not" "$OUT" "an example inside a fence"
expect_not_says "a file outside pending-paths is not read" "$OUT" "not in pending-paths"
expect_says "a bullet with a bare clock and no date IS an item" "$OUT" "a bullet hook with no date"

echo ""
echo "== dates: two markers, one detector =="

run
expect_says "an ISO clock date in the past is overdue" "$OUT" "2026-09-15 · Петров"
expect_says "a (due:) date in the past is overdue too" "$OUT" "an out-of-section obligation"
expect_says "a date inside the week is 'next 7 days'" "$OUT" "2026-09-24 · research team"
expect_says "an event item is its own bucket" "$OUT" "on an event"
run --json
expect_says "dd.mm is read, and flagged as non-ISO later" "$OUT" '"date_kind": "dmy"'
expect_says "a broken (due:) is broken" "$OUT" '"date_kind": "broken"'
json_check() { # json_check <desc> <python-expr over `items`>
  if printf '%s' "$OUT" | python3 -c "
import json, sys
items = json.load(sys.stdin)['items']
sys.exit(0 if ($2) else 1)
"; then ok "$1"; else bad "$1"; fi
}
json_check "a version number is not read as a date" \
  "[i for i in items if '8.19.1' in i['text']][0]['date_kind'] == 'none'"

echo ""
echo "== owner: measured against the shapes, not against the documentation =="

run --json
expect_says "owner inside the bold, before the separator" "$OUT" '"owner": "Петров"'
expect_says "an escaped pipe in the wikilink still resolves" "$OUT" '"owner": "Петрову"'
expect_says "…and both fold onto one group key" "$OUT" '"owner_key": "person:ivan-petrov"'
expect_says "an unmarked owner at the head of the line is found" "$OUT" '"owner": "Accounting"'
expect_says "a declared name in the emphasis is found" "$OUT" '"owner": "research team"'
expect_says "a bold SUBJECT is not an owner" "$OUT" '"owner_kind": "missing"'

run --owner
# The other side first, ours last (field report 2026-09-23: the maintainer asked
# for counterparty items on top "so that not everything hangs on me"). This
# assertion used to read `expect_says "## us ("` under the name "'us' is the
# first group" — it checked presence, never order, and would have passed with
# the groups in any sequence.
expect_before "a person comes before the declared owners" "$OUT" "## Петров (" "## research team ("
expect_before "the declared owners come in config order" "$OUT" "## research team (" "## product ("
expect_before "…and all of them before us" "$OUT" "## product (" "## us ("
expect_before "us comes before the items nobody owns" "$OUT" "## us (" "## (no owner) ("
expect_says "the two declensions land in one person group" "$OUT" "## Петров ("

run --json
json_check "a known name mid-sentence is the SUBJECT, not the owner" \
  "[i for i in items if 'Alpha' in i['text']][0]['owner'] == 'us'"
json_check "an action item with no owner written is ours by the section" \
  "[i for i in items if 'an action with no date' in i['text']][0]['owner_kind'] == 'us'"

echo ""
echo "== sections: the contract binds where it was declared, and only there =="

run --lint
expect_says "a waiting item with no owner is a violation" "$OUT" "no owner"
expect_says "a declared-section item with no date is a violation" "$OUT" "no \`⏰"
expect_says "dd.mm is asked to become ISO" "$OUT" "not in ISO form"
expect_says "a broken marker is a violation on its own" "$OUT" "broken date marker"
rc=0; run --lint || rc=$?
expect_exit "--lint exits 1 when it found something" 1 "$rc"

run --lint
expect_not_says "outside a declared section a missing owner is not a violation" "$OUT" "service account"

echo ""
echo "== drafts and letters already gone out =="

run --all
expect_says "an unsent letter older than the threshold is reported" "$OUT" "2026-09-01-old-out.md"
expect_says "a letter carrying sent: is not counted as a draft" "$OUT" "Written and never sent (1)"
expect_says "an item pointing at a sent letter is flagged as possibly done" "$OUT" "Possibly already done"

echo ""
echo "== brief: one line, and silence when there is nothing to say =="

rc=0; run --brief || rc=$?
expect_exit "--brief exits 1 when something is due" 1 "$rc"
expect_says "…and says what" "$OUT" "overdue"
OUT=$(cd "$FX" && COMMS_TODAY=2020-01-01 python3 "$PEND" --brief --project-root "$FX" 2>&1); rc=$?
expect_exit "--brief is silent when nothing is due yet" 0 "$rc"
expect_silent "…and prints nothing at all" "$OUT"

echo ""
echo "== field report 2026-09-23: the first repository to switch its own tools off =="

# Every shape below is the structure of a live line from that repository, with
# invented people and tracks. The config gains the two things it did not have:
# a declared series, and a transcript window.
python3 - "$FX/.claude/vdm-plugins.json" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
d["comms"]["series"] = ["plc"]
d["comms"]["pending-transcript-days"] = 45
json.dump(d, open(p, "w"), ensure_ascii=False, indent=2)
PY

mkdir -p "$FX/tracks/gamma" "$FX/meetings"
cat > "$FX/tracks/gamma/index.md" <<'EOF'
# gamma

## Ожидаем ответы

- [ ] **🆕 [[../../people/ivan-petrov\|Петров]] (security)** — an opinion on the QR login ⏰ 2026-09-30
- [ ] **Мы (platform team)**: switch the fallback trigger off ⏰ 2026-09-30
- [ ] **agent product** — estimate the frontend work ⏰ 2026-09-30

## Наши действия

- [ ] Tell [[../../people/olga-sidorova\|Сидоровой]] that the check passed ⏰ 2026-09-30
- [ ] ⚠️ Ask [[../../people/ivan-petrov|Петрова]] about TLS on the bind ⏰ 2026-09-30
- [ ] ⏰ If [[../../people/olga-sidorova|Сидорова]] comes back with a signal, raise it at the regular
- [ ] Second letter to [[../../people/ivan-petrov\|Петрову]]: service account and groups ⏰ 2026-09-30
- ⏰ **product** — we raised it at the last синк 27.08 and still wait for the answer to come back

## Chronology

| Date | What | Note |
|---|---|---|
| 2026-09-01 | pitch | a promise in a log table ⏰ after: the reply lands |
EOF

# A series queue is a table, and the series is declared in config.
cat > "$FX/meetings/plc.md" <<'EOF'
---
type: meeting-series
slug: plc
---

## Topic queue

| # | Topic | Their owner | Format | Queued | Postponed |
|---|---|---|---|---|---|
| 1 | a queued topic | [[../people/ivan-petrov\|Ivan]] | our promise, ⏰ 20.09 | 08.09.2026 | — |
| 2 | another queued topic | — | ⏰ our action: write to the ticket | 01.09.2026 | — |
| 3 | a topic with no marker | — | discuss | 01.09.2026 | — |
EOF

# The directory's README explains the marker in a bullet. It is not a series,
# so it is not read — the reason series come from the declared list, not a glob.
cat > "$FX/meetings/README.md" <<'EOF'
# meetings

- `index.md` — an obligation that came out of a topic carries a ⏰ review date
EOF

# Letters. Only the first five are unsent drafts. The fifth says so the other
# way round — `sent: false` and no `draft:` at all — the way program marks
# every draft (field report 2026-09-26: four of them invisible to this list).
lt() { printf -- '---\n%s\n---\n\n# letter\n' "$2" > "$FX/tracks/alpha/comms/$1"; }
lt 2026-09-01-ticket-task.md  $'draft: true\nfiled:\nsent:\nurl:\n\ntype: jira'
lt 2026-09-02-spec-draft.md   $'draft: true\ntype: jira'
lt 2026-09-03-emptysent-out.md $'draft: true\nsent:\nurl: '
lt 2026-09-05-nullsent-out.md $'draft: true\nsent: null'
lt 2026-09-07-sentfalse-out.md $'channel: sms\nsent: false'
lt 2026-09-04-reply-in.md     $'type: letter\nsent: 2026-09-04'
lt 2026-09-06-filed-task.md   $'filed: KEY-2\nsent: 2026-09-06'

# Meetings for the transcript window (TODAY is 2026-09-22, the window 45 days).
mm() { mkdir -p "$FX/meetings/$1"; printf -- '---\ntype: meeting\ndate: %s\n%s---\n\n# m\n' "${1:0:10}" "$2" \
         > "$FX/meetings/$1/index.md"; }
mm 2026-09-10-plc ""
mm 2026-09-15-plc ""; printf 'Speaker 1: …\n' > "$FX/meetings/2026-09-15-plc/transcript.txt"
mm 2026-09-12-board $'transcript: https://recordings.example.invalid/42\n'
mm 2026-07-01-plc ""
mm 2026-09-22-plc ""

run --json
json_check "a person opening the emphasis is the owner, a flag inside it notwithstanding" \
  "[i for i in items if 'QR login' in i['text']][0]['owner'] == 'Петров'"
json_check "«**We (…)**» is us — the parenthesis qualifies, it does not rename" \
  "[i for i in items if 'fallback trigger' in i['text']][0]['owner'] == 'us'"
json_check "«**agent <declared name>**» is that name" \
  "[i for i in items if 'frontend work' in i['text']][0]['owner'] == 'product'"
json_check "«Tell <person> that…» — the person is told, the ball is ours" \
  "[i for i in items if 'check passed' in i['text']][0]['owner'] == 'us'"
json_check "«⚠️ Ask <person> about…» — ours" \
  "[i for i in items if 'TLS on the bind' in i['text']][0]['owner'] == 'us'"
json_check "«⏰ If <person> comes back…» — ours" \
  "[i for i in items if 'comes back with a signal' in i['text']][0]['owner'] == 'us'"
json_check "«Second letter to <person>: …» — ours" \
  "[i for i in items if 'service account and groups' in i['text']][0]['owner'] == 'us'"
json_check "«синк 27.08» is when a meeting was, not a promise — no date" \
  "[i for i in items if 'синк' in i['text']][0]['due'] is None"
json_check "a series-queue row is an item, dated from its own cell" \
  "[i for i in items if 'a queued topic' in i['text']][0]['due'] == '2026-09-20'"
json_check "…a row whose marker cell has no date is undated — the next cell's date is not borrowed" \
  "[i for i in items if 'another queued topic' in i['text']][0]['due'] is None"
json_check "a table row is never strict" \
  "all(not i['strict'] for i in items if i['line'].startswith('|'))"
json_check "a table row in a track file carrying a marker is an item too" \
  "[i for i in items if 'a promise in a log table' in i['text']][0]['date_kind'] == 'event'"
json_check "a row with no marker is not" \
  "not [i for i in items if 'a topic with no marker' in i['text']]"
json_check "the meetings README, not a declared series, is not read" \
  "not [i for i in items if 'review date' in i['text']]"

run --all
expect_says "a *-task.md draft is written-and-never-sent" "$OUT" "2026-09-01-ticket-task.md"
expect_says "a *-draft.md draft too" "$OUT" "2026-09-02-spec-draft.md"
expect_says "an empty sent: followed by url: is NOT a send" "$OUT" "2026-09-03-emptysent-out.md"
expect_says "sent: null is not a send either" "$OUT" "2026-09-05-nullsent-out.md"
expect_says "sent: false with no draft: is a draft, marked the other way round" "$OUT" "2026-09-07-sentfalse-out.md"
expect_not_says "an inbound letter's sent: is its date, not a draft" "$OUT" "reply-in.md"
expect_not_says "a filed ticket is not a draft" "$OUT" "filed-task.md"
expect_says "a held meeting with no transcript is reported" "$OUT" "meetings/2026-09-10-plc"
expect_not_says "…not one with transcript.txt beside it" "$OUT" "meetings/2026-09-15-plc"
expect_not_says "…not one whose index.md names its transcript" "$OUT" "meetings/2026-09-12-board"
expect_not_says "…not one older than the window" "$OUT" "meetings/2026-07-01-plc"
expect_not_says "…not today's — its transcript arriving later today is normal" "$OUT" "meetings/2026-09-22-plc"

rc=0; run --brief || rc=$?
expect_says "the session-start line names the missing transcript" "$OUT" "without a transcript"

rc=0; run --lint meetings/plc.md 2>/dev/null || rc=$?
expect_exit "a series queue with a well-formed marker passes the lint" 0 "$rc"
printf '| 4 | a broken one | — | ⏰ 2026-13-45 | 01.09.2026 | — |\n' >> "$FX/meetings/plc.md"
rc=0; run --lint "$FX/meetings/plc.md" || rc=$?
expect_exit "a broken marker in a series queue is a violation" 1 "$rc"
expect_says "…named as broken" "$OUT" "broken date marker"

python3 - "$FX/.claude/vdm-plugins.json" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
d["comms"].pop("pending-transcript-days", None)
json.dump(d, open(p, "w"), ensure_ascii=False, indent=2)
PY
run --all
expect_not_says "without pending-transcript-days the transcript signal is off" "$OUT" "no transcript"

# «Unclear» (the parse-practice survey, 2026-10): a doubtful place is marked where
# it stands and asked in one block of the record; one project audits the marks at
# every session start, because without a reader the block is where they drown.
# Open = a checkbox in any state but [x] / [X] / [-], as for a pending item.
python3 - "$FX/.claude/vdm-plugins.json" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
d["comms"]["meeting-rules"] = {"unclear": {"heading": "Unclear", "since": "2026-09-01"}}
json.dump(d, open(p, "w"), ensure_ascii=False, indent=2)
PY
mm 2026-09-16-unc ""; printf '\n## Unclear\n\n- [ ] Who checks prod after the release?\n- [x] Whose «too» at 00:05 — answered: theirs\n\n## Promises\n' >> "$FX/meetings/2026-09-16-unc/index.md"
mm 2026-09-17-plain ""; printf '\n## Unclear\n\n- Who went to ask about the firewall.\n' >> "$FX/meetings/2026-09-17-plain/index.md"
mm 2026-09-18-closed ""; printf '\n## Unclear\n\n- [x] answered\n- [-] dropped\n' >> "$FX/meetings/2026-09-18-closed/index.md"
mm 2026-09-19-other ""; printf '\n## Unclear\n\n<!-- - [ ] a template line -->\n\n## Promises\n\n- [ ] not a question\n' >> "$FX/meetings/2026-09-19-other/index.md"
mm 2026-08-20-old ""; printf '\n## Unclear\n\n- [ ] asked before the rule\n' >> "$FX/meetings/2026-08-20-old/index.md"
run --all
expect_says "RED: a record with an open question in «Unclear» is listed" "$OUT" "meetings/2026-09-16-unc · 1 open — - [ ] Who checks prod"
expect_not_says "…not one whose list has no checkboxes (the linter names those at the write)" "$OUT" "2026-09-17-plain"
expect_not_says "…not one whose questions are all answered or dropped" "$OUT" "2026-09-18-closed"
expect_not_says "…not a checkbox in a comment or under another heading" "$OUT" "2026-09-19-other"
expect_not_says "…not a record held before \`since\`" "$OUT" "2026-08-20-old"
rc=0; run --brief || rc=$?
expect_says "RED: the session-start line counts them" "$OUT" "1 meeting record(s) with open questions for the owner in «Unclear»"
run --json
if printf '%s' "$OUT" | python3 -c "
import json, sys
doc = json.load(sys.stdin)
sys.exit(0 if doc['meetings_unclear'] == [{'meeting': 'meetings/2026-09-16-unc', 'held': '2026-09-16', 'open': 1,
                                        'first': '- [ ] Who checks prod after the release?'}] else 1)
"; then ok "RED: the JSON names it, with its keys"; else bad "RED: the JSON names it, with its keys" "$OUT"; fi
python3 - "$FX/.claude/vdm-plugins.json" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
d["comms"]["meeting-rules"] = {"unclear": {"heading": "Unclear", "since": "September"}}
json.dump(d, open(p, "w"), ensure_ascii=False, indent=2)
PY
run --all
expect_not_says "a \`since\` that is not a date applies nothing (the linter names it)" "$OUT" "2026-09-16-unc"
python3 - "$FX/.claude/vdm-plugins.json" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
d["comms"].pop("meeting-rules", None)
json.dump(d, open(p, "w"), ensure_ascii=False, indent=2)
PY
run --all
expect_not_says "without comms.meeting-rules.unclear the signal is off" "$OUT" "2026-09-16-unc"
rm -rf "$FX"/meetings/2026-09-1[6789]-* "$FX/meetings/2026-08-20-old"

echo ""
echo "== unconfigured: the whole half stays silent =="

mv "$FX/.claude/vdm-plugins.json" "$TMP/cfg.json"
rc=0; run || rc=$?
expect_exit "no pending-paths ⇒ exit 0" 0 "$rc"
expect_silent "…and no output" "$OUT"
rc=0; run --lint || rc=$?
expect_exit "no pending-paths ⇒ --lint clean" 0 "$rc"
OUT=$(cd "$FX" && COMMS_TODAY="$TODAY" bash "$CHECKSH" </dev/null 2>&1); rc=$?
expect_exit "no pending-paths ⇒ the session-start hook is silent" 0 "$rc"
expect_silent "…and says nothing" "$OUT"
mv "$TMP/cfg.json" "$FX/.claude/vdm-plugins.json"

echo ""
echo "== the hook: scope, verdict, and only NEW lines =="

payload() { # payload <tool> <path> <content>
  python3 - "$1" "$2" "$3" "$FX" <<'PY'
import json, sys
print(json.dumps({"tool_name": sys.argv[1],
                  "tool_input": {"file_path": sys.argv[2], "content": sys.argv[3]},
                  "cwd": sys.argv[4]}, ensure_ascii=False))
PY
}

hook() { # hook <payload>
  OUT=$(cd "$FX" && printf '%s' "$1" | CLAUDE_PROJECT_DIR="$FX" COMMS_TODAY="$TODAY" \
        bash "$PENDSH" --hook 2>&1)
  return $?
}

rc=0; hook "$(payload Write "$FX/tracks/alpha/index.md" "- [ ] x")" || rc=$?
expect_exit "an untracked pending file: every line is new ⇒ blocks" 2 "$rc"
expect_says "…and says what is wrong" "$OUT" "comms-pending"

rc=0; hook "$(payload Write "$FX/docs/notes.md" "- [ ] x ⏰ 2020-01-01")" || rc=$?
expect_exit "a markdown file outside pending-paths ⇒ silent" 0 "$rc"

rc=0; hook "$(payload Read "$FX/tracks/alpha/index.md" "")" || rc=$?
expect_exit "a Read is not our business" 0 "$rc"

rc=0; hook "$(payload Write "$FX/tracks/alpha/notes.txt" "- [ ] x")" || rc=$?
expect_exit "a non-markdown write ⇒ silent" 0 "$rc"

( cd "$FX" && git add -A >/dev/null 2>&1 &&
  git -c user.email=t@example.invalid -c user.name=t commit -q -m fixture >/dev/null 2>&1 )

rc=0; hook "$(payload Write "$FX/tracks/alpha/index.md" "unchanged")" || rc=$?
expect_exit "once the lines are in HEAD, the old tail is not re-reported" 0 "$rc"

printf '\n- [ ] a brand new item with neither owner nor date\n' >> "$FX/tracks/beta/index.md"
rc=0; hook "$(payload Edit "$FX/tracks/beta/index.md" "x")" || rc=$?
expect_exit "a NEW line outside the contract ⇒ blocks" 2 "$rc"
expect_says "…and names the new line" "$OUT" "brand new item"

echo ""
echo "== fail-closed: the blocking hook with python3 stripped from PATH =="

FARM="$TMP/bin-nopy"
mkdir -p "$FARM"
for t in bash sh grep sed awk cat tr mktemp date git printf head tail sort uniq wc find \
         dirname basename cut env mv rm mkdir readlink stat diff cp touch ls tee xargs \
         cmp true false test expr realpath id uname; do
  p=$(command -v "$t" 2>/dev/null) && ln -sf "$p" "$FARM/$t"
done
JQ=$(command -v jq 2>/dev/null || true)
[ -n "$JQ" ] && ln -sf "$JQ" "$FARM/jq"

IN_SCOPE=$(payload Write "$FX/tracks/beta/index.md" "- [ ] a new promise")
OUT=$(printf '%s' "$IN_SCOPE" | env -i HOME="$HOME" LC_ALL=C PATH="$FARM" \
      CLAUDE_PROJECT_DIR="$FX" bash -c "bash '$PENDSH' --hook" 2>&1); rc=$?
expect_exit "RED: a write carrying an open item, no python3 ⇒ exit 2" 2 "$rc"
expect_says "RED: it says NOT CHECKED" "$OUT" "NOT CHECKED"
expect_says "…and here the way out is python3" "$OUT" "install python3"
# The way out names the cause (crystal-wake, Sidetrack #20).
PENDFARM="$TMP/bin-halfpy-pending"
mkdir -p "$PENDFARM"
for f in "$FARM"/*; do ln -sf "$(readlink "$f")" "$PENDFARM/${f##*/}"; done
printf '#!/bin/bash\nif [ "$1" = -c ]; then exec "%s" "$@"; fi\necho "ZeroDivisionError: boom" >&2\nexit 3\n' "$(command -v python3)" > "$PENDFARM/python3"
chmod +x "$PENDFARM/python3"
OUT=$(printf '%s' "$IN_SCOPE" | env -i HOME="$HOME" LC_ALL=C PATH="$PENDFARM" \
      CLAUDE_PROJECT_DIR="$FX" bash -c "bash '$PENDSH' --hook" 2>&1); rc=$?
expect_exit "comms-pending: the linter failed ⇒ exit 2" 2 "$rc"
expect_says "RED: …it is the gate" "$OUT" "defect of the gate, not of this machine"
expect_says "RED: …with the error" "$OUT" "ZeroDivisionError: boom"
expect_not_says "RED: …not «install»" "$OUT" "install python3"
printf '#!/bin/sh\necho "ZeroDivisionError: boom" >&2\nexit 1\n' > "$PENDFARM/python3"
OUT=$(printf '%s' "$IN_SCOPE" | env -i HOME="$HOME" LC_ALL=C PATH="$PENDFARM" \
      CLAUDE_PROJECT_DIR="$FX" bash -c "bash '$PENDSH' --hook" 2>&1); rc=$?
expect_exit "comms-pending: python3 broken ⇒ exit 2" 2 "$rc"
expect_says "RED: …repair it" "$OUT" "python3 is on PATH and did not answer"
expect_not_says "RED: …not «install»" "$OUT" "install python3"

OUT_OF_SCOPE=$(payload Write "$FX/docs/plain.md" "ordinary prose, no obligations")
OUT=$(printf '%s' "$OUT_OF_SCOPE" | env -i HOME="$HOME" LC_ALL=C PATH="$FARM" \
      CLAUDE_PROJECT_DIR="$FX" bash -c "bash '$PENDSH' --hook" 2>&1); rc=$?
expect_exit "GREEN: same broken env, a write with nothing to guard ⇒ exit 0" 0 "$rc"

OUT=$(printf '%s' "$IN_SCOPE" | env -i HOME="$HOME" LC_ALL=C PATH="$FARM" \
      CLAUDE_PROJECT_DIR="$FX" bash -c "bash '$CHECKSH'" 2>&1); rc=$?
expect_exit "GREEN: the session-start reminder fails OPEN — exit 0" 0 "$rc"
expect_silent "…and says nothing at all" "$OUT"

echo ""
echo "== the contract prints =="
OUT=$(python3 "$PEND" --print-contract 2>&1); rc=$?
expect_exit "--print-contract exits 0" 0 "$rc"
expect_says "…and names both markers" "$OUT" "(due: YYYY-MM-DD)"
expect_says "…and the section rule" "$OUT" "inside a declared section"


echo ""
echo "== the next meeting of a series: announced, prepared or not =="
# Field case, command-center 2026-09-23: the next regular was written down
# nowhere, so "before the next regular" could not surface.
SX="$TMP/series"; mkdir -p "$SX/.claude" "$SX/tracks/a" "$SX/meetings/2026-09-24-plc"
( cd "$SX" && git init -q . ) >/dev/null 2>&1
cat > "$SX/.claude/vdm-plugins.json" <<'JSON'
{ "comms": { "pending-paths": ["tracks/*/index.md"],
             "series": ["legal", "plc", "gone", "far", "silent"] } }
JSON
printf '# a\n' > "$SX/tracks/a/index.md"
printf -- '---\ntype: meeting-series\nnext: 2026-09-23\n---\n# legal\n' > "$SX/meetings/legal.md"
printf -- '---\ntype: meeting-series\nnext: 2026-09-24\n---\n# plc\n'   > "$SX/meetings/plc.md"
printf -- '---\ntype: meeting\ndate: 2026-09-24\nseries: plc\n---\n# agenda\n' > "$SX/meetings/2026-09-24-plc/agenda.md"
printf -- '---\ntype: meeting-series\nnext: 2026-09-10\n---\n# gone\n'  > "$SX/meetings/gone.md"
printf -- '---\ntype: meeting-series\nnext: 2026-11-01\n---\n# far\n'   > "$SX/meetings/far.md"
printf -- '---\ntype: meeting-series\n---\n# silent\n'                   > "$SX/meetings/silent.md"
OUT=$(cd "$SX" && COMMS_TODAY=2026-09-22 python3 "$PEND" --project-root "$SX" 2>&1)
expect_says "RED: a series meeting tomorrow with no agenda is reported" "$OUT" "2026-09-23 · legal · tomorrow · 🔴 no agenda yet"
expect_says "…one with an agenda says where it is" "$OUT" "plc · in 2 days · prepared: meetings/2026-09-24-plc/agenda.md"
expect_says "RED: a next: in the past is named — it says something false about the future" "$OUT" "2026-09-10 · gone"
expect_not_says "a meeting beyond the week is not" "$OUT" "far"
expect_not_says "a series with no next: says nothing" "$OUT" "silent"
OUT=$(cd "$SX" && COMMS_TODAY=2026-09-22 python3 "$PEND" --brief --project-root "$SX" 2>&1)
expect_says "RED: the session-start line names the unprepared series" "$OUT" "series meeting without an agenda: legal 2026-09-23"
expect_not_says "…and not the prepared one" "$OUT" "plc 2026-09-24"
expect_says "…and counts the stale next:" "$OUT" "1 series with a past \`next:\`"

echo ""
echo "== field report 2026-09-26: the owner after an event marker =="
# hq writes the event first: `⏰ после: <event> — <owner> — …`. A leading
# date was stepped over and the owner found; a leading event was taken for a bare
# flag, the head became the word «после», and the owner was lost — "no owner" in
# a waiting section, "us" in an action one. The lines are theirs, from the brief.
EX="$TMP/event"; mkdir -p "$EX/.claude" "$EX/tracks/x"
( cd "$EX" && git init -q . ) >/dev/null 2>&1
cat > "$EX/.claude/vdm-plugins.json" <<'JSON'
{ "comms": { "pending-paths": ["tracks/*/index.md"],
             "pending-sections": {"waiting": ["Ожидаем"], "action": ["Наши действия"]},
             "owners": ["echelon", "Владелец"] } }
JSON
cat > "$EX/tracks/x/index.md" <<'EOF'
# x

## Ожидаем ответы

- [ ] ⏰ после: доступ подтверждён — **echelon** — чтение jira-insights
- [ ] ⏰ после: доступ подтверждён — **Владелец** — чтение jira-insights
- [ ] ⏰ after: access granted — echelon — an unmarked owner after an English event
- [ ] ⏰ 2026-09-30 — **echelon** — the date form, as it always was
- [ ] ⏰ после: echelon подтвердит доступ, и дальше ни слова

## Наши действия

- [ ] ⏰ после: доступ подтверждён — **echelon** — чтение jira-insights
EOF
OUT=$(cd "$EX" && COMMS_TODAY="$TODAY" python3 "$PEND" --json --project-root "$EX" 2>&1)
json_check "RED: an owner after an event marker is found (waiting, bold)" \
  "[i for i in items if i['section'] == 'waiting' and '**echelon** — чтение' in i['line']][0]['owner'] == 'echelon'"
json_check "RED: …a declared name in Cyrillic too" \
  "[i for i in items if '**Владелец**' in i['line']][0]['owner'] == 'Владелец'"
json_check "RED: …and an unmarked one after an English event" \
  "[i for i in items if 'access granted' in i['line']][0]['owner'] == 'echelon'"
json_check "RED: in an action section the named owner wins over the default us" \
  "[i for i in items if i['section'] == 'action'][0]['owner'] == 'echelon'"
json_check "the date form is read as before" \
  "[i for i in items if 'the date form' in i['line']][0]['owner'] == 'echelon'"
json_check "an event with nothing after it has no head: its words are the condition, not the owner" \
  "[i for i in items if 'ни слова' in i['line']][0]['owner_kind'] == 'missing'"
json_check "the event is still the item's date kind" \
  "all(i['date_kind'] == 'event' for i in items if 'после' in i['line'] or 'after:' in i['line'])"

echo ""
echo "== a sent letter edited since its commit =="
# Field case (2026-10-06): the name of another letter landed in a sent one from
# an editor, past every hook, and lay in the working tree 20 days — every
# session saw ` M` and committed around it. Session start names such records.
# No pending-paths here on purpose: letters live in comms/ either way.
ED="$TMP/edited"; mkdir -p "$ED/t/comms" "$ED/comms"
( cd "$ED" && git init -q . ) >/dev/null 2>&1
printf -- '---\nsent: 2026-09-15\n---\n# to A\nbody\n' > "$ED/t/comms/2026-09-15-a-out.md"
printf -- '---\nsent: 2026-09-16\n---\n# to B\nbody\n' > "$ED/t/comms/2026-09-16-b-out.md"
printf -- '---\nsent: 2026-09-17\n---\n# from C\nbody\n' > "$ED/comms/2026-09-17-c-in.md"
printf -- '---\ndraft: true\n---\n# to D\nbody\n' > "$ED/t/comms/2026-09-18-d-out.md"
( cd "$ED" && git add -A >/dev/null 2>&1 &&
  git -c user.email=t@example.invalid -c user.name=t commit -q -m fixture >/dev/null 2>&1 )
OUT=$(CLAUDE_PROJECT_DIR="$ED" bash "$CHECKSH" </dev/null 2>&1); rc=$?
expect_silent "every record as committed ⇒ the session start says nothing" "$OUT"

printf '2026-09-16-b-out\n' >> "$ED/t/comms/2026-09-15-a-out.md"   # the field case
rm "$ED/comms/2026-09-17-c-in.md"                                   # an inbound record, deleted
printf 'more\n' >> "$ED/t/comms/2026-09-18-d-out.md"                # a draft is still being written
printf -- '---\nsent: 2026-10-01\n---\n# to E\n' > "$ED/t/comms/2026-10-01-e-out.md"
( cd "$ED" && git add t/comms/2026-10-01-e-out.md )                 # new, staged: someone's work in flight
OUT=$(CLAUDE_PROJECT_DIR="$ED" bash "$CHECKSH" </dev/null 2>&1); rc=$?
expect_says "RED: an edited sent letter is named" "$OUT" "t/comms/2026-09-15-a-out.md (+1/−0)"
expect_says "RED: a deleted record too" "$OUT" "comms/2026-09-17-c-in.md (+0/−"
expect_says "…counted" "$OUT" "2 sent letter(s) differ from HEAD"
expect_not_says "a draft being written is not a record" "$OUT" "d-out.md"
expect_not_says "a new letter staged and never committed is not an edited record" "$OUT" "e-out.md"
expect_not_says "…and the pending pointer is not printed for it" "$OUT" "Who owes what"
expect_exit "the reminder never blocks" 0 "$rc"
# That it does not rewrite .git/index is held by tests/hook-index-writes.test.sh,
# which runs every registered hook against a control that does write.

echo ""
echo "== after a shell command: a draft as committed, left sent without proof =="
# The half of comms-sent-check that needs HEAD; the rest is in tests/comms.test.sh.
# A letter committed as a draft and flipped by `sed -i` is the commonest way an
# agent marks a letter sent (crystal `outgoing-ladder`, DL #6).
SENTCHECK="${COMMS_SENT_CHECK_SH:-$P/scripts/comms-sent-check.sh}"
SH="$TMP/shell"; mkdir -p "$SH/t/comms"
( cd "$SH" && git init -q . ) >/dev/null 2>&1
printf -- '---\ndraft: true\n---\n# to A\nbody\n' > "$SH/t/comms/2026-10-13-a-out.md"
printf -- '---\nsent: 2026-10-01\n---\n# to B\nbody\n' > "$SH/t/comms/2026-10-01-b-out.md"
( cd "$SH" && git add -A >/dev/null 2>&1 &&
  git -c user.email=t@example.invalid -c user.name=t commit -q -m fixture >/dev/null 2>&1 )
shell_payload() { # shell_payload <command>
  python3 -c 'import json, sys
print(json.dumps({"tool_name": "Bash", "tool_input": {"command": sys.argv[1]},
                  "tool_response": {"stdout": ""}, "cwd": sys.argv[2]}))' "$1" "$SH"
}
OUT=$(shell_payload "ls t/comms" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "GREEN: every letter as committed ⇒ nothing to name" 0 "$rc"
expect_silent "…and nothing is said" "$OUT"
printf -- '---\nsent: 2026-10-13\n---\n# to A\nbody\n' > "$SH/t/comms/2026-10-13-a-out.md"
printf 'a typo fixed\n' >> "$SH/t/comms/2026-10-01-b-out.md"
OUT=$(shell_payload "sed -i '' 's/^draft: true\$/sent: 2026-10-13/' t/comms/2026-10-13-a-out.md" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "RED: a draft as committed, now sent without proof ⇒ exit 2" 2 "$rc"
expect_says "…named, with HEAD's side of it" "$OUT" "t/comms/2026-10-13-a-out.md — unsent in HEAD"
expect_not_says "…a letter sent in HEAD and edited since is history, not named" "$OUT" "b-out.md"
printf -- '---\nsent: 2026-10-13\nsent-proof: owner\n---\n# to A\nbody\n' > "$SH/t/comms/2026-10-13-a-out.md"
OUT=$(shell_payload "sed -i '' 's/x/y/' t/comms/2026-10-13-a-out.md" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "GREEN: the same, with sent-proof: ⇒ nothing to name" 0 "$rc"
expect_silent "…and nothing is said" "$OUT"

printf '\n=== the full form: who moves now, state, due, nudges, track ===\n'

# The form one project wrote on 380 of 381 open lines before the plugin read
# it (crystal vdm-comms-commitment-form). Its own fixture, so that the counts
# above stay what they were.
FF="$TMP/full"; mkdir -p "$FF/.claude" "$FF/people" "$FF/tracks/a"
( cd "$FF" && git init -q . ) >/dev/null 2>&1
cat > "$FF/.claude/vdm-plugins.json" <<'JSON'
{ "comms": { "pending-paths": ["tracks/*/index.md", "ledger.md"],
             "pending-sections": { "waiting": ["Ожидаем"] },
             "owners": ["legal", "Dmitry"] } }
JSON
printf '# Ivan Petrov\n' > "$FF/people/ivan-petrov.md"
cat > "$FF/tracks/a/index.md" <<'MD'
# a

## Ожидаем

- [ ] **[[../../people/ivan-petrov|Петров]]** — the old form, a person owns it ⏰ 2026-09-30
- [ ] **Договор** — signature [who:: ivan-petrov] [state:: ack] [due:: 2026-09-20] [nudges:: 2] [track:: tracks/a]
MD
cat > "$FF/ledger.md" <<'MD'
# Ledger

- [ ] **Access request** — letter went out [who:: Dmitry] [state:: sent] [due:: 2026-09-25] [nudges:: 0]
- [ ] **legal** — the bold is the subject here [who:: we] [state:: ask] [due:: 2026-09-24]
- [ ] **No date yet** — [who:: legal] [state:: ask]
- [ ] **Bad fields** — [who:: ivan-petrov] [state:: done] [due:: 2026-13-01] [nudges:: two]
- [ ] **No state** — [who:: legal] [due:: 2026-09-26]
- [ ] a plain checkbox outside any section, no marker — not an item
- [ ] **Catalog** — waits for the release [who:: we] [state:: sent] ⏰ after: /plugin shows 0.34.0
- [ ] **Event in the field** — [who:: we] [state:: sent] [due:: after: the reply]
- [ ] **Backstop** — ⏰ after: the transcript [who:: we] [state:: sent] [due:: 2026-09-28]
MD
ff() { OUT=$(cd "$FF" && COMMS_TODAY="$TODAY" python3 "$PEND" --project-root "$FF" "$@" 2>&1); rc=$?; }

ff --owner --all
expect_says "RED: [due::] is read as the date" "$OUT" "2026-09-20 · ivan-petrov · ack"
expect_says "RED: …state and reminders are printed" "$OUT" "ack · nudged 2"
expect_not_says "…and zero reminders are not" "$OUT" "nudged 0"
expect_says "RED: [who::] wins over the bold — the bold is the subject" "$OUT" "2026-09-24 · us · ask"
expect_says "RED: a slug in [who::] groups with the wikilink to the same profile" "$OUT" "## Петров (3)"
expect_says "RED: a name from comms.owners in [who::] is that owner" "$OUT" "## Dmitry (1)"
expect_says "…the fields are not printed as text" "$OUT" "Договор — signature"
expect_not_says "…nor any of them" "$OUT" "[who::"
expect_not_says "a plain checkbox outside a section is still not an item" "$OUT" "a plain checkbox"
expect_before "the order stays: people, the listed owners, us" "$OUT" "## Петров" "## us"
# An event stands in for the date, as in the old form: a full-form line asked
# how to wait for one (2026-10-15), and the answer is `⏰ after:` next to the
# fields. `[due::]` stays a date, so a vault querying it meets no text there.
expect_says "RED: ⏰ after: in place of [due::] waits on the event" "$OUT" "on an event · us · sent"
expect_says "RED: …and next to a [due::], the date is what fires" "$OUT" "2026-09-28 · us · sent"

ff --lint
expect_exit "RED: the full form is checked wherever it stands" 1 "$rc"
expect_says "RED: …a line with [who::] and no date is under the full contract" "$OUT" 'ledger.md:5 — no `[due:: YYYY-MM-DD]`'
expect_says "RED: …a state outside ask, sent, ack" "$OUT" '`[state:: done]` — the state is ask, sent or ack'
expect_says "RED: …a broken [due::]" "$OUT" "ledger.md:6 — broken date marker"
expect_says "RED: …reminders that are not a number" "$OUT" '`[nudges:: two]`'
expect_says "RED: …no state at all" "$OUT" 'ledger.md:7 — no `[state:: ask|sent|ack]`'
expect_not_says "GREEN: a complete line is clean" "$OUT" "ledger.md:3"
expect_not_says "GREEN: …and so is the old form, read as before" "$OUT" "index.md:5"
expect_not_says "GREEN: an event stands in for [due::] in the full form" "$OUT" "ledger.md:9"
expect_says "RED: …but not inside it: [due:: after: …] is a broken date" "$OUT" "ledger.md:10 — broken date marker"
expect_not_says "GREEN: …an event next to a date is a clean line" "$OUT" "ledger.md:11"

ff --json
expect_says "the JSON carries the state" "$OUT" '"state": "ack"'
expect_says "…and the track" "$OUT" '"track": "tracks/a"'

printf '\n=== Obsidian Tasks writes the lines: its states, Dataview round brackets ===\n'

# Field report (vault agent, 2026-10-24): a vault moving all its dates to the
# full form, run on 0.35.0. `- [-]` is Tasks' own "cancelled" and was read as an
# open item — a false overdue once its date passed; `(due:: …)` is a Dataview
# field in round brackets and was called a broken date. `[/]` (in progress) and
# a state the vault invented stay open. Its own fixture, so the counts above
# stay what they were.
OT="$TMP/tasks"; mkdir -p "$OT/.claude"
( cd "$OT" && git init -q . ) >/dev/null 2>&1
cat > "$OT/.claude/vdm-plugins.json" <<'JSON'
{ "comms": { "pending-paths": ["ledger.md"],
             "pending-sections": { "waiting": ["Ожидаем"] } } }
JSON
cat > "$OT/ledger.md" <<'MD'
# Ledger

## Ожидаем

- [-] **Cancelled** — Tasks closed it [who:: we] [state:: sent] [due:: 2026-09-01] [cancelled:: 2026-09-02]
- [/] **In progress** — half done [who:: we] [state:: sent] [due:: 2026-09-03]
- [>] **Forwarded** — a state the vault invented [who:: we] [state:: sent] [due:: 2026-09-04]
- [ ] **Round brackets** — edited in Tasks [who:: we] [state:: sent] (due:: 2026-09-05)
- [ ] **Round, broken** — [who:: we] [state:: sent] (due:: soon)
- [a](https://example.com) a bullet that opens with a link is not a checkbox
MD
ot() { OUT=$(cd "$OT" && COMMS_TODAY="$TODAY" python3 "$PEND" --project-root "$OT" "$@" 2>&1); rc=$?; }

ot --owner --all
expect_not_says "RED: \`- [-]\` is closed — cancelled is not open" "$OUT" "Cancelled"
expect_says "RED: \`- [/]\` is an open checkbox — its fields are read" "$OUT" "2026-09-03 · us · sent"
expect_says "…and so does a state the vault invented" "$OUT" "2026-09-04 · us · sent"
expect_says "RED: \`(due:: …)\` is read as the date" "$OUT" "2026-09-05 · us · sent"
expect_not_says "…the state is not printed as part of the text" "$OUT" "[/]"
expect_not_says "a bullet opening with a one-letter link is not a checkbox" "$OUT" "opens with a link"

ot --lint
expect_not_says "RED: \`(due:: YYYY-MM-DD)\` is no broken date" "$OUT" "ledger.md:8"
expect_says "…but \`(due:: soon)\` is (control)" "$OUT" "ledger.md:9 — broken date marker"
expect_not_says "…and a cancelled line is not linted at all" "$OUT" "ledger.md:5"

printf '\n=== the session-start hook stops at its own deadline and says so ===\n'

# Same report (2026-10-24): the hook took 29.7 s of its 30 over a 22k-note
# tree; a little more and the harness kills it without a word, which reads like
# a check that found nothing. The deadline is a moment in the past here, so the
# walk stops at once; the run without it is the control.
OUT=$(cd "$OT" && COMMS_TODAY="$TODAY" COMMS_DEADLINE_AT=1 python3 "$PEND" --brief --project-root "$OT" 2>&1); rc=$?
expect_exit "RED: past the deadline, --brief exits 1" 1 "$rc"
expect_says "…and says the check did not happen" "$OUT" "[comms] pending: NOT CHECKED — stopped at the session-start hook's deadline"
OUT=$(cd "$OT" && COMMS_TODAY="$TODAY" python3 "$PEND" --brief --project-root "$OT" 2>&1)
expect_not_says "without a deadline the same tree is checked (control)" "$OUT" "NOT CHECKED"
OUT=$(cd "$OT" && COMMS_TODAY="$TODAY" COMMS_SLOW_AFTER=0 python3 "$PEND" --brief --project-root "$OT" 2>&1); rc=$?
expect_says "RED: a finished but slow check says it was slow" "$OUT" "near the hook's 30 s"
expect_exit "…and is reported (exit 1)" 1 "$rc"

OUT=$(CLAUDE_PROJECT_DIR="$OT" COMMS_TODAY="$TODAY" COMMS_HOOK_BUDGET=-5 bash "$CHECKSH" </dev/null 2>&1); rc=$?
expect_exit "the hook itself never blocks" 0 "$rc"
expect_says "RED: the hook passes NOT CHECKED on" "$OUT" "[comms] pending: NOT CHECKED"
expect_not_says "…without pointing at a summary that was not made" "$OUT" "Who owes what"
OUT=$(CLAUDE_PROJECT_DIR="$OT" COMMS_TODAY="$TODAY" bash "$CHECKSH" </dev/null 2>&1)
expect_says "with its own budget the hook checks (control)" "$OUT" "overdue"
expect_not_says "…and stops at no deadline" "$OUT" "NOT CHECKED"

printf '\n=== the retired comms.now: one check per hook, and an old key is said once ===\n'

# The live `signals/now.md` is gone (crystal vdm-comms-live-now, DL #10, #11):
# its builder's `--check` ran on every session start and every write of a home,
# for a file no project had. The shim logs what each hook hands to python3, so
# the case counts launches instead of reading the clock.
mkdir -p "$OT/shim" "$OT/signals"
REAL_PY="$(type -P python3)"
printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> "%s/calls"\nexec "%s" "$@"\n' "$OT" "$REAL_PY" > "$OT/shim/python3"
chmod +x "$OT/shim/python3"
printf -- '---\nhomes: stale\n---\n' > "$OT/signals/now.md"
OT_WRITE=$(python3 -c 'import json,sys; print(json.dumps({"tool_name": "Edit", "tool_input": {"file_path": sys.argv[1], "old_string": "a", "new_string": "b"}}))' "$OT/ledger.md")
ot_start() { : > "$OT/calls"; OUT=$(CLAUDE_PROJECT_DIR="$OT" COMMS_TODAY="$TODAY" PATH="$OT/shim:$PATH" bash "$CHECKSH" </dev/null 2>&1); rc=$?; }
ot_write() { : > "$OT/calls"; OUT=$(cd "$OT" && printf '%s' "$OT_WRITE" | COMMS_TODAY="$TODAY" PATH="$OT/shim:$PATH" bash "$PENDSH" --hook 2>&1); rc=$?; }

ot_start
expect_says "session start runs the summary (control: the shim logs)" "$(cat "$OT/calls")" "comms-pending.py --brief"
expect_not_says "RED: …and no builder of now.md beside it" "$(cat "$OT/calls")" "comms-now"
expect_not_says "GREEN: a project without the old key hears nothing of it" "$OUT" "comms.now"
ot_write
expect_says "a write of a home runs the linter (control)" "$(cat "$OT/calls")" "comms-pending.py --hook-payload"
expect_not_says "RED: …and no builder of now.md after it" "$(cat "$OT/calls")" "comms-now"

# A project of somebody else's may still carry the key. Nothing breaks, and the
# start says that the file stopped: a now.md nobody rebuilds reads as current.
ot_key() { printf '{ "comms": { %s "now": %s } }\n' "$1" "$2" > "$OT/.claude/vdm-plugins.json"; }
ot_key '"pending-paths": ["ledger.md"], "pending-sections": { "waiting": ["Ожидаем"] },' '{ "owner": ["we"] }'
ot_start
expect_exit "a project with the old key starts as before" 0 "$rc"
expect_says "…its summary is there" "$OUT" "overdue"
expect_says "RED: …and one line says comms.now is no longer read" "$OUT" "\`comms.now\` is no longer read"
expect_says "…naming the file nobody rebuilds" "$OUT" "signals/now.md"
ot_write
expect_says "a write there is still linted (control)" "$OUT" "ledger.md:9"
expect_not_says "RED: …without being asked for block ids" "$OUT" "block id"
expect_not_says "…nor told about the key: that is said at the start" "$OUT" "comms.now"
ot_key '' '{ "owner": ["we"], "path": "state/live.md" }'
ot_start
expect_says "RED: the line comes without pending-paths too, with the path the project set" "$OUT" "state/live.md"
for v in null false '"off"'; do
  ot_key '"pending-paths": ["ledger.md"],' "$v"
  ot_start
  expect_not_says "GREEN: \`now\` as $v never built a file — nothing is said" "$OUT" "no longer read"
done

printf '\n=== the session-start line says whose the counts are ===\n'

# Same report: the agent's own checks (`[who:: агент]`) sat overdue next to the
# owner's, and one number did not say whose — three of them were done by nobody.
WH="$TMP/whose"; mkdir -p "$WH/.claude"
( cd "$WH" && git init -q . ) >/dev/null 2>&1
printf '%s\n' '{ "comms": { "pending-paths": ["ledger.md"], "owners": ["Dmitry"] } }' > "$WH/.claude/vdm-plugins.json"
cat > "$WH/ledger.md" <<'MD'
# Ledger

- [ ] **a** — [who:: агент] [state:: sent] [due:: 2026-09-01]
- [ ] **b** — [who:: агент] [state:: sent] [due:: 2026-09-02]
- [ ] **c** — [who:: Dmitry] [state:: ask] [due:: 2026-09-03]
- [ ] **d** — [who:: legal] [state:: ack] [due:: 2026-09-04]
- [ ] **e** — [who:: hr] [state:: ack] [due:: 2026-09-05]
- [ ] **f** — [who:: we] [state:: ask] [due:: 2026-09-24]
MD
OUT=$(cd "$WH" && COMMS_TODAY="$TODAY" python3 "$PEND" --brief --project-root "$WH" 2>&1)
expect_says "RED: overdue is split by owner, the most first" "$OUT" "5 overdue (агент 2 · Dmitry 1 · hr 1 · others 1)"
expect_says "RED: …and so is due within 7 days" "$OUT" "1 due within 7 days (us 1)"

printf '\n=== the knot: at:: and plan::, and the --json keys as a contract ===\n'

# Crystal comms-thread-contract, DL #2: the knot is a date not ours to move, and
# in the field it is written as the meeting it is — `meetings/<date>-<slug>`,
# with `#<id>` for a plan item. A reader expecting an ISO date right after `::`
# found none of the live lines (2026-11-12). DL #7 and п. 6 of that crystal:
# `--json` is read by echelon, so its keys are a contract — added freely,
# renamed or dropped only with notice. Its own fixture, carrying one of every
# kind of record the JSON has, so that every key set below is checked on a
# record and not on an empty list.
KN="$TMP/knot"; mkdir -p "$KN/.claude" "$KN/t/comms" "$KN/meetings/2026-09-15-sync"
( cd "$KN" && git init -q . ) >/dev/null 2>&1
cat > "$KN/.claude/vdm-plugins.json" <<'JSON'
{ "comms": { "pending-paths": ["ledger.md"],
             "pending-sections": { "waiting": ["Ожидаем"] },
             "series": ["sync"],
             "pending-draft-days": 1,
             "pending-transcript-days": 30 } }
JSON
cat > "$KN/ledger.md" <<'MD'
# Ledger

## Ожидаем

- [ ] **Folder** — [who:: we] [state:: ask] [at:: meetings/2026-09-30-sync] [due:: 2026-09-25]
- [ ] **Plan item** — [who:: we] [state:: ask] [plan:: meetings/2026-10-02-sync#a3f] [due:: 2026-09-25]
- [ ] **File in it** — [who:: we] [state:: ask] [at:: ../meetings/2026-10-05-sync/agenda.md#^b4c] [due:: 2026-09-25]
- [ ] **Date first** — [who:: we] [state:: sent] [at:: 2026-10-07 the board, prepared at meetings/2026-10-03-prep] [due:: 2026-09-25]
- [ ] **Both dated** — [who:: we] [state:: ask] [at:: 2026-10-09] [plan:: meetings/2026-10-11-sync#c5d] [due:: 2026-09-25]
- [ ] **At undated** — [who:: we] [state:: ask] [at:: the board] [plan:: meetings/2026-10-13-sync#d6e] [due:: 2026-09-25]
- [ ] **Plan undated** — [who:: we] [state:: ask] [plan:: program/2026/q4#e7f] [due:: 2026-09-25]
- [ ] **Impossible** — [who:: we] [state:: ask] [at:: meetings/2026-13-45-sync] [due:: 2026-09-25]
- [ ] **Too deep** — [who:: we] [state:: ask] [at:: archive/2026-10-01-x/notes/memo] [due:: 2026-09-25]
- [ ] **No knot** — [who:: we] [state:: ask] [due:: 2026-09-25]
- [ ] **Old form** — the review alone ⏰ 2026-09-25
MD
cat > "$KN/meetings/sync.md" <<'MD'
---
type: meeting-series
slug: sync
next: 2026-09-24
---

| # | Topic | Format |
|---|---|---|
| 1 | a queued topic | ⏰ 2026-09-26 |
MD
printf -- '---\ntype: meeting\ndate: 2026-09-15\n---\n\n# m\n' > "$KN/meetings/2026-09-15-sync/index.md"
printf -- '---\ndraft: true\n---\n\n# a letter\n' > "$KN/t/comms/2026-09-01-x-out.md"

OUT=$(cd "$KN" && COMMS_TODAY="$TODAY" python3 "$PEND" --json --project-root "$KN" 2>&1)
kn() { # kn <desc> <python expression over `doc` and `by` (text → item)>
  local why
  why=$(printf '%s' "$OUT" | python3 -c "
import json, sys
doc = json.load(sys.stdin)
by = {i['text'].split(' —')[0]: i for i in doc['items']}
try:
    sys.exit(0 if ($2) else 1)
except (KeyError, IndexError, TypeError) as e:
    print('%s: %s' % (type(e).__name__, e)); sys.exit(1)
" 2>&1) && ok "$1" || bad "$1" "$why"
}
kn "RED: [at::] naming a meeting folder — the knot is the folder's date" \
  "by['Folder']['knot'] == '2026-09-30' and by['Folder']['at'] == 'meetings/2026-09-30-sync'"
kn "RED: [plan::] with an id — the date before the #, the value kept as written" \
  "by['Plan item']['knot'] == '2026-10-02' and by['Plan item']['plan'] == 'meetings/2026-10-02-sync#a3f'"
kn "RED: a file in the meeting's folder — the folder's date" \
  "by['File in it']['knot'] == '2026-10-05'"
kn "RED: a date opening the value is the knot, whatever path follows it" \
  "by['Date first']['knot'] == '2026-10-07'"
kn "[at::] wins when both carry a date" \
  "by['Both dated']['knot'] == '2026-10-09'"
kn "…[plan::] gives it when [at::] carries none" \
  "by['At undated']['knot'] == '2026-10-13' and by['At undated']['at'] == 'the board'"
kn "GREEN: a path with no dated folder has no knot, the value is still given" \
  "by['Plan undated']['knot'] is None and by['Plan undated']['plan'] == 'program/2026/q4#e7f'"
kn "GREEN: an impossible date is no knot" \
  "by['Impossible']['knot'] is None"
kn "GREEN: a dated folder further up than the meeting's is not its date" \
  "by['Too deep']['knot'] is None"
kn "GREEN: no field, no knot" \
  "by['No knot']['at'] is None and by['No knot']['plan'] is None and by['No knot']['knot'] is None"
kn "the knot is not the review: [due::] stays the due" \
  "by['Folder']['due'] == '2026-09-25' and by['Folder']['date_kind'] == 'iso'"
kn "the fields are not part of the text" \
  "not [i for i in doc['items'] if 'meetings/' in i['text'] or '::' in i['text']]"

# The contract. A key added: add it here. A key renamed, dropped or given
# another meaning: echelon is told first, by a letter (п. 6 of the crystal).
kn "RED: the top-level keys" \
  "set(doc) == {'today', 'items', 'drafts', 'meetings_without_transcript', 'meetings_unclear', 'series_upcoming', 'meetings_upcoming', 'holidays'}"
why=$(printf '%s' "$OUT" | python3 -c "
import json, sys
want = {'file', 'line_no', 'section', 'strict', 'full', 'owner', 'owner_kind', 'owner_key',
        'due', 'date_kind', 'state', 'nudges', 'track', 'at', 'plan', 'knot', 'text', 'line'}
items = json.load(sys.stdin)['items']
kinds = {'table' if i['line'].startswith('|') else 'full' if i.get('full') else 'old' for i in items}
if kinds != {'table', 'full', 'old'}:
    print('the fixture lost a kind of item: %s' % sorted(kinds)); sys.exit(1)
odd = sorted({k for i in items for k in set(i) ^ want})
if odd:
    print('keys differ from the contract: %s — a new key is added to the set here; a renamed or '
          'dropped one is announced to echelon first' % odd); sys.exit(1)
" 2>&1) && ok "RED: every item carries the same keys — a full-form line, an old-form one, a table row" \
  || bad "RED: every item carries the same keys — a full-form line, an old-form one, a table row" "$why"
kn "RED: the keys of an unsent draft" \
  "doc['drafts'] and all(set(d) == {'file', 'age', 'initiative'} for d in doc['drafts'])"
kn "RED: the keys of a meeting without a transcript" \
  "doc['meetings_without_transcript'] and all(set(m) == {'meeting', 'age'} for m in doc['meetings_without_transcript'])"
kn "RED: the keys of a series meeting ahead" \
  "doc['series_upcoming'] and all(set(s) == {'series', 'date', 'days', 'passed', 'prepared', 'stage', 'presence', 'cancelled', 'file'}
   for s in doc['series_upcoming'])"

echo ""
echo "== a letter the owner did not ask for: send or withdraw, not send =="
# Crystal `comms-initiative-letter` (program, 2026-11-10): an answer offered to
# the owner as a quote in the chat had no file; once it is a file, the summary
# must not call it one more letter waiting to be sent.
IL="$TMP/initiative"; mkdir -p "$IL/.claude" "$IL/t/comms"
( cd "$IL" && git init -q . ) >/dev/null 2>&1
printf '{"comms": {"pending-paths": ["t/*.md"]}}\n' > "$IL/.claude/vdm-plugins.json"
printf '# t\n\n- [ ] an item ⏰ 2027-01-15\n' > "$IL/t/index.md"
il() { printf -- '---\n%s\n---\n\n# → Anna\n' "$2" > "$IL/t/comms/2026-09-0$1-out.md"; }
il_run() { OUT=$(python3 "$P/scripts/comms-pending.py" --project-root "$IL" "$@" 2>&1); }
il_line() { printf '%s\n' "$OUT" | grep -F "2026-09-0$1-out.md"; }
il 1-asked $'draft: true'
il_run --brief
expect_says "GREEN: with no such letter the session-start line is the old one" "$OUT" "1 unsent draft(s)."
il 2-why $'sent: false\ninitiative: "2026-09-02 — Anna asked in the *chat*: see [[x/y|the note]], nobody answered"'
il 3-block $'draft: true\ninitiative: |-\n  2026-09-03 — the form she links to: closed'
il 4-empty $'draft: true\ninitiative:'
il 5-no $'draft: true\ninitiative: false'
il 6-sent $'sent: 2026-09-06\ninitiative: "2026-09-06 — gone"'
il 7-broken $'draft: true\ninitiative: 2026-09-07 — goes on\n  to the next line'
il_run --all
expect_says "RED: the line asks the other question and carries the reason, links by their words" "$(il_line 2-why)" \
  "↗ not asked for — send or withdraw: Anna asked in the chat: see the note, nobody answered"
expect_says "RED: …a reason written as a block" "$(il_line 3-block)" "withdraw: the form she links to: closed"
expect_says "RED: …a field with no reason is still such a letter" "$(il_line 4-empty)" "↗ not asked for — send or withdraw: 🔴 no reason given"
expect_says "RED: …and so is one whose value cannot be read" "$(il_line 7-broken)" "no reason given"
expect_not_says "GREEN: a letter the owner asked for is not marked" "$(il_line 1-asked)" "↗"
expect_not_says "GREEN: …nor one that says false" "$(il_line 5-no)" "↗"
expect_not_says "GREEN: a sent one is not listed" "$OUT" "6-sent"
il 8-long "$(printf 'draft: true\ninitiative: "2026-09-08 — %s end"' "$(printf 'word %.0s' $(seq 40))")"
il_run --all
expect_says "RED: a long reason is cut — the letter has it whole" "$(il_line 8-long)" "word…"
rm -f "$IL/t/comms/2026-09-08-long-out.md"
il_run --brief
expect_says "RED: the session-start line counts them apart" "$OUT" "6 unsent draft(s), 4 of them not asked for — send or withdraw."
il_run --json
kn "RED: --json: the reason, \"\" for none given, null for no field" \
  "{d['file'].split('/')[-1][11:-7]: d['initiative'] for d in doc['drafts']} == {
     'asked': None, 'no': None, 'empty': '', 'broken': '',
     'why': '2026-09-02 — Anna asked in the *chat*: see [[x/y|the note]], nobody answered',
     'block': '2026-09-03 — the form she links to: closed'}"

echo ""
echo "== the agenda's ladder: skeleton a week ahead, draft two working days ahead =="
# Crystal `meetings-agenda-stage`. The owner, 2026-11-24: the agenda grows from
# the lines to touch to the meat, approved if there was time; echelon asked for
# the stage and the date in --json, command-center for a session-start line two
# working days ahead when the agenda is a skeleton or a spoken topic has no
# pitch. Today is Tuesday 2026-09-22: Thu 09-24 is 2 working days, Mon 09-28 is
# 4 (the weekend does not count), Thu 10-01 is 7, Fri 10-02 is 8.
LD="$TMP/ladder"; M="$LD/meetings"
mkdir -p "$LD/.claude" "$LD/tracks/a" "$LD/tracks/b"
( cd "$LD" && git init -q . ) >/dev/null 2>&1
cat > "$LD/.claude/vdm-plugins.json" <<'JSON'
{ "comms": { "pending-paths": ["tracks/*/index.md"], "series": ["sb"] } }
JSON
mkdir -p "$M"; printf -- '---\ntype: meeting-series\nnext: 2026-09-24\n---\n# sb\n' > "$M/sb.md"
ld_agenda() { # ld_agenda <dir> <frontmatter lines> [<body>]
  mkdir -p "$M/$1"
  printf -- '---\ntype: meeting\ndate: %s\n%s---\n\n# agenda\n%s\n' "${1:0:10}" "$2" "${3:-}" > "$M/$1/agenda.md"
}
ld_agenda 2026-09-24-sb $'series: sb\nprepared: skeleton\ntracks: [tracks/a]\ntopics:\n  - name: one\n    track: tracks/a\n    pitch: true\n'
ld_agenda 2026-09-24-legal $'prepared: draft\ntracks: [tracks/a]\ntopics:\n  - name: one\n    track: tracks/a\n    pitch: true\n' $'\n- the plan item ^p1'
printf -- '---\ntype: meeting\ndate: 2026-09-24\ntopics: ["one"]\n---\n\nspeech\n' > "$M/2026-09-24-legal/pitch.md"
ld_agenda 2026-09-23-plain $'tracks: [tracks/a]\n'
mkdir -p "$M/2026-09-24-empty"; printf 'raw notes\n' > "$M/2026-09-24-empty/notes.md"
ld_agenda 2026-10-01-far $'prepared: skeleton\n'
mkdir -p "$M/2026-10-02-later"; printf 'raw\n' > "$M/2026-10-02-later/notes.md"
ld_agenda 2026-09-28-weekend $'prepared: skeleton\n'
ld_agenda 2026-09-21-past $'prepared: skeleton\n'
ld_agenda 2026-09-23-held $'prepared: skeleton\n'
printf -- '---\ntype: meeting\ndate: 2026-09-23\n---\n# record\n' > "$M/2026-09-23-held/index.md"
cat > "$LD/tracks/a/index.md" <<'MD'
# a

- [ ] **On its track** — [who:: we] [state:: ask] [at:: meetings/2026-09-24-legal] [due:: 2026-09-30]
- [ ] **Past meeting** — [who:: we] [state:: ask] [at:: meetings/2026-09-21-past] [due:: 2026-09-30]
MD
cat > "$LD/tracks/b/index.md" <<'MD'
# b

- [ ] **Off the agenda** — [who:: we] [state:: ask] [at:: meetings/2026-09-24-legal] [due:: 2026-09-30]
- [ ] **In the plan** — [who:: we] [state:: ask] [plan:: meetings/2026-09-24-legal#p1] [due:: 2026-09-30]
- [ ] **Plan item gone** — [who:: we] [state:: ask] [plan:: meetings/2026-09-24-legal#zz] [due:: 2026-09-30]
- [ ] **Named track** — [who:: we] [state:: ask] [track:: tracks/a] [at:: meetings/2026-09-24-legal] [due:: 2026-09-30]
- [ ] **No agenda there** — [who:: we] [state:: ask] [at:: meetings/2026-09-24-empty] [due:: 2026-09-30]
MD

OUT=$(cd "$LD" && COMMS_TODAY="$TODAY" python3 "$PEND" --json --project-root "$LD" 2>&1)
mu() { kn "$1" "(lambda m: $2)({u['meeting'].split('/')[-1]: u for u in doc['meetings_upcoming']})"; }
kn "RED: the keys of a meeting ahead" \
  "doc['meetings_upcoming'] and all(set(u) == {'meeting', 'date', 'series', 'workdays', 'stage', 'owed', 'behind',
   'agenda', 'pitch', 'pitch_owed', 'questions', 'presence', 'not_in_agenda'} for u in doc['meetings_upcoming'])"
mu "RED: two working days ahead a skeleton is behind — a draft is owed" \
  "m['2026-09-24-sb']['workdays'] == 2 and m['2026-09-24-sb']['stage'] == 'skeleton' and m['2026-09-24-sb']['owed'] == 'draft' and m['2026-09-24-sb']['behind'] is True"
mu "RED: a spoken topic with no pitch beside it" \
  "m['2026-09-24-sb']['pitch_owed'] is True and m['2026-09-24-sb']['pitch'] is None"
mu "GREEN: a draft two days ahead is on time, its pitch found" \
  "m['2026-09-24-legal']['behind'] is False and m['2026-09-24-legal']['pitch'] == 'meetings/2026-09-24-legal/pitch.md'"
mu "GREEN: an agenda that writes no stage is never behind — soft until named" \
  "m['2026-09-23-plain']['stage'] is None and m['2026-09-23-plain']['behind'] is False and m['2026-09-23-plain']['workdays'] == 1"
mu "RED: neither agenda nor prep once a skeleton is owed" \
  "m['2026-09-24-empty']['agenda'] is None and m['2026-09-24-empty']['behind'] is True"
mu "GREEN: seven working days ahead a skeleton is what is owed" \
  "m['2026-10-01-far']['workdays'] == 7 and m['2026-10-01-far']['owed'] == 'skeleton' and m['2026-10-01-far']['behind'] is False"
mu "GREEN: eight working days ahead nothing is owed yet" \
  "m['2026-10-02-later']['workdays'] == 8 and m['2026-10-02-later']['owed'] is None and m['2026-10-02-later']['behind'] is False"
mu "RED: the weekend is not a working day — Monday is 4 ahead, not 6" \
  "m['2026-09-28-weekend']['workdays'] == 4"
mu "GREEN: a meeting already past or already held is not ahead" \
  "'2026-09-21-past' not in m and '2026-09-23-held' not in m"
mu "RED: a thread knotted on the meeting, its track not on the agenda, is named" \
  "len(m['2026-09-24-legal']['not_in_agenda']) == 1 and m['2026-09-24-legal']['not_in_agenda'][0].startswith('tracks/b/index.md:')"
kn "RED: the series meeting carries the agenda's stage, the file still under \`prepared\`" \
  "[s for s in doc['series_upcoming'] if s['series'] == 'sb'][0]['stage'] == 'skeleton' and [s for s in doc['series_upcoming'] if s['series'] == 'sb'][0]['prepared'] == 'meetings/2026-09-24-sb/agenda.md'"

OUT=$(cd "$LD" && COMMS_TODAY="$TODAY" python3 "$PEND" --brief --project-root "$LD" 2>&1)
expect_says "RED: the session-start line names the meeting two days ahead with a skeleton and no pitch" "$OUT" \
  "agenda not ready, 2 working days or less: 2026-09-24-empty (no agenda), 2026-09-24-sb (skeleton, no pitch)"
expect_not_says "…not the one on time" "$OUT" "2026-09-24-legal ("
expect_says "RED: …and counts the threads that miss their meeting's agenda or plan" "$OUT" \
  "2 thread(s) knotted on a meeting ahead miss its agenda or plan"
OUT=$(cd "$LD" && COMMS_TODAY="$TODAY" python3 "$PEND" --lint --project-root "$LD" 2>&1)
expect_says "RED: --lint names the thread whose track the agenda is not on" "$OUT" \
  "knotted on meetings/2026-09-24-legal, and its agenda is not on this thread's track"
expect_says "RED: --lint names the plan id no file of the meeting declares" "$OUT" \
  "\`plan::\` names #zz, and no file of meetings/2026-09-24-legal declares it"
n=$(printf '%s\n' "$OUT" | grep -c 'knotted on\|names #')
expect_exit "…and nothing else: on its track, in the plan, a named track, a past meeting, no agenda" 2 "$n"
OUT=$(cd "$LD" && COMMS_TODAY="$TODAY" python3 "$PEND" --project-root "$LD" 2>&1)
expect_says "RED: the full view shows the ladder" "$OUT" "2026-09-24 · 2026-09-24-sb · 2 working day(s) · skeleton · 🔴 behind: draft owed · 🔴 no pitch"

echo "== the ladder calls neither a meeting the owner only reads nor one with our questions =="
# Crystal `meetings-pitch-block-and-their-agenda`, DL #2-#4: the same meetings,
# each with one file or one key more.
ldj() { OUT=$(cd "$LD" && COMMS_TODAY="$TODAY" python3 "$PEND" "$@" --project-root "$LD" 2>&1); }
ldj --json; mu "CONTROL: nobody said whether the owner goes" "m['2026-09-24-sb']['presence'] is None and m['2026-09-24-sb']['questions'] is None"
sed -i.bak 's/^prepared: skeleton/presence: read\nprepared: skeleton/' "$M/2026-09-24-sb/agenda.md"
sed -i.bak 's/^prepared: draft/presence: read\nprepared: draft/' "$M/2026-09-24-legal/agenda.md"
printf -- '---\ntype: meeting\ndate: 2026-09-24\nseries: other\n---\n\n# ours\n' > "$M/2026-09-24-empty/questions.md"
ldj --json
mu "RED: read owes no stage and no pitch" \
  "m['2026-09-24-sb']['presence'] == 'read' and m['2026-09-24-sb']['owed'] is None and m['2026-09-24-sb']['behind'] is False and m['2026-09-24-sb']['pitch_owed'] is False"
mu "RED: a thread knotted on it is not asked of its agenda" "m['2026-09-24-legal']['not_in_agenda'] == []"
mu "RED: questions.md alone, no word — listed and not behind" \
  "m['2026-09-24-empty']['questions'] == 'meetings/2026-09-24-empty/questions.md' and m['2026-09-24-empty']['owed'] == 'draft' and m['2026-09-24-empty']['behind'] is False and m['2026-09-24-empty']['presence'] is None and m['2026-09-24-empty']['series'] == 'other'"
kn "RED: the series meeting carries the word" "[s for s in doc['series_upcoming'] if s['series'] == 'sb'][0]['presence'] == 'read'"
ldj --brief; expect_not_says "RED: the session start names neither" "x $OUT" "agenda not ready"
ldj; expect_says "RED: the full view says what the meeting has" "$OUT" "2026-09-24-empty · 2 working day(s) · our questions"
expect_not_says "RED: …and does not list the one the owner reads" "$OUT" "2026-09-24-sb · 2 working"
expect_says "RED: …whose series line says so" "$OUT" "sb · in 2 days · read, not attended"
sed -i.bak 's/^presence: read/presence: attend/' "$M/2026-09-24-sb/agenda.md"
ldj --json; mu "GREEN: attend is called as before" "m['2026-09-24-sb']['presence'] == 'attend' and m['2026-09-24-sb']['behind'] is True and m['2026-09-24-sb']['pitch_owed'] is True"
rm -f "$M/2026-09-24-sb/"agenda.md*; printf -- '---\ntype: meeting\ndate: 2026-09-24\nseries: sb\n---\n\n# ours\n' > "$M/2026-09-24-sb/questions.md"
ldj --json; kn "RED: a series meeting with questions.md is prepared by it" \
  "[s for s in doc['series_upcoming'] if s['series'] == 'sb'][0]['prepared'] == 'meetings/2026-09-24-sb/questions.md'"
ldj --brief; expect_not_says "RED: …not 'series meeting without an agenda'" "x $OUT" "without an agenda"
mv "$M/2026-09-24-sb/questions.md" "$M/2026-09-24-sb/pitch.md"
ldj --brief; expect_says "CONTROL: a series meeting with neither is named" "$OUT" "series meeting without an agenda: sb 2026-09-24"
sed -i.bak 's/^series: sb/series: sb\npresence: read/' "$M/2026-09-24-sb/pitch.md"; mv "$M/2026-09-24-sb/pitch.md" "$M/2026-09-24-sb/index.md"
ldj --brief; expect_not_says "RED: …unless the owner only reads it" "x $OUT" "without an agenda"

echo ""
echo "== a cancelled meeting is not held, not ahead, and signals nothing to those who wait =="
# Crystal `meetings-cancelled-not-held`. Field case, 2026-11-06: two meetings of
# one day, one called off, one moved, both in «Held, no transcript yet»; on the
# same tree on 2026-12-26 all ten meetings listed there had not taken place.
CX="$TMP/cancelled"; M="$CX/meetings"; mkdir -p "$CX/.claude" "$CX/tracks/a" "$M"
( cd "$CX" && git init -q . ) >/dev/null 2>&1
cat > "$CX/.claude/vdm-plugins.json" <<'JSON'
{ "comms": { "pending-paths": ["tracks/*/index.md"], "series": ["sb", "ops", "two"], "pending-transcript-days": 45 } }
JSON
cx() { # cx <dir> <leaf> <frontmatter lines> [<body>]
  mkdir -p "$M/$1"
  printf -- '---\ntype: meeting\ndate: %s\n%s---\n\n# m\n%s\n' "${1:0:10}" "$3" "${4:-}" > "$M/$1/$2.md"
}
cx 2026-09-10-agenda  agenda $'cancelled: 2026-09-10 — the lawyer is ill\n'
cx 2026-09-10-prep    prep   $'cancelled: "2026-09-09: moved to meetings/2026-09-17-prep"\n'
cx 2026-09-11-record  agenda ''
cx 2026-09-11-record  index  $'cancelled: 2026-09-12 — nobody came\n'
cx 2026-09-11-odd     agenda $'cancelled: 2026-09-11 — called off\nshape: {a: b}\n  odd line\n'
cx 2026-09-14-empty   agenda $'cancelled:\n'
cx 2026-09-14-true    agenda $'cancelled: true\n'
cx 2026-09-14-nowhy   agenda $'cancelled: 2026-09-14\n'
cx 2026-09-14-nodate  agenda $'cancelled: the lawyer is ill\n'
cx 2026-09-14-baddate agenda $'cancelled: 2026-13-45 — the lawyer is ill\n'
cx 2026-09-14-ahead   agenda $'cancelled: 2026-09-29 — moved\n'
cx 2026-09-14-words   agenda '' 'The meeting did not take place, cancelled: 2026-09-14 — ill'
cx 2026-09-14-held    agenda ''
cx 2026-09-24-sb      agenda $'series: sb\nprepared: skeleton\ncancelled: 2026-09-21 — a holiday there\n'
cx 2026-09-24-ops     agenda $'series: ops\nprepared: skeleton\n'
cx 2026-09-23-two     agenda $'series: two\nprepared: draft\n'
cx 2026-09-23-alt    agenda $'series: two\ncancelled: 2026-09-21 — a double of the other\n'
printf -- '---\ntype: meeting-series\nnext: 2026-09-24\n---\n' | tee "$M/sb.md" > "$M/ops.md"
printf -- '---\ntype: meeting-series\nnext: 2026-09-23\n---\n' > "$M/two.md"
cat > "$CX/tracks/a/index.md" <<'MD'
# a

- [ ] **L1** — x ⏰ after: the transcript of meetings/2026-09-10-agenda
- [ ] **L2** — x ⏰ после: протокол [[../../meetings/2026-09-11-record/index|регулярки 11.09]]
- [ ] **L3** — x ⏰ after: [[../../meetings/2026-09-10-prep/prep|the regular]]
- [ ] **L4** — x [who:: we] [state:: ask] [plan:: meetings/2026-09-10-agenda#a1b] [due:: 2026-10-30]
- [ ] **L5** — x [who:: we] [state:: ask] [at:: meetings/2026-09-24-sb] [due:: 2026-10-30]
- [ ] **Q1** — x ⏰ after: the reply to the letter about meetings/2026-09-10-agenda
- [ ] **Q2** — x ⏰ после: транскрипт регулярки 10.09
- [ ] **Q3** — x ⏰ after: the transcript of meetings/2026-09-14-held
- [ ] **Q4** — x ⏰ after: the record arrives — see meetings/2026-09-10-agenda
- [ ] **Q5** — the notes of meetings/2026-09-10-agenda (due: 2026-10-30)
- [ ] **Q6** — x ⏰ after: the transcript of meetings/2026-09-14-nowhy
MD
cxr() { OUT=$(cd "$CX" && COMMS_TODAY="$TODAY" python3 "$PEND" "$@" --project-root "$CX" 2>&1); }
cxr --json
held() { kn "$1" "{m['meeting'].split('/')[-1] for m in doc['meetings_without_transcript']} & {$2} == {$3}"; }
held "CONTROL: a past meeting with no mark is held" "'2026-09-14-held'" "'2026-09-14-held'"
held "RED: cancelled in the agenda, in the prep, in the record — none is held" \
  "'2026-09-10-agenda', '2026-09-10-prep', '2026-09-11-record'" "*()"
held "RED: …nor when another key of the frontmatter cannot be read" "'2026-09-11-odd'" "*()"
held "RED: no value, true, no reason, no date, an impossible date, a date ahead — each still held" \
  "'2026-09-14-empty', '2026-09-14-true', '2026-09-14-nowhy', '2026-09-14-nodate', '2026-09-14-baddate', '2026-09-14-ahead'" \
  "'2026-09-14-empty', '2026-09-14-true', '2026-09-14-nowhy', '2026-09-14-nodate', '2026-09-14-baddate', '2026-09-14-ahead'"
held "GREEN: words in the body are no mark" "'2026-09-14-words'" "'2026-09-14-words'"
kn "RED: a cancelled meeting ahead owes no agenda; its neighbour of the same day does" \
  "[u['meeting'].split('/')[-1] for u in doc['meetings_upcoming']] == ['2026-09-23-two', '2026-09-24-ops']"
kn "RED: a series whose next meeting is cancelled says why, another says null" \
  "{s['series']: (s['cancelled'], s['prepared']) for s in doc['series_upcoming']} == {'sb': ('a holiday there', None), 'ops': (None, 'meetings/2026-09-24-ops/agenda.md'), 'two': (None, 'meetings/2026-09-23-two/agenda.md')}"
cxr --lint
for l in L1 L2 L3 L4 L5; do expect_says "RED: $l waits on a cancelled meeting" "$(printf '%s\n' "$OUT" | grep -B1 "^    $l ")" "did not take place"; done
expect_exit "GREEN: and no other line: a reply awaited, a meeting in words, one held, one named past the dash, no event, a broken mark" \
  5 "$(printf '%s\n' "$OUT" | grep -c 'did not take place')"
expect_says "RED: a moved meeting — the finding names where it went" "$OUT" "«moved to meetings/2026-09-17-prep»"
cxr
expect_says "RED: the full view lists them" "$OUT" "Waiting on a meeting that did not take place (5)"
expect_says "RED: …and the next meeting that will not be" "$OUT" "2026-09-24 · sb · in 2 days · 🔴 cancelled («a holiday there»)"
cxr --brief
expect_says "RED: the session-start line counts them" "$OUT" "5 item(s) wait on a meeting that did not take place"
expect_says "RED: …and names the series" "$OUT" "\`next:\` names a cancelled meeting: sb 2026-09-24"
expect_not_says "…which is not also a series without an agenda" "$OUT" "series meeting without an agenda"
expect_not_says "…nor threads off an agenda" "$OUT" "knotted on a meeting ahead"

echo ""
echo "== a topic of a series queue put off N times: comms.meeting-rules.deferrals =="
# Crystal `series-queue-deferral-count`. Measured 2026-12-26 on the one project
# with such queues: 13 tables, 115 rows, 11 at the limit of 3 — three struck out
# and three already answered by a letter linked from the counter's cell.
DF="$TMP/deferrals"; M="$DF/meetings"; mkdir -p "$DF/.claude" "$DF/tracks/a/comms" "$M"
( cd "$DF" && git init -q . ) >/dev/null 2>&1
dfcfg() { printf '{ "comms": { "pending-paths": ["tracks/*/index.md"], "series": ["ops", "far"], "meeting-rules": { %s } } }\n' "$1" \
  > "$DF/.claude/vdm-plugins.json"; }
printf '# a\n' > "$DF/tracks/a/index.md"
printf -- '---\ndraft: false\nsent: 2026-09-10\n---\n' > "$DF/tracks/a/comms/2026-09-10-x-out.md"
cat > "$M/ops.md" <<'MD'
---
type: meeting-series
next: 2026-09-28
---

| # | Topic | Track | **Put off** | Since |
|---|:---|---|---|---|
| 1 | **T1 two** | a | 2 (20.11; 27.11) | 01.09 |
| 2 | 🔴 **T2 three** | a | **3** (20.11 — no owner; 27.11) | 01.09 |
| 3 | T3 alias | [[../tracks/a/index|a]] | 4 | 1 |
| 4 | T4 escaped a\|b | [[../tracks/a/index\|a]] | 5 | 1 |
| 5 | ~~**T5 struck**~~ gone | a | 6 | 1 |
| 6 | T6 lettered | a | 3 — [[../tracks/a/comms/2026-09-10-x-out\|letter]] | 1 |
| 7 | T7 lost letter | a | 3 — [[../tracks/a/comms/2026-09-11-gone-out\|letter]] | 1 |
| 8 | T8 dash | a | — | 9 |
| 9 | T9 empty | a | | 9 |
| 10 | T10 date | a | 20.11 not reached | 9 |
| 11 | T11 was more | a | ~~5~~ 1 | 9 |

| Date | Topic | Count |
|---|---|---|
| 1 | T12 another table | 9 |

```
| Topic | Put off |
|---|---|
| T13 an example | 9 |
```
MD
printf -- '---\ntype: meeting-series\nnext: 2026-11-28\n---\n\n| Topic | Put off |\n|---|---|\n| F1 far | 3 |\n' > "$M/far.md"
dfr() { OUT=$(cd "$DF" && COMMS_TODAY="$TODAY" python3 "$PEND" "$@" --project-root "$DF" 2>&1); }
named() { printf '%s\n' "$OUT" | sed -n '/ Put off /,/^$/p' | grep -oE '[TF][0-9]+ ' | tr -d '\n'; }
dfcfg ''; dfr
expect_not_says "GREEN: a project that named no rule sees nothing" "$OUT" "ut off"
dfr --brief; expect_not_says "GREEN: …nor at session start" "$OUT" "ut off"
dfcfg '"deferrals": { "column": "put off" }'; dfr
expect_exit "RED: at the default limit of 3 — an alias in the row, escaped or not, shifts no column; struck out, answered by letter, below, a date, another table, an example are not named" \
  "T2 T3 T4 T7 F1 " "$(named)"
expect_says "RED: …with the count and the line" "$OUT" "4× · meetings/ops.md:10 · T3 alias"
dfr --brief
expect_says "RED: session start counts the series that meets within a week, not the far one" "$OUT" \
  "4 topic(s) put off 3 times or more in the queue of a series meeting within 7 days: ops"
expect_not_says "…the far one is not named" "$OUT" "far"
dfcfg '"deferrals": { "column": "Put off", "limit": 5 }'; dfr
expect_exit "RED: the limit is the project's" "T4 " "$(named)"
dfcfg '"deferrals": { "column": "Postponed" }'; dfr
expect_says "RED: a column no queue has is said, not read as «none»" "$OUT" "no queue of a declared series has a column «Postponed»"
dfcfg '"deferrals": { "limit": 3 }'; dfr
expect_says "RED: a rule with no column says it is not applied" "$OUT" "deferrals names no \`column\`"
dfcfg '"deferrals": { "column": "Put off", "limit": 0 }'; dfr
expect_says "RED: …and one with a limit of 0" "$OUT" "not a number from 1"
dfcfg '"deferrals": { "column": "Put off" }'
OUT=$(COMMS_TODAY="$TODAY" python3 "${COMMS_LINT_BIN:-$P/scripts/comms-lint.py}" --project-root "$DF" "$M/ops.md" 2>&1)
expect_says "RED: the linter names a counter that opens with no number" "$OUT" "line 17: «Put off» holds «20.11 not reached»"
expect_exit "GREEN: …and that one alone: a dash and an empty cell are 0" 1 "$(printf '%s\n' "$OUT" | grep -c 'holds «')"
dfcfg ''
OUT=$(COMMS_TODAY="$TODAY" python3 "${COMMS_LINT_BIN:-$P/scripts/comms-lint.py}" --quiet --project-root "$DF" "$M/ops.md" 2>&1)
expect_silent "GREEN: without the rule the body of a series file is not checked" "$OUT"

printf '\n=== an item is closed: who else needs the answer, and a filed ticket left with no open item ===\n'

# Crystals pending-hand-over-on-close and filed-ticket-open-line. The fixture's
# HEAD is a real commit: before a shell command there is nothing else to compare
# with. Before an Edit is what the harness hands over with it.
CL="$TMP/closing"; mkdir -p "$CL/.claude" "$CL/tracks/a/comms" "$CL/tracks/b/comms"
CL=$(cd "$CL" && pwd -P)
cat > "$CL/.claude/vdm-plugins.json" <<'JSON'
{ "comms": { "pending-paths": ["tracks/*/index.md"], "owners": ["product", "legal"],
             "pending-sections": { "waiting": ["Ожидаем"] } } }
JSON
cat > "$CL/tracks/a/index.md" <<'MD'
# a

## Ожидаем

- [ ] **legal** — the number for the contract → отдать: `product` — step two; Petrov — the total ⏰ 2026-09-30 ↪ asked twice
- [ ] **legal** — the wording of the banner → hand to: Petrov — for the site ⏰ 2026-09-30
- [ ] **legal** — an item that names nobody else ⏰ 2026-09-30
- [x] **legal** — closed long ago → отдать: Sidorov — the old answer ⏰ 2026-09-01
- [ ] **product** — second wording of PROJ-12 ⏰ 2026-09-30
- [ ] **product** — the release that carries PROJ-123 ⏰ 2026-09-30
- [ ] **product** — my step on PROJ-7, accepted already ⏰ 2026-09-30
- [ ] **product** — my step on PROJ-8, theirs to deliver ⏰ 2026-09-30
- [ ] **product** — my step on PROJ-9, never filed by us ⏰ 2026-09-30
MD
printf '# b\n\n## Ожидаем\n\n- [ ] **legal** — something of track b ⏰ 2026-09-30\n' > "$CL/tracks/b/index.md"
ticket() { printf -- '---\ntype: ticket\n%b---\n\n# text\n' "$2" > "$CL/tracks/$1"; }
ticket a/comms/2026-09-01-p12.md 'filed: PROJ-12\nsent: 2026-09-01\n'
ticket a/comms/2026-09-01-p7.md 'filed: PROJ-7\nsent: 2026-09-01\naccepted: 2026-09-20\n'
ticket a/comms/2026-09-01-p8.md 'filed: PROJ-8\nsent: 2026-09-01\nno-open-line: the other team delivers it\n'
ticket a/comms/2026-09-01-old.md 'filed: PROJ-77\nsent: 2026-09-01\n'
ticket a/comms/2026-09-01-draft.md 'draft: true\nfiled:\nsent:\n'
ticket a/comms/2026-09-20-petrov-tg-out.md 'sent: 2026-09-20\n'
ticket a/comms/2026-09-21-petrov-tg-out.md 'draft: true\n'
( cd "$CL" && git init -q . && git add -A &&
  git -c user.email=t@example.invalid -c user.name=t commit -q -m fixture ) >/dev/null 2>&1

# cl <Edit|Write|Bash|bare> <file> <old> <new> — make the edit on disk (a literal
# replace) and run the hook on what the harness would send for it.
cl() {
  local pl
  pl=$(python3 - "$CL" "$@" <<'PY'
import difflib, json, os, sys
root, how, rel, old, new = sys.argv[1:6]
path = os.path.join(root, rel)
was = open(path, encoding="utf-8").read() if os.path.exists(path) else ""
assert old in was, old
now = was.replace(old, new, 1) if old else new
open(path, "w", encoding="utf-8").write(now)
if how == "Bash":
    print(json.dumps({"tool_name": "Bash", "cwd": root, "duration_ms": 50,
                      "tool_input": {"command": "python3 edit.py # - [x] filed:"}, "tool_response": {}}))
    sys.exit()
lines = [x for x in list(difflib.unified_diff(was.split("\n"), now.split("\n"), lineterm="", n=1))[2:]
         if not x.startswith("@@")]
resp = {"Edit": {"originalFile": None, "structuredPatch": [{"lines": lines}]},
        "bare": {}}["bare" if how == "bare" else "Edit"]
asked = {"content": now} if how == "Write" else {"old_string": old, "new_string": new}
print(json.dumps({"tool_name": "Write" if how == "Write" else "Edit", "cwd": root, "tool_response": resp,
                  "tool_input": dict(asked, file_path=path)}, ensure_ascii=False))
PY
) || { OUT="the fixture's edit failed"; rc=99; return; }
  OUT=$(cd "$CL" && printf '%s' "$pl" | CLAUDE_PROJECT_DIR="$CL" COMMS_TODAY="$TODAY" bash "$PENDSH" --hook 2>&1); rc=$?
}
undo() { ( cd "$CL" && git checkout -q -- . && git clean -fdq ) >/dev/null 2>&1; touch -t 202601010000 "$CL"/tracks/*/index.md; }
A=tracks/a/index.md
L1='- [ ] **legal** — the number for the contract'
L2='- [ ] **legal** — the wording of the banner'

# Closed by an earlier command and not committed yet; asked about at the end of
# this block, once the change is older than the hook's allowance of 5 s.
cp -R "$CL" "$TMP/closing-before"; CB=$(cd "$TMP/closing-before" && pwd -P); CB_AT=$SECONDS
python3 - "$CB/$A" <<'PY'
import sys
t = open(sys.argv[1], encoding="utf-8").read()
open(sys.argv[1], "w", encoding="utf-8").write(t.replace("- [ ] **legal** — the number", "- [x] **legal** — the number"))
PY
readonly_bash() { # readonly_bash <repo>
  OUT=$(cd "$1" && printf '%s' '{"tool_name":"Bash","cwd":"'"$1"'","duration_ms":5,"tool_input":{"command":"grep \"[x]\" tracks/a/index.md"}}' | CLAUDE_PROJECT_DIR="$1" bash "$PENDSH" --hook 2>&1); rc=$?
}

for how in Edit Write bare Bash; do
  cl $how $A "$L1" "${L1/\[ \]/[x]}"
  expect_exit "$how: closing an item that names recipients is no refusal" 0 "$rc"
  expect_says "RED: $how: every recipient is named, with why" "$OUT" '→ `product` — step two; Petrov — the total'
  expect_says "RED: $how: …and how to hand it over" "$OUT" "intercom reply or send"
  expect_not_says "$how: …only that item: the one closed long ago stays quiet" "$OUT" "Sidorov"
  expect_not_says "$how: …and what follows the phrase is not part of it" "$OUT" "the total ⏰"
  undo
done
cl Edit $A "$L2" "${L2/\[ \]/[X]}"
expect_says "RED: the English form is read too" "$OUT" "→ Petrov — for the site"
undo
cl Edit $A "$L2" "${L2/\[ \]/[-]}"
expect_says "RED: a cancelled item: they still wait" "$OUT" "cancelled: "
undo
cl Edit $A "$L2" "- [x] ✅ done 22.09, the reply came in the morning — **legal** — the wording of the banner"
expect_says "RED: closed and rewritten, the phrase dropped" "$OUT" "→ Petrov — for the site"
undo
cl Edit $A "$L2 → hand to: Petrov — for the site ⏰ 2026-09-30
" ""
expect_says "RED: removed whole: the names go with the line" "$OUT" "removed: "
undo

quiet() { expect_exit "GREEN: $1" 0 "$rc"; expect_silent "…and says nothing" "$OUT"; }
cl Edit $A "$L2 → hand to: Petrov — for the site ⏰ 2026-09-30" "${L2/\[ \]/[x]} → hand to: Petrov — for the site ⏰ 2026-09-30 ↪ handed over to Petrov 22.09"
quiet "the closed line says it was handed over"; undo
cl Edit $A "$L2 → hand to: Petrov — for the site ⏰ 2026-09-30" "${L2/\[ \]/[x]} → hand to: Petrov — for the site ⏰ 2026-09-30 ↪ [[comms/2026-09-20-petrov-tg-out|sent]]"
quiet "the closed line links the letter that went"; undo
cl Edit $A "$L2 → hand to: Petrov — for the site ⏰ 2026-09-30" "${L2/\[ \]/[x]} → hand to: Petrov — for the site ⏰ 2026-09-30 ↪ [[comms/2026-09-21-petrov-tg-out|draft]]"
expect_says "RED: …a draft is not a letter that went" "$OUT" "→ Petrov — for the site"; undo
cl Edit $A "$L1 → отдать: \`product\` — step two; Petrov — the total ⏰ 2026-09-30 ↪ asked twice" "${L1/\[ \]/[x]} → отдать: \`product\` — step two; Petrov — the total ⏰ 2026-09-30 ↪ [[comms/2026-09-20-petrov-tg-out|sent]]"
expect_says "RED: …and one letter does not answer two" "$OUT" 'product` — step two; Petrov'; undo
cl Edit $A "$L1 → отдать: \`product\` — step two; Petrov — the total ⏰ 2026-09-30 ↪ asked twice" "${L1/\[ \]/[x]} → отдать: \`product\` — step two; Petrov — the total ⏰ 2026-09-30 ↪ не отдано"
expect_says "RED: …nor does «не отдано»" "$OUT" 'product` — step two; Petrov'; undo
cl Edit $A "$L1" "$L1, now with the annex"
quiet "the item rewritten and still open"; undo
cl Edit $A "an item that names nobody else" "an item that names nobody"
quiet "an edit of the line beside it"; undo
cl Edit $A "- [ ] **legal** — an item that names nobody else" "- [x] **legal** — an item that names nobody else"
quiet "closing an item that names nobody"; undo
cl Edit $A "closed long ago" "closed long ago, checked"
quiet "an edit of a line closed before"; undo
cl Bash $A "closed long ago" "closed long ago, checked"
quiet "…the same through the shell"; undo
cl Edit $A "$L2 → hand to: Petrov — for the site ⏰ 2026-09-30
- [ ] **legal** — an item that names nobody else ⏰ 2026-09-30" "- [ ] **legal** — an item that names nobody else ⏰ 2026-09-30
$L2 → hand to: Petrov — for the site ⏰ 2026-09-30"
quiet "the item moved within the file"; undo
printf '%s\n' "$L2 → hand to: Petrov — for the site ⏰ 2026-09-30" >> "$CL/tracks/b/index.md"
cl Edit $A "$L2 → hand to: Petrov — for the site ⏰ 2026-09-30
" ""
quiet "…or to another pending file"; undo
readonly_bash "$CL"
quiet "a shell command that only reads"

NOLINE="no open item in the pending files holds its key"
for how in Edit Bash; do
  cl $how tracks/a/comms/2026-09-01-draft.md 'filed:' 'filed: PROJ-1'
  expect_exit "RED: $how: a ticket just filed with no open item" 2 "$rc"
  expect_says "RED: $how: …is named, and PROJ-12 does not stand in for PROJ-1" "$OUT" "PROJ-1 is filed, and $NOLINE"
  undo
done
cl Edit tracks/a/comms/2026-09-01-draft.md 'filed:' 'filed: PROJ-123'
quiet "filed, and an open item holds the key"; undo
cl Edit tracks/a/comms/2026-09-01-draft.md 'filed:' 'filed: PROJ-1
no-open-line: the other team delivers it'
quiet "filed, and no line is owed"; undo
cl Edit tracks/a/comms/2026-09-01-draft.md 'filed:' 'filed: 2026-09-22'
quiet "a date in \`filed:\` is no ticket key"; undo
cl Edit tracks/a/comms/2026-09-01-old.md '# text' '# text, corrected'
quiet "an old filed ticket with no open item, edited"; undo

P12='- [ ] **product** — second wording of PROJ-12'
for how in Edit Bash; do
  cl $how $A "$P12" "${P12/\[ \]/[x]}"
  expect_exit "RED: $how: the last open item of a filed ticket is closed" 2 "$rc"
  expect_says "RED: $how: …PROJ-123 beside it does not count" "$OUT" "the last open item with PROJ-12 is closed"
  expect_says "$how: …and the ticket's file is named" "$OUT" "tracks/a/comms/2026-09-01-p12.md does not say the work was accepted"
  undo
done
cl Edit $A "$P12 ⏰ 2026-09-30
" ""
expect_says "RED: …or removed whole" "$OUT" "the last open item with PROJ-12 is gone from the file"; undo
printf -- '- [ ] **product** — the delivery of PROJ-12 ⏰ 2026-10-30\n' >> "$CL/tracks/b/index.md"
cl Edit $A "$P12" "${P12/\[ \]/[x]}"
quiet "another file still holds an open item with the key"; undo
cl Edit $A "$P12" "${P12/second/third}"
quiet "the last item rewritten and still open"; undo
for k in "PROJ-7, accepted already" "PROJ-8, theirs to deliver" "PROJ-9, never filed by us"; do
  cl Edit $A "- [ ] **product** — my step on $k" "- [x] **product** — my step on $k"
  quiet "$k"; undo
done

REST=' → hand to: Petrov — for the site ⏰ 2026-09-30'
cl Edit $A "$L2$REST" "- [ ] **legal** — the wording of the banner: Petrov has it, the site is left ⏰ 2026-09-30"
quiet "still open, the phrase taken off"; undo
cl Edit $A "$L2$REST" "${L2/\[ \]/[x]}, the first half
- [ ] **product** — quite another matter, about invoices$REST"
quiet "closed in part, the phrase carried by a new open item"; undo
cl Edit $A "$L2$REST" "- [ ] **product** — quite another matter, about invoices ⏰ 2026-09-30"
expect_says "RED: replaced by an unrelated open item" "$OUT" "removed: "; undo
cl Edit $A "$L2" "- [ ] **legal** — the form \`→ hand to:\` explained in the guide ⏰ 2026-09-30
$L2"
cl Edit $A "- [ ] **legal** — the form" "- [x] **legal** — the form"
quiet "the form named in backquotes is no recipient"; undo
cl Edit $A "$L2$REST" "$L2$REST
$L2$REST"
cl Edit $A "$L2$REST
" ""
quiet "one of two equal lines removed"; undo
cl Edit $A "$L2$REST" "$L2$REST ^a3f"
cl Edit $A "$L2$REST ^a3f" "- [ ] **product** — quite another matter, about invoices ⏰ 2026-09-30 ^a3f"
quiet "reworded whole, the same item by its block id"; undo
cl Edit $A "$P12" "\`\`\`
$P12 as an example
\`\`\`
$P12"
cl Edit $A "$P12 ⏰" "${P12/\[ \]/[x]} ⏰"
expect_says "RED: an example in a code block holds no key" "$OUT" "the last open item with PROJ-12 is closed"; undo
# HEAD still has the item open; the write in hand did not close it.
for how in Edit Write bare; do
  cl $how $A "$L1" "${L1/\[ \]/[x]}"
  cl $how $A "an item that names nobody else" "an item that names nobody"
  quiet "$how: the next edit of the file does not repeat what the one before closed"; undo
done
while [ $((SECONDS - CB_AT)) -lt 7 ]; do sleep 1; done
readonly_bash "$CB"
quiet "closed by an earlier command: a later one that does not write the file"
touch "$CB/$A"; readonly_bash "$CB"
expect_says "…and one that does write it is told again, until it is answered or committed" "$OUT" "Petrov — the total"

echo ""
echo "== one field, one value: a second field of a name, a field in code, a knot written as a link =="
# Crystal `comms-thread-contract`, Sidetrack #2: a line was moved to a new review
# date by adding a second set of fields; the old date was read, and nothing said
# so. The same reading took an empty field out of a code span standing before the
# real one, and lost the date of a knot written as an Obsidian link.
RF="$TMP/one-field"; mkdir -p "$RF/.claude" "$RF/meetings/2026-11-20-sync" "$RF/meetings/2026-11-23-board"
( cd "$RF" && git init -q . ) >/dev/null 2>&1
cat > "$RF/.claude/vdm-plugins.json" <<'JSON'
{ "comms": { "pending-paths": ["ledger.md"], "pending-sections": { "waiting": ["Ожидаем"] },
             "owners": ["legal", "product"] } }
JSON
printf -- '---\ntype: meeting\ndate: 2026-11-20\ncancelled: 2026-09-21 — the board is away\n---\n\n# m\n' \
  > "$RF/meetings/2026-11-20-sync/agenda.md"
printf -- '---\ntype: meeting\ndate: 2026-11-23\ntracks: [tracks/a]\n---\n\n# m\n\nthe item ^p1\n' > "$RF/meetings/2026-11-23-board/agenda.md"
cat > "$RF/ledger.md" <<'MD'
# Ledger

- [ ] **Two dues** — asked [who:: we] [state:: ask] [due:: 2026-11-24] moved [state:: sent] [due:: 2026-12-09]
- [ ] **Same twice** — x [who:: we] [state:: ask] [due:: 2026-11-24] y [who:: we] [state:: ask] [due:: 2026-11-24]
- [ ] **Round and square** — x [who:: we] [state:: ask] [due:: 2026-11-24] (due:: 2026-12-10)
- [ ] **Round, the same** — x [who:: we] [state:: ask] [due:: 2026-11-24] (due:: 2026-11-24)
- [ ] **Empty first** — x [who:: we] [state:: ask] [at::] [at:: 2026-12-21] [due:: 2026-11-24]
- [ ] **Code first** — the field `[at::]` names it [who:: we] [state:: ask] [at:: 2026-12-21] [due:: 2026-11-24]
- [ ] **Double ticks** — ``a ` [due:: 2020-01-01] [who:: legal]`` [who:: we] [state:: ask] [due:: 2026-11-24]
- [ ] **Html code** — <code>[who:: legal] [due:: 2020-01-01]</code> [who:: product] [state:: ask] [due:: 2026-11-24]
- [ ] **Code last** — x [who:: we] [state:: ask] [due:: 2026-11-24] and `[due:: 2026-12-09]` was the old one
- [ ] **Value in code** — x [who:: we] [state:: ask] [track:: `tracks/a`] [due:: 2026-11-24]
- [ ] **Lone tick** — a ` alone [who:: we] [state:: ask] [due:: 2026-11-24]
- [ ] **Escaped tick** — an escaped \` one [who:: we] [state:: ask] [due:: 2026-11-24] and a ` alone
- [ ] **Date in code** — ours, ⏰ `2026-11-27`, not `⏰ 2020-01-05`
- [ ] **Link knot** — x [who:: we] [state:: ask] [at:: [[2026-11-20-sync/agenda]]] [due:: 2026-11-24]
- [ ] **Link alias** — x [who:: we] [state:: ask] [track:: tracks/b] [at:: [[meetings/2026-11-23-board/agenda|the board / main]]] [due:: 2026-11-24]
- [ ] **Link date** — x [who:: we] [state:: ask] [plan:: [[2026-11-25|the day]]] [due:: 2026-11-24]
- [ ] The form `[who:: x] [due:: 2020-01-01]` is only talked about here
- [ ] **Old marker** — `(due: 2020-01-01)` and `⏰ 2020-01-02` are spoken of (due: 2026-11-24)
- [ ] **Link unclosed** — x [who:: we] [at:: [[2026-11-25|the day]] [state:: sent] [due:: 2026-11-24]
- [ ] **Link plan** — x [who:: we] [state:: ask] [plan:: [[meetings/2026-11-23-board/agenda#^p1]]] [due:: 2026-11-24]
- [ ] **Event in code** — `⏰ after: the transcript of meetings/2026-11-20-sync` is the form (due: 2026-11-24)

| # | Topic | Marker |
|---|---|---|
| 1 | the marker is written `⏰ 2020-01-03` | — |
| 2 | written `⏰ 2020-01-04` | ours, ⏰ 2026-11-26 |
| 3 | asked [due:: 2026-11-28] | ours [due:: 2026-11-27] ⏰ |

## Ожидаем

- [ ] **legal** — nothing but the form: `[due:: 2020-01-01]`
MD
rf() { OUT=$(cd "$RF" && COMMS_TODAY="$TODAY" python3 "$PEND" "$@" --project-root "$RF" 2>&1); }
rf --json
kn "the first of two differing fields is still the one read" \
  "(by['Two dues']['due'], by['Two dues']['state']) == ('2026-11-24', 'ask')"
kn "RED: an empty field in a code span does not stand for the real one after it" \
  "(by['Code first']['at'], by['Code first']['knot']) == ('2026-12-21', '2026-12-21')"
kn "RED: …nor a filled one in double backquotes" \
  "(by['Double ticks']['due'], by['Double ticks']['owner_kind']) == ('2026-11-24', 'us')"
kn "RED: …nor one in <code>" \
  "(by['Html code']['due'], by['Html code']['owner']) == ('2026-11-24', 'product')"
kn "GREEN: a value written in backquotes is a value, as before" \
  "by['Value in code']['track'] == '\`tracks/a\`'"
kn "GREEN: a lone backquote and an escaped one hide nothing" \
  "[(by[k]['due'], by[k]['state']) for k in ('Lone tick', 'Escaped tick')] == [('2026-11-24', 'ask')] * 2"
kn "GREEN: a date in backquotes after a clock that is not in code is read, as before" \
  "by['Date in code']['due'] == '2026-11-27'"
kn "RED: a line that only talks about the form is no item" \
  "not [i for i in doc['items'] if 'talked about' in i['line']]"
kn "RED: …and in a declared section the date in code is no date" \
  "[(i['due'], i['date_kind']) for i in doc['items'] if 'nothing but the form' in i['line']] == [(None, 'none')]"
kn "RED: the old markers in code are not read either" \
  "(by['Old marker']['due'], by['Old marker']['date_kind']) == ('2026-11-24', 'iso')"
kn "RED: the text keeps the code span whole and drops the real fields" \
  "by['Code first']['text'] == 'Code first — the field \`[at::]\` names it'"
kn "RED: a knot written as the shortest Obsidian link has its date" \
  "by['Link knot']['knot'] == '2026-11-20'"
kn "RED: …with an alias that holds a slash" \
  "by['Link alias']['knot'] == '2026-11-23'"
kn "RED: …and a link to a daily note" \
  "by['Link date']['knot'] == '2026-11-25'"
kn "RED: the value is the whole link, and nothing of it is left in the text" \
  "by['Link knot']['at'] == '[[2026-11-20-sync/agenda]]' and by['Link knot']['text'] == 'Link knot — x'"
kn "GREEN: a link left unclosed does not swallow the field after it" \
  "(by['Link unclosed']['state'], by['Link unclosed']['knot']) == ('sent', '2026-11-25')"
kn "RED: a table row whose only marker is in code is no item, and the real cell is the one read" \
  "[i['due'] for i in doc['items'] if i['line'].startswith('|')] == ['2026-11-26', '2026-11-27']"
rf --lint
of() { printf '%s\n' "$OUT" | grep -B1 "^    $1" | head -1; }
expect_says "RED: two dues — an error that names the one read" "$(of 'Two dues')" "more than one \`[due::]\` — the first is read, \`2026-11-24\`, not \`2026-12-09\`"
expect_says "RED: …and what to leave" "$(of 'Two dues')" "leave the one that holds now"
expect_says "RED: …the state beside it too" "$(of 'Two dues')" "more than one \`[state::]\` — the first is read, \`ask\`, not \`sent\`"
expect_says "RED: Dataview's round brackets are the same field" "$(of 'Round and square')" "\`2026-11-24\`, not \`2026-12-10\`"
expect_says "RED: an empty one outside code — said to be empty" "$(of 'Empty first')" "more than one \`[at::]\` — the first is read, and it is empty, not \`2026-12-21\`"
expect_says "RED: …several knots go into one field" "$(of 'Empty first')" "separated by commas"
expect_silent "GREEN: the same value twice loses nothing" "$(of 'Same twice')"
expect_silent "GREEN: …in either bracket" "$(of 'Round, the same')"
for l in 'Code first' 'Code last' 'Double ticks' 'Html code' 'Value in code' 'Lone tick' 'Escaped tick'; do
  expect_silent "GREEN: $l — a field in code is no second field" "$(of "$l")"
done
expect_says "RED: a cancelled meeting is found behind the link" "$(of 'Link knot')" "waits on meetings/2026-11-20-sync, and that meeting did not take place"
expect_says "RED: …and an agenda off the thread's track" "$(of 'Link alias')" "knotted on meetings/2026-11-23-board, and its agenda is not on this thread's track"
expect_silent "GREEN: two cells of a table are two places — the marker's own cell is read" "$(of '3 · asked')"
expect_silent "GREEN: a plan item named by a block link is declared in the meeting's file" "$(of 'Link plan')"
expect_silent "RED: an event written in code waits for nothing" "$(of 'Event in code')"

# The hook: only the lines this session wrote. An old line with two dues stays as
# it was; the same line touched is named.
( cd "$RF" && git add -A && git -c user.email=t@example.invalid -c user.name=t commit -q -m fixture ) >/dev/null 2>&1
rfhook() { OUT=$(cd "$RF" && python3 -c 'import json, sys
print(json.dumps({"tool_name": "Edit", "tool_input": {"file_path": sys.argv[1], "old_string": "", "new_string": "x"}, "cwd": sys.argv[2]}))' \
  "$RF/ledger.md" "$RF" | CLAUDE_PROJECT_DIR="$RF" COMMS_TODAY="$TODAY" bash "$PENDSH" --hook 2>&1); }
printf -- '- [ ] **New and whole** — x [who:: we] [state:: ask] [due:: 2026-11-24] like `[due:: 2026-12-09]`\n' >> "$RF/ledger.md"
rc=0; rfhook || rc=$?
expect_exit "GREEN: an old line with two dues, not touched — the hook is silent" 0 "$rc"
expect_silent "…with no word" "$OUT"
sed -i.bak 's/ moved \[state:: sent\]/ moved again [state:: sent]/' "$RF/ledger.md" && rm "$RF/ledger.md.bak"
rc=0; rfhook || rc=$?
expect_exit "RED: the same line touched — the hook refuses" 2 "$rc"
expect_says "RED: …and names both dates" "$OUT" "\`2026-11-24\`, not \`2026-12-09\`"
OUT=$(python3 "$PEND" --print-contract)
expect_says "RED: the contract says so" "$OUT" "two fields of one name with different values"
expect_says "RED: …and that code is not read" "$OUT" "a field or a marker written in code"

echo ""
echo "== the other side's deadline leaves reserve before it =="
# Crystal `pending-reserve-before-knot`: a collection was set for the last meeting
# before somebody else's deadline, and one absent person made it late. The skill
# told the two dates apart and did not say how far apart they stand.
KNOT="$(awk '/^- \*\*`at::` \/ `plan::`/{p=1; print; next} /^- /{p=0} p' "$P/skills/pending/SKILL.md" | tr -s ' \n' '  ')"
expect_says "RED: under the knot — \`due::\` leaves reserve before the other side's deadline" "$KNOT" "is the other side's deadline, \`due::\` leaves reserve before it"
expect_says "RED: …the last regular occasion is the reserve" "$KNOT" "is the reserve, never the plan"
expect_says "RED: …and a meeting that only raises the line is left alone" "$KNOT" "only to be raised needs no reserve"

printf '\ncomms-pending: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
