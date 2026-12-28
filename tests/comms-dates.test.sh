#!/bin/bash
# comms-dates.test.sh — RED TESTS for the date check of vdm-comms: a meeting or a
# draft names a day, and the hook names the holiday and the absence on it
# (crystal `date-check-at-write`); and the agenda's ladder leaves the public
# holidays out of its working days (crystal `agenda-ladder-holidays`).
#
# The access layer's `day` is a stub that answers in the shape of the live one
# (2026-12-27): its `complete` is false over calendars that have nothing to do
# with holidays, two calendars carry the same Mother's Day, a holiday with no
# kind stands beside those that have one. Every call is logged — "asked nothing"
# is half of what is tested here.
#
# Run: bash tests/comms-dates.test.sh   (exit 0 = all pass)

set -u

unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
P="${COMMS_PLUGIN_DIR:-$REPO_ROOT/plugins/vdm-comms}"
LINTSH="$P/scripts/comms-lint.sh"
LINT="$P/scripts/comms-lint.py"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
expect_exit() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected exit $2, got $3"; fi; }
expect_says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3 — got: ${2:0:400}" ;; esac; }
expect_not_says() { [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there; assert silence instead"; return; }; case "$2" in *"$3"*) bad "$1" "output should NOT mention: $3" ;; *) ok "$1" ;; esac; }
expect_same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected $2, got $3"; fi; }
expect_silent() { if [ -z "$2" ]; then ok "$1"; else bad "$1" "expected no output, got: ${2:0:400}"; fi; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t commsdates)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT
mkdir -p "$TMP/fx" "$TMP/no-store" "$TMP/stub/bin"
FX=$(cd "$TMP/fx" && pwd -P)
( cd "$FX" && git init -q . ) >/dev/null 2>&1
export VDM_LETTER_VERSIONS_ROOT="$TMP/versions"
export VDM_INTERCOM_ROOT="$TMP/no-store"
export HOME="$TMP/home"; mkdir -p "$HOME"

# --- the access layer's `day` -------------------------------------------------
export DAY_LOG="$TMP/asked.log"
cat > "$TMP/stub/bin/echelon" <<'STUB'
#!/usr/bin/env python3
import datetime as dt, json, os, sys, time
with open(os.environ["DAY_LOG"], "a") as fh:
    fh.write(" ".join(sys.argv[1:]) + " @" + os.getcwd() + "\n")
mode = os.environ.get("DAY_MODE", "")
if sys.argv[1] != "day" or "--json" not in sys.argv:
    sys.exit(2)
a, _, b = sys.argv[2].partition("..")
first, last = dt.date.fromisoformat(a), dt.date.fromisoformat(b or a)
if (last - first).days + 1 > 92:
    print("day: диапазон %d дней — до 92" % ((last - first).days + 1)); sys.exit(2)
if mode == "slow":
    time.sleep(30)
if mode == "garbage":
    print("not json"); sys.exit(0)
if mode == "crash":
    print("Traceback: boom", file=sys.stderr); sys.exit(1)
if mode == "unknown":
    print("day: каталог %s — не проект consumers.yaml или mcp.yaml echelon: укажи --for ПРОЕКТ" % os.getcwd()); sys.exit(2)
today = dt.date.fromisoformat(os.environ["COMMS_TODAY"])
end = today + dt.timedelta(days=365)
if first > end:
    print("day: на %s среза нет: календари владельца — с %s по %s. Спроси на даты внутри окна" % (first, today, end)); sys.exit(1)
US, RU, BY, CN = "United States", "Russia", "Belarus", "China"
H = [("2026-11-26", "Thanksgiving Day", US, "public"), ("2026-12-25", "Christmas Day", US, "public"),
     ("2026-12-31", "New Year's Eve", US, "observance"), ("2026-12-31", "Substitute Holiday", RU, "public"),
     ("2027-01-01", "New Year's Day", US, "public"), ("2027-01-01", "New Year's Day", RU, "public"),
     ("2027-01-01", "New Year’s Day", BY, "public"), ("2027-01-01", "New Year's Day", CN, "public"),
     ("2027-01-02", "New Year Holiday", RU, "public"), ("2027-01-03", "New Year Holiday", RU, "public"),
     ("2027-01-04", "New Year Holiday", RU, "public"), ("2027-01-05", "New Year Holiday", RU, "public"),
     ("2027-01-06", "New Year Holiday", RU, "public"), ("2027-01-07", "Orthodox Christmas Day", RU, "public"),
     ("2027-01-08", "New Year Holiday", RU, "public"),
     ("2027-04-21", "Passover", US, None),
     ("2027-05-09", "Day of the National Emblem and Flag of Belarus", BY, "observance"),
     ("2027-05-09", "Mother's Day", US, "observance"), ("2027-05-09", "Mother’s Day", US, None),
     ("2027-05-09", "Victory Day", BY, "public"), ("2027-05-09", "Victory Day", RU, "public"),
     ("2027-05-31", "Memorial Day", US, "public"), ("2027-09-06", "Labor Day", US, "public")]
hol = [{"date": d, "last": d, "title": t, "calendar": ("Holidays in " + c) if k else "US Holidays", "country": c,
        "kind": k, "exchange": None, "canceled": False} for d, t, c, k in H if a <= d <= (b or a)]
cal = {"collected_at": "x", "complete": False,
       "window": {"from": "%sT00:00:00-05:00" % today, "to": "%sT00:00:00-05:00" % (end + dt.timedelta(days=1))},
       "clusters": ["info", "personal"],
       "not_filled": [{"title": "Work Feed", "cluster": "work", "until": "2026-11-30"},
                      # the last holiday of a whole calendar reads the same as its end
                      {"title": "Holidays in China", "cluster": "info", "until": "2027-10-07"},
                      {"title": "Orthodox Holidays", "cluster": "info", "until": "2027-05-03"}],
       "subscriptions": [{"title": "Work Feed", "cluster": "work", "key": "ic-1", "error": True, "late": True}],
       "failing": []}
out = {"project": "fx", "complete": False, "errors": ["сбор личных календарей неполон: у календаря ic-1 ошибка"],
       "sources": {"calendar": cal}, "holidays": hol, "events": [{"title": "Somebody's private event"}],
       "owner_away": {"spans": [], "error": None, "hours": [], "hours_error": None},
       "people_away": {"profiles": 1, "folder": "people/", "entries": [], "problems": []}}
if mode == "no-calendars":
    out["sources"] = {}; out["holidays"] = []; out["errors"] = ["календари владельца — общего снимка календарей echelon нет"]
if mode == "holidays-short":
    cal["not_filled"].append({"title": "Holidays in Russia", "cluster": "info", "until": "2027-01-10"})
if mode == "holidays-error":
    cal["subscriptions"].append({"title": "Holidays in Russia", "cluster": "info", "key": "ic-2", "error": True})
if mode == "owner-error":
    out["owner_away"]["error"] = "owner.yaml не читается"
if mode == "people-problem":
    out["people_away"]["problems"] = ["people/petrov.md: поле away не читается"]
if mode == "away":
    out["owner_away"]["spans"] = [{"from": "2027-02-08", "to": "2027-02-15", "what": "отпуск", "source": "word"}]
    out["owner_away"]["hours"] = [{"day": "2027-02-20", "what": "работает до 13:00", "source": "word"}]
    out["people_away"]["entries"] = [{"who": "Петров", "slug": "petrov", "from": "2027-02-10", "to": "2027-02-24", "kind": "unavailable"},
                                     {"who": "John Doe", "slug": "john-doe", "on": "2027-02-11", "kind": None}]
print(json.dumps(out, ensure_ascii=False))
STUB
chmod +x "$TMP/stub/bin/echelon"
export ECHELON_BIN="$TMP/stub/bin/echelon"

config() { mkdir -p "$FX/.claude"; printf '%s\n' "$1" > "$FX/.claude/vdm-plugins.json"; }
config '{"comms": {}}'
mkdir -p "$FX/t/trip/comms" "$FX/t/other/comms"

# write <file> <new text> [<text before>] — the write itself and its hook. OUT is what
# the assistant hears: the context of a clean write, or stderr of one with errors.
# No third argument: the file was not there. ASKED is what `day` was asked.
write() {
  mkdir -p "$(dirname "$1")"; printf '%s' "$2" > "$1"; : > "$DAY_LOG"
  local payload
  payload=$(F="$1" T="$2" W="${3-}" HAS="${3+yes}" python3 -c '
import json, os
e = os.environ
print(json.dumps({"tool_name": "Write", "tool_input": {"file_path": e["F"], "content": e["T"]},
    "tool_response": {"type": "update" if e["HAS"] else "create", "filePath": e["F"], "originalFile": e["W"] if e["HAS"] else None}}))')
  RAW=$(printf '%s' "$payload" | bash "$LINTSH" --hook 2>&1); RC=$?
  heard
}
heard() {
  OUT=$(printf '%s' "$RAW" | python3 -c '
import json, sys
t = sys.stdin.read()
try: print(json.loads(t)["hookSpecificOutput"]["additionalContext"], end="")
except ValueError: print(t, end="")')
  ASKED=$(cat "$DAY_LOG"); N_ASKED=$(grep -c . "$DAY_LOG" || true)
}
meeting() { # meeting <date> [<extra frontmatter lines>]
  printf -- '---\ntype: meeting\ndate: %s\n%s---\n\n# Sync\n' "$1" "${2:-}"
}
letter() { # letter <text> [<extra frontmatter lines>]
  printf -- '---\ndraft: true\nchannel: sms\nto: doe\n%s---\n\n# → Doe\n\n---\n\n%s\n' "${2:-}" "$1"
}
fresh() { rm -rf "${FX:?}/meetings" "${FX:?}/t"; mkdir -p "$FX/t/trip/comms" "$FX/t/other/comms"; }
L="$FX/t/trip/comms/2026-11-24-doe-out.md"

export COMMS_TODAY=2026-11-20
echo "== a meeting names its day =="
M="$FX/meetings/2026-11-26-sync"
write "$M/agenda.md" "$(meeting 2026-11-26)"
expect_exit "the write is not held" 0 "$RC"
expect_says "RED: a meeting on Thanksgiving names the holiday" "$OUT" "2026-11-26 (Thu): Thanksgiving Day (United States, public holiday)"
expect_says "RED: …asks whether the date stands" "$OUT" "Does the date stand?"
expect_says "RED: …and says how to keep it" "$OUT" "date_ok:"
expect_exit "RED: one call" 1 "$N_ASKED"
expect_says "RED: …asked from the project's own root" "$ASKED" "@$FX"
expect_not_says "GREEN: nothing of the owner's other events is said" "$OUT" "private event"
expect_says "RED: …and how to name the countries that matter" "$OUT" "comms.holiday-countries"

write "$M/agenda.md" "$(meeting 2026-11-26)
More." "$(meeting 2026-11-26)"
expect_silent "GREEN: the same meeting written again is silent" "$OUT"
expect_silent "GREEN: …and asks nothing" "$ASKED"
write "$M/prep.md" "$(meeting 2026-11-26)"
expect_silent "GREEN: a second file of the same meeting asks nothing" "$ASKED"

fresh
write "$M/agenda.md" "$(meeting 2026-11-26 'date_ok: ["2026-11-26 — both sides work, agreed on 2026-11-19"]
')"
expect_silent "GREEN: date_ok with a reason ⇒ silent" "$OUT"
expect_silent "GREEN: …and nothing is asked" "$ASKED"
fresh
write "$M/agenda.md" "$(meeting 2026-11-26 'date_ok: [2026-11-26]
')"
expect_exit "RED: date_ok with no reason is named" 2 "$RC"
expect_says "RED: …in words" "$OUT" "\`date_ok\` names 2026-11-26 and not why"
expect_says "RED: …and clears nothing" "$OUT" "Thanksgiving Day"

fresh
write "$M/agenda.md" "$(meeting 2026-11-26 'cancelled: 2026-11-19 — moved to meetings/2026-12-03-sync
')"
expect_silent "GREEN: a cancelled meeting asks nothing" "$ASKED"
write "$FX/meetings/2026-11-11-old/index.md" "$(meeting 2026-11-11)"
expect_silent "GREEN: a meeting held asks nothing" "$ASKED"
fresh
write "$M/agenda.md" "$(meeting 2026-11-26)" "$(meeting 2026-11-24)"
expect_says "RED: a meeting moved onto a holiday is told" "$OUT" "Thanksgiving Day"

echo "== a draft names a day =="
export COMMS_TODAY=2026-11-24
fresh
write "$L" "$(letter 'How about the ship on May 7–9?')"
expect_says "RED: «May 7–9» of next year names Mother's Day" "$OUT" "Mother's Day (United States, observance)"
expect_says "RED: …with the words that named the date" "$OUT" "«May 7–9»"
expect_says "RED: …one title of two countries once" "$OUT" "Victory Day (Belarus, Russia, public holiday)"
expect_exit "RED: one date is one line" 1 "$(printf '%s\n' "$OUT" | grep -c '2027-05-09 (Sun)')"
expect_exit "RED: …and Mother's Day stands in it once" 1 "$(printf '%s\n' "$OUT" | grep -o 'Mother.s Day' | grep -c .)"
expect_exit "RED: one call for the range" 1 "$N_ASKED"
expect_says "RED: …of the days named" "$ASKED" "day 2027-05-07..2027-05-09 --json"
expect_not_says "GREEN: calendars that are not holidays, unfinished ⇒ not a word" "$OUT" "not checked"

write "$L" "$(letter 'How about the ship on May 7–9? Thanks!')" "$(letter 'How about the ship on May 7–9?')"
expect_silent "GREEN: a draft written again with no new date is silent" "$OUT"
expect_silent "GREEN: …and asks nothing" "$ASKED"
write "$L" "$(letter 'How about the ship on May 7–9, or May 31?')" "$(letter 'How about the ship on May 7–9?')"
expect_says "RED: a date added is named" "$OUT" "Memorial Day"
expect_not_says "GREEN: …the old one is not named again" "$OUT" "Mother's Day"
expect_says "GREEN: …nor asked again" "$ASKED" "day 2027-05-31 --json"
: > "$DAY_LOG"
printf '%s' "$(letter 'The ship: May 31.')" > "$L"
RAW=$(F="$L" python3 -c '
import json, os
print(json.dumps({"tool_name": "Edit", "tool_input": {"file_path": os.environ["F"], "old_string": "May 28", "new_string": "May 31"}, "tool_response": {}}))' | bash "$LINTSH" --hook 2>&1); heard
expect_says "RED: an edit whose payload holds no earlier text is undone to find the new date" "$OUT" "Memorial Day"
: > "$DAY_LOG"
RAW=$(F="$L" python3 -c '
import json, os
print(json.dumps({"tool_name": "Edit", "tool_input": {"file_path": os.environ["F"], "old_string": "A ship", "new_string": "The ship"}, "tool_response": {}}))' | bash "$LINTSH" --hook 2>&1); heard
expect_silent "GREEN: …and an edit that adds none asks nothing" "$ASKED"

write "$L" "$(letter 'How about 2027-05-31?')"
expect_says "RED: an ISO date is read" "$OUT" "2027-05-31 (Mon): Memorial Day"
write "$L" "$(letter 'The first week: January 2 to January 8.')"
expect_says "RED: days with the same holiday are one line" "$OUT" "2027-01-02…2027-01-06"
expect_says "RED: …and the way to keep them names every one, not the first" "$OUT" "\`date_ok: [\"2027-01-02..2027-01-08 — <why>\"]\`"
write "$L" "$(letter 'Passover is on April 21.')"
expect_silent "GREEN: a date marked neither public nor observance is not named" "$OUT"
write "$L" "$(letter 'On November 23 we met.')"
expect_silent "GREEN: a day that has passed asks nothing" "$ASKED"
write "$L" "$(letter 'See https://example.com/2027-05-31/x and `2027-05-31`.
> On 2027-05-31 we close, he wrote.')"
expect_silent "GREEN: a link, a code span and a quote name no date of ours" "$ASKED"
write "$L" "$(printf -- '---\nsent: 2026-11-24\nchannel: sms\n---\n\n---\n\nMay 31?\n')"
expect_silent "GREEN: a letter already sent asks nothing" "$ASKED"
write "$L" "$(printf -- '---\ndraft: true\nchannel: intercom\n---\n\n---\n\nThe run is on May 31.\n')"
expect_silent "GREEN: a letter to an agent asks nothing" "$ASKED"
write "$L" "$(letter 'A call on May 31, then on September 6, 2027?')"
expect_exit "RED: dates further apart than one question holds ⇒ two" 2 "$N_ASKED"
expect_says "RED: …both heard" "$OUT" "Labor Day"
expect_says "RED: …both heard (the first)" "$OUT" "Memorial Day"
expect_says "RED: …and both in the way to keep them" "$OUT" "[\"2027-05-31 — <why>\", \"2027-09-06 — <why>\"]"

echo "== the date stands: date_ok, in the letter and in the file of the event =="
write "$L" "$(letter 'The ship: May 7–9.' 'date_ok: ["2027-05-07..2027-05-09 — the owner chose it, 2026-11-24, after a look at the calendar"]
')"
expect_silent "GREEN: a range with a reason clears every day in it (a comma in the reason too)" "$OUT"
expect_silent "GREEN: …and nothing is asked" "$ASKED"
write "$L" "$(letter 'The ship: May 7–9.' 'date_ok:
  - 2027-05-09 — the owner chose it
')"
expect_not_says "GREEN: a block list reads the same" "x$OUT" "Mother's Day"
write "$L" "$(letter 'The ship: May 7–9.' 'date_ok: true
')"
expect_says "RED: another shape is named" "$OUT" "\`date_ok\`"
expect_says "RED: …and clears nothing" "$OUT" "Mother's Day"
O="$FX/t/other/comms/2026-11-24-lee-out.md"
write "$L" "$(letter 'The ship: May 9.' 'date_ok: ["2027-05-09 — the owner chose it"]
')"
write "$O" "$(letter 'The ship: May 9.')"
expect_says "RED: date_ok of one letter does not speak for another" "$OUT" "Mother's Day"
printf -- '---\ntype: event\ndate_ok: ["2027-05-09 — the owner chose it"]\n---\n\n# Trip\n' > "$FX/t/trip/index.md"
write "$O" "$(letter 'The ship: May 9.')"
expect_silent "RED: date_ok in the event's own file speaks for every letter of the project" "$OUT"
write "$O" "$(letter 'The ship: May 9, or May 31.')"
expect_says "GREEN: …about that date alone" "$OUT" "Memorial Day"
expect_not_says "GREEN: …and is silent about it" "$OUT" "Mother's Day"
printf -- '---\ntype: event\ndate_ok: ["2027-05-09"]\n---\n\n# Trip\n' > "$FX/t/trip/index.md"
write "$O" "$(letter 'The ship: May 9.')"
expect_says "RED: …and with no reason speaks for none" "$OUT" "Mother's Day"
fresh
mkdir -p "$FX/meetings/2027-05-31-camp"
printf '%s' "$(meeting 2027-05-31 'date_ok: ["2027-05-31 — everyone is free that day"]
')" > "$FX/meetings/2027-05-31-camp/agenda.md"
write "$L" "$(letter 'See you on May 31.')"
expect_silent "RED: a meeting's date_ok speaks for the letters that name it" "$OUT"

echo "== who is away =="
fresh
export DAY_MODE=away
write "$L" "$(letter 'A call on February 11?')"
expect_says "RED: the owner's absence is named" "$OUT" "the owner is away 2027-02-08…2027-02-15 (отпуск)"
expect_says "RED: a person's absence is named" "$OUT" "Петров is away 2027-02-10…2027-02-24 (unavailable)"
expect_says "RED: …of one day too" "$OUT" "John Doe is away"
expect_exit "RED: …on one line with the date" 1 "$(printf '%s\n' "$OUT" | grep -c '2027-02-11 (Thu)')"
write "$L" "$(letter 'A call on February 20?')"
expect_says "RED: the owner's hours on that day" "$OUT" "работает до 13:00"
unset DAY_MODE

echo "== «not checked» is said for what is read here, and only then =="
nc() { # nc <mode> <what the reason mentions> <label>
  DAY_MODE="$1" write "$L" "$(letter "A call on ${4:-May 31}?")"
  expect_says "RED: $3 ⇒ said" "$OUT" "not checked"
  expect_says "RED: …with the reason" "$OUT" "$2"
  expect_exit "GREEN: …and the write stands" 0 "$RC"
}
nc unknown "не проект" "a project the access layer does not know"
nc garbage "could not be read" "an answer that cannot be read"
nc crash "boom" "a call that failed"
nc no-calendars "общего снимка" "no calendars given"
nc holidays-short "Holidays in Russia is known up to 2027-01-10" "a holiday calendar that ends earlier"
nc holidays-error "Holidays in Russia" "a holiday calendar that fails"
nc owner-error "owner.yaml" "the owner's absence unread"
nc people-problem "petrov.md" "a person's absence unread"
expect_says "GREEN: …what was read is still named" "$OUT" "Memorial Day"
nc "" "2027-11-24" "a date past the calendars' end" "January 5, 2028"
write "$L" "$(letter 'The camp: November 22 – November 27, 2027.')"
expect_says "RED: a range that passes the calendars' end ⇒ the days past it are named" "$OUT" "not checked for 2027-11-25, 2027-11-26, 2027-11-27: the calendars end at 2027-11-24"
DAY_MODE=holidays-short write "$L" "$(letter 'A call on January 8?')"
expect_not_says "GREEN: the calendar covers this date ⇒ not a word" "$OUT" "not checked"
DAY_MODE=slow COMMS_DAY_TIMEOUT=1 write "$L" "$(letter 'A call on May 31?')"
expect_says "RED: no answer in time ⇒ said" "$OUT" "no answer in 1 s"
sleep 0.3
expect_silent "RED: …and the call is not left running" "$(pgrep -f "$TMP/stub/bin/echelon" || true)"
( unset ECHELON_BIN; write "$L" "$(letter 'A call on May 31?')"; printf '%s' "$OUT" > "$TMP/no-layer" )
expect_says "RED: no access layer on this machine ⇒ said" "$(cat "$TMP/no-layer")" "holidays not checked"
expect_says "RED: …and how to switch the check off is said there" "$(cat "$TMP/no-layer")" "comms.date-check"
mkdir -p "$FX/people"; printf -- '---\naway:\n  - on: 2027-05-31\n    source: "her SMS"\n---\n\n# Ann Lee\n' > "$FX/people/ann-lee.md"
( unset ECHELON_BIN; write "$L" "$(letter 'A call on May 31?')"; printf '%s' "$OUT" > "$TMP/no-layer" )
expect_says "RED: …the project's own profiles are still read" "$(cat "$TMP/no-layer")" "ann-lee is away 2027-05-31"
rm -rf "$FX/people"

echo "== the project's countries, and the switch =="
config '{"comms": {"holiday-countries": ["russia"]}}'
write "$L" "$(letter 'The ship: May 9?')"
expect_says "RED: only the countries named" "$OUT" "Victory Day (Russia, public holiday)"
expect_not_says "RED: …another country's holiday is not named" "$OUT" "Mother's Day"
expect_not_says "GREEN: …and the key already there is not offered" "$OUT" "comms.holiday-countries"
config '{"comms": {"holiday-countries": ["United States"]}}'
DAY_MODE=holidays-short write "$L" "$(letter 'A call on May 31?')"
expect_not_says "GREEN: another country's calendar that ends earlier ⇒ not a word" "$OUT" "not checked"
config '{"comms": {"holiday-countries": "Russia"}}'
write "$L" "$(letter 'The ship: May 9?')"
expect_says "RED: a value that is not a list is named" "$OUT" "comms.holiday-countries"
config '{"comms": {"date-check": false}}'
write "$L" "$(letter 'The ship: May 9?')"
expect_silent "GREEN: date-check: false ⇒ silent" "$OUT"
expect_silent "GREEN: …and nothing is asked" "$ASKED"
config '{"comms": {}}'

echo "== a day of the week that is not that date's =="
( unset ECHELON_BIN; write "$L" "$(letter 'See you Thursday, May 8, 2027.')"; printf '%s' "$OUT" > "$TMP/wd" )
expect_says "RED: named with no access layer too" "$(cat "$TMP/wd")" "«Thursday, May 8, 2027»: 2027-05-08 is a Saturday"
write "$L" "$(letter 'See you Saturday, May 8, 2027.')"
expect_silent "GREEN: the right one is silent" "$OUT"

echo "== where the check does not run =="
: > "$DAY_LOG"
printf '%s' "$(letter 'The ship: May 9.')" > "$L"
python3 "$LINT" "$L" >/dev/null 2>&1; python3 "$LINT" --all --project-root "$FX" >/dev/null 2>&1
expect_silent "GREEN: the linter by hand asks nothing" "$(cat "$DAY_LOG")"
OUT=$(bash "$LINTSH" --dates "$L" 2>&1)
expect_says "RED: …and --dates asks about every date of the file" "$OUT" "Mother's Day"
rm -f "$L"
: > "$DAY_LOG"
OUT=$(cd "$FX" && python3 "$P/scripts/comms-new.py" --channel sms --to doe --track t/trip --text 'The ship: May 9?' 2>&1)
expect_says "RED: a letter written by comms-new meets no Write hook — it checks the date itself" "$OUT" "Mother's Day"

echo "== the agenda's ladder leaves the holidays out =="
PENDSH="$P/scripts/comms-pending-check.sh"; PEND="$P/scripts/comms-pending.py"
export COMMS_HOLIDAYS_FILE="$TMP/cache/holidays.json"
fresh; unset DAY_MODE
mkdir -p "$FX/meetings/2027-01-14-sync"
printf -- '---\ntype: meeting\ndate: 2027-01-14\ntopics:\n  - name: "One"\n---\n\n# Sync\n' > "$FX/meetings/2027-01-14-sync/prep.md"
printf -- '- [ ] **Doe** — a thing (due: 2027-06-01)\n' > "$FX/list.md"
forget() { rm -rf "${TMP:?}/cache"; : > "$DAY_LOG"; }
ladder() { # ladder <today> <python expression over `m` (the meeting) and `h` (holidays)> — --json
  COMMS_TODAY="$1" python3 "$PEND" --json --project-root "$FX" 2>&1 | python3 -c '
import json, sys
doc = json.load(sys.stdin); m = doc["meetings_upcoming"][0]; h = doc["holidays"]
print(eval(sys.argv[1]))' "$2" 2>&1
}
summary() { OUT=$(COMMS_TODAY="$1" python3 "$PEND" --project-root "$FX" 2>&1); }
start() { OUT=$(COMMS_TODAY="$1" CLAUDE_PROJECT_DIR="$FX" bash "$PENDSH" </dev/null 2>&1); }
# The days below jump back and forth over one copy: the hour in which nobody asks again
# keeps a background question from replacing it under the test.
hold() { : > "$COMMS_HOLIDAYS_FILE.asked"; : > "$DAY_LOG"; }
settled() { local i; for i in $(seq 1 60); do [ -f "$COMMS_HOLIDAYS_FILE" ] && return 0; sleep 0.1; done; return 1; }

config '{"comms": {"pending-paths": ["list.md"], "holiday-countries": ["Russia"]}}'
forget; summary 2026-12-24
expect_says "GREEN: the day before nothing is owed yet" "$(ladder 2026-12-24 '(m["workdays"], m["owed"])')" "(8, None)"
forget; summary 2026-12-25
expect_says "RED: 14 January: the skeleton is owed on 25 December" "$OUT" "2027-01-14 · 2027-01-14-sync · 7 working day(s)"
expect_says "RED: …and the summary says whose holidays are out" "$OUT" "public holidays of Russia left out, as of 2026-12-25"
expect_same "RED: …the year ahead in four questions" 4 "$(grep -c . "$DAY_LOG")"
expect_same "GREEN: …with nothing of the owner's calendars kept" 0 "$(grep -c 'private event\|observance\|Mother' "$COMMS_HOLIDAYS_FILE")"
hold
expect_says "RED: 5 January, inside the holidays: the three days off after it are not counted" "$(ladder 2027-01-05 'm["workdays"], m["owed"]')" "(4, 'skeleton')"
expect_says "RED: --json says the holidays are counted" "$(ladder 2026-12-25 'h["counted"], h["countries"], h["note"]')" "(True, ['Russia'], None)"
config '{"comms": {"pending-paths": ["list.md"], "holiday-countries": ["United States"]}}'
expect_says "RED: New Year's Eve is an observance, a working day; the New Year is not" "$(ladder 2026-12-30 'm["workdays"]')" "10"
config '{"comms": {"pending-paths": ["list.md"], "holiday-countries": ["China"]}}'
expect_says "RED: the last holiday of a whole calendar, ten months away, is no gap" "$(ladder 2026-12-25 'h["counted"], h["note"]')" "(True, None)"
config '{"comms": {"pending-paths": ["list.md"], "holiday-countries": ["Russia"]}}'
expect_silent "GREEN: a copy in hand ⇒ nothing is asked" "$(cat "$DAY_LOG")"
mkdir -p "$FX/meetings/2027-01-11-first"; cp "$FX/meetings/2027-01-14-sync/prep.md" "$FX/meetings/2027-01-11-first/prep.md"; sed -i.bak 's/2027-01-14/2027-01-11/' "$FX/meetings/2027-01-11-first/prep.md"; rm -f "$FX/meetings/2027-01-11-first/"*.bak
expect_says "RED: a meeting on the first working day after them is one working day away on the 30th" "$(ladder 2026-12-30 'm["date"], m["workdays"], m["owed"]')" "('2027-01-11', 1, 'draft')"
printf -- '---\ntype: meeting\ndate: 2027-01-11\nprepared: skeleton\n---\n\n# First\n' > "$FX/meetings/2027-01-11-first/agenda.md"
start 2026-12-29
expect_says "RED: …and session start names its agenda before the holidays, not after" "$OUT" "agenda not ready, 2 working days or less: 2027-01-11-first (skeleton)"
rm -rf "${FX:?}/meetings/2027-01-11-first"

echo "== session start does not wait =="
forget
s0=$(python3 -c 'import time; print(time.time())')
DAY_MODE=slow COMMS_DAY_TIMEOUT=6 start 2026-12-25
took=$(python3 -c 'import sys, time; print(int((time.time() - float(sys.argv[1])) * 10))' "$s0")
[ "$took" -lt 50 ] && ok "RED: an access layer that answers in 30 s holds nobody at session start" || bad "RED: an access layer that answers in 30 s holds nobody at session start" "$took tenths of a second"
expect_says "RED: …which says the holidays are not counted yet" "$OUT" "holidays not counted: not asked yet"
for i in $(seq 1 80); do [ "$(grep -c . "$DAY_LOG")" -ge 4 ] && break; sleep 0.1; done
expect_same "…it is asked beside it" 4 "$(grep -c . "$DAY_LOG")"
for i in $(seq 1 120); do pgrep -f "$TMP/stub/bin/echelon" >/dev/null || break; sleep 0.1; done
expect_silent "RED: …and the question asked beside it ends by itself" "$(pgrep -f "$TMP/stub/bin/echelon")"
forget; expect_says "RED: --json does not wait: it says what is not counted" "$(DAY_MODE=slow COMMS_DAY_TIMEOUT=6 ladder 2026-12-25 'm["workdays"], h["counted"], h["note"][:13]')" "(14, False, 'not asked yet')"
for i in $(seq 1 80); do [ -f "$COMMS_HOLIDAYS_FILE" ] && break; sleep 0.1; done
forget; start 2026-12-25; settled
expect_says "RED: the copy is there for the next one" "$(cat "$COMMS_HOLIDAYS_FILE" 2>&1)" "2027-01-08"
start 2026-12-25
expect_not_says "GREEN: …which has nothing to say about it" "x$OUT" "not counted"
sleep 0.5; : > "$DAY_LOG"
expect_says "GREEN: …and --json counts by the copy" "$(ladder 2027-01-05 'm["workdays"]')" "4"
expect_silent "GREEN: …and within the hour nobody asks again" "$(cat "$DAY_LOG")"
rm -f "$COMMS_HOLIDAYS_FILE.asked"
expect_says "RED: a copy a week old is still counted by" "$(ladder 2027-01-04 'm["workdays"], h["as_of"]')" "(4, '2026-12-25')"
for i in $(seq 1 80); do [ "$(grep -c . "$DAY_LOG")" -ge 4 ] && break; sleep 0.1; done
expect_same "RED: …while a new one is asked for" 4 "$(grep -c . "$DAY_LOG")"

echo "== what is not counted is said =="
forget; config '{"comms": {"pending-paths": ["list.md"]}}'
summary 2027-01-05
expect_says "RED: no countries named ⇒ Monday to Friday as before" "$OUT" "2027-01-14-sync · 7 working day(s)"
expect_says "RED: …and the summary says so, with the key" "$OUT" "holidays not counted: no country is named in \`comms.holiday-countries\`"
expect_silent "GREEN: …nothing is asked" "$(cat "$DAY_LOG")"
summary 2026-12-25
expect_says "RED: nothing owed by weekdays ⇒ it is said all the same: with the holidays out it might be" "$OUT" "Meetings ahead: nothing owed yet — working days: Monday to Friday, holidays not counted: no country is named"
start 2027-01-05
expect_not_says "GREEN: …and session start keeps quiet about it" "x$OUT" "not counted"
config '{"comms": {"pending-paths": ["list.md"], "holiday-countries": ["Russia"]}}'
forget; OUT=$(unset ECHELON_BIN; COMMS_TODAY=2027-01-05 python3 "$PEND" --project-root "$FX" 2>&1)
expect_says "RED: no access layer ⇒ the count as before" "$OUT" "2027-01-14-sync · 7 working day(s)"
expect_says "RED: …and it is said" "$OUT" "holidays not counted: no access layer on this machine"
forget; OUT=$(unset ECHELON_BIN; COMMS_TODAY=2026-12-25 python3 "$PEND" --project-root "$FX" 2>&1)
expect_says "RED: …on 25 December too, when by weekdays nothing is owed" "$OUT" "nothing owed yet — working days: Monday to Friday, holidays not counted: no access layer on this machine"
forget; summary 2026-12-24
expect_not_says "GREEN: the holidays are counted and nothing is owed ⇒ no line" "x$OUT" "Meetings ahead"
config '{"comms": {"pending-paths": ["list.md"], "holiday-countries": ["Russia", "Rusia"]}}'
forget; summary 2026-12-25
expect_says "RED: a country nobody knows is named, with the ones that are known" "$OUT" "no public holiday of «Rusia» in the year ahead — the countries known are Belarus, China, Russia, United States"
expect_says "GREEN: …the other one is counted" "$OUT" "2027-01-14-sync · 7 working day(s)"
write "$L" "$(letter 'The ship: May 9?')"
expect_says "RED: …and the check of a draft says it too" "$OUT" "no public holiday of «Rusia»"
config '{"comms": {"pending-paths": ["list.md"], "holiday-countries": ["Russia"]}}'
forget; DAY_MODE=holidays-short summary 2026-12-25
expect_says "RED: a holiday calendar that ends within the count is named" "$OUT" "Holidays in Russia is known up to 2027-01-10"
config '{"comms": {}}'

echo "== the rule stands where the text is written =="
OUT=$(python3 "$P/scripts/comms_checklist.py" --project-root "$FX" 2>&1)
expect_says "RED: the checklist asks about the dates named" "$OUT" "Every date named in the text"
expect_says "RED: the skill of letters has the rule" "$(tr -s ' \n' ' ' < "$P/skills/letters/SKILL.md")" "A date named is a date checked"
OUT=$(tr -s ' \n' ' ' < "$P/skills/meetings/SKILL.md")
expect_says "RED: the skill of meetings names the key" "$OUT" "date_ok: ["
expect_says "RED: …and both settings" "$OUT" "\`holiday-countries\`"
expect_says "RED: …and the switch" "$OUT" "\`date-check\`"
expect_says "RED: the contract names it" "$(python3 "$LINT" --print-contract)" "date_ok"

echo "== the dates of a text =="
OUT=$(cd "$P/scripts" && python3 - 2>&1 <<'PY'
import datetime as dt, sys
sys.dont_write_bytecode = True
import comms_dates as d
REF = dt.date(2026, 11, 24)
CASES = [
    ("May 7–9", "2027-05-07..2027-05-09"),
    ("Fri–Sun, May 7–9", "2027-05-07..2027-05-09"),
    ("May 28 – June 1", "2027-05-28..2027-06-01"),
    ("from January 5 to March 20", "2027-01-05 2027-03-20"),
    ("7-9 May", "2027-05-07..2027-05-09"),
    ("26 November", "2026-11-26"),
    ("Thursday, Nov. 26th", "2026-11-26"),
    ("December 31, 2026", "2026-12-31"),
    ("the 5/7 trip", "2027-05-07"),
    ("5/7–5/9", "2027-05-07..2027-05-09"),
    ("1/15/27", "2027-01-15"),
    ("2027-05-07..2027-05-09", "2027-05-07..2027-05-09"),
    ("Saturday the 12th", "2026-12-12"),
    ("Let's take May 28: the ship Saturday the 29th", "2027-05-28 2027-05-29"),
    ("can you do it by the 21st?", "2026-12-21"),
    ("Sunday, Feb 22", "2026-02-22"),
    ("May 5 - 7 pm", "2027-05-05"),
    ("May 5, 7–9 pm", "2027-05-05"),
    ("on November 27 — 17 people", "2026-11-27"),
    # not dates
    ("option 1 may be better, or 2 march on", ""),
    ("you may 5 times", ""),
    ("open 24/7, add 1/2 cup and 2/3 of it", ""),
    ("in May 2027", ""),
    ("the 2nd floor, on the 2nd floor", ""),
    ("PROJ-2027-05-07-x and v2027-05-07", ""),
    ("on Thursday", ""),
    ("Mondays", ""),
    ("Готовность 5/7, встреча 2027-05-07", "2027-05-07"),
]
bad = 0
for text, want in CASES:
    got = " ".join("%s..%s" % (m.first, m.last) if m.first != m.last else str(m.first)
                   for m in d.mentions(text, REF))
    if got != want:
        bad += 1; print("«%s»: want %r, got %r" % (text, want, got))
wrong = [m.wrong for m in d.mentions("Thursday, May 8, 2027 and 2027-05-09 (Monday)", REF)]
if len([w for w in wrong if w]) != 2:
    bad += 1; print("wrong weekdays: %r" % wrong)
print("cases: %d, wrong: %d" % (len(CASES), bad))
PY
)
expect_says "RED: every case reads as written" "$OUT" ", wrong: 0"
case "$OUT" in *"wrong: 0"*) ;; *) printf '%s\n' "$OUT" ;; esac

echo "== a quoted item of a flow list keeps its comma =="
OUT=$(cd "$P/scripts" && python3 -B -c '
import comms_frontmatter as fm
print(fm.parse("a: [\"x, y\", z, '"'"'p, q'"'"']\nb: [it'"'"'s, two]\nc: [one, two]"))')
expect_says "RED: two quoted items stay whole" "$OUT" "['x, y', 'z', 'p, q']"
expect_says "GREEN: an apostrophe inside a word opens no quote" "$OUT" "\"it's\", 'two'"
expect_says "GREEN: plain items as before" "$OUT" "['one', 'two']"

printf '\ncomms-dates: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
