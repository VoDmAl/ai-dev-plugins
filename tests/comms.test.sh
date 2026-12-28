#!/bin/bash
# comms.test.sh — RED TESTS for the vdm-comms plugin.
#
# The contract this linter enforces is a FLOOR distilled from three live
# repositories, so the tests are built out of the shapes those repositories
# actually contain — including the ones that broke the first implementation:
#
#   * a block sequence at indent 0 (`people:` then `- name` in column 1)
#   * a track that resolves to `<path>.md` rather than a directory
#   * a track path three segments deep, and one containing capitals
#   * a meeting in the FUTURE, which legitimately has no index.md yet
#   * raw transcripts with no frontmatter sitting beside the contract files
#   * a project's own `type` vocabulary on role files and handouts
#
# Both directions are tested throughout. A linter that fires on legitimate
# files gets switched off, which costs the real violations too — so every rule
# has a green case proving silence as well as a red one proving noise.
#
# Run: bash tests/comms.test.sh   (exit 0 = all pass)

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
# Overridable so a change can be proved red against the previous version.
LINT="${COMMS_LINT_BIN:-$P/scripts/comms-lint.py}"
LINTSH="$P/scripts/comms-lint.sh"
GUARD="${COMMS_DRAFT_GUARD_SH:-$P/scripts/comms-draft-guard.sh}"
INDEX="${COMMS_INDEX_BIN:-$P/scripts/comms-index.py}"
INDEXCHECK="${COMMS_INDEX_CHECK_SH:-$P/scripts/comms-index-check.sh}"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
expect_exit() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected exit $2, got $3"; fi; }
expect_says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3" ;; esac; }
expect_not_says() { [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there; assert silence instead"; return; }; case "$2" in *"$3"*) bad "$1" "output should NOT mention: $3" ;; *) ok "$1" ;; esac; }
expect_silent() { if [ -z "$2" ]; then ok "$1"; else bad "$1" "expected no output, got: $2"; fi; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t commstest)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

# Canonicalised: on macOS mktemp hands back a path under the /var symlink while
# git and the tools resolve the real one, and a mismatch would take files out of
# scope for reasons that have nothing to do with what is under test.
mkdir -p "$TMP/fx"
FX=$(cd "$TMP/fx" && pwd -P)
( cd "$FX" && git init -q . ) >/dev/null 2>&1

# The hooks keep every version of an outgoing letter in a machine-level store
# (comms_versions.py). Pointed here for the whole suite, so no guard run below
# writes a fixture letter into the store of the machine it runs on.
export VDM_LETTER_VERSIONS_ROOT="$TMP/versions"

# The access layer's journal of sends, as a stub: the guard asks it about an id
# in `sent-proof:` (vdm-comms 0.27.0). Exported for the whole suite, so no check
# here reaches the access layer of the machine it runs on. Every question is
# logged, to show which proofs are asked about at all.
STUB_LOG="$TMP/echelon-asked.log"
mkdir -p "$TMP/echelon-stub/bin"
cat > "$TMP/echelon-stub/bin/echelon" <<STUB
#!/bin/sh
[ "\$1" = sent ] || exit 2
printf '%s\n' "\$3" >> '$STUB_LOG'
case "\$3" in
  '<real@mail.example.com>') echo "2026-10-13T10:00:00-04:00 mail_send Re: plan"; exit 0 ;;
  '<invented@mail.example.com>') echo "no send <invented@mail.example.com> from fx in the journal"; exit 1 ;;
  '<newer@mail.example.com>') echo "в журнале echelon нет отправки <newer@mail.example.com> от fx. Почта, снимок на 2026-11-04T17:38:50-05:00, окно 60 дн.: письма с этим Message-ID нет — новее сбора или старше окна здесь не видно"; exit 1 ;;
  '<garbled@mail.example.com>') echo "Traceback: boom" >&2; exit 5 ;;
  '<hand@mail.example.com>') printf 'отправлено руками, в Отправленных me@example.com: 2026-11-02 Re: plan\nto: john.doe@example.com, ann.lee@example.com\n'; exit 0 ;;
  '<replied@mail.example.com>') printf 'самого письма в снимке нет, на него ответили: 2026-11-02 ann.lee@example.com\nto: ann.lee@example.com\n'; exit 0 ;;
  '<tool@mail.example.com>') printf '2026-11-02T10:00:00-04:00 mail_send Re: plan\nto: john.doe@example.com\n'; exit 0 ;;
  '1001') printf 'отправлено руками, в чате: 2026-11-02 John\nto: John; people: john-doe\n'; exit 0 ;;
  '1002') printf '2026-11-02T10:00:00-04:00 tg_send dm:john-doe\npeople: john-doe\n'; exit 0 ;;
  '1003') printf '2026-11-02T10:00:00-04:00 tg_send dm:@john_doe\nto: @john_doe\n'; exit 0 ;;
  '1004') printf 'отправлено руками, в чате: 2026-11-02 Alpha team\nto: Alpha team\n'; exit 0 ;;
  '1005') printf '2026-11-02T10:00:00-04:00 zulip_send dm:105\nto: dm:105\n'; exit 0 ;;
  '1006') printf '2026-11-02T10:00:00-04:00 call_write jira_add_comment\n'; exit 0 ;;
  *) echo "a kind of id the journal does not keep"; exit 2 ;;
esac
STUB
chmod +x "$TMP/echelon-stub/bin/echelon"
export ECHELON_BIN="$TMP/echelon-stub/bin/echelon"

mkdir -p "$FX/meetings" "$FX/gaps/alpha" "$FX/org" "$FX/incidents/one" \
         "$FX/areas/advancement-records" "$FX/program/2026-2027/alpine-skills"
printf '# org file track\n' > "$FX/org/roles.md"          # a track that is a FILE
printf '# caps\n'          > "$FX/areas/INDEX.md"          # a track with capitals

TODAY=2026-09-21
PAST=2026-09-01
FUTURE=2026-12-01

mk_meeting() { # mk_meeting <dir> <leaf> <frontmatter-body>
  mkdir -p "$FX/meetings/$1"
  printf -- '---\n%s\n---\n\n# Заголовок встречи\n\nтекст\n' "$2" > "$FX/meetings/$1/$3"
}

run_lint() { # run_lint <path...>
  OUT=$(cd "$FX" && COMMS_TODAY="$TODAY" python3 "$LINT" --quiet --project-root "$FX" "$@" 2>&1)
  return $?
}

echo "== contract: the shapes the field repositories actually contain =="

mk_meeting "$FUTURE-planning" "type: meeting
date: $FUTURE
series: null
tracks:
- gaps/alpha" "agenda.md"
run_lint "$FX/meetings/$FUTURE-planning/agenda.md"; rc=$?
expect_exit "GREEN: future meeting without index.md is clean" 0 "$rc"
expect_exit "GREEN: block sequence at indent 0 parses" 0 "$rc"

mk_meeting "$PAST-gone" "type: meeting
date: $PAST
tracks: [gaps/alpha]" "agenda.md"
run_lint "$FX/meetings/$PAST-gone/agenda.md"; rc=$?
expect_exit "RED: past meeting without index.md ⇒ exit 1" 1 "$rc"
expect_says "RED: says the meeting is in the past" "$OUT" "in the past"

printf -- '---\ntype: meeting\ndate: %s\ntracks: [gaps/alpha]\n---\n\n# x\n' "$PAST" \
  > "$FX/meetings/$PAST-gone/index.md"
run_lint "$FX/meetings/$PAST-gone/index.md"; rc=$?
expect_exit "GREEN: past meeting WITH index.md is clean" 0 "$rc"

mk_meeting "$FUTURE-wrongdate" "type: meeting
date: 2026-11-30
tracks: [gaps/alpha]" "agenda.md"
run_lint "$FX/meetings/$FUTURE-wrongdate/agenda.md"; rc=$?
expect_exit "RED: date disagrees with the directory ⇒ exit 1" 1 "$rc"
expect_says "RED: names both dates" "$OUT" "disagrees with the directory date"

mk_meeting "$FUTURE-notrack" "type: meeting
date: $FUTURE
tracks: [gaps/does-not-exist]" "agenda.md"
run_lint "$FX/meetings/$FUTURE-notrack/agenda.md"; rc=$?
expect_exit "RED: track resolves to nothing ⇒ exit 1" 1 "$rc"
expect_says "RED: shows both forms it tried" "$OUT" "neither"

mk_meeting "$FUTURE-filetrack" "type: meeting
date: $FUTURE
tracks:
  - org/roles
  - areas/INDEX
  - program/2026-2027/alpine-skills" "agenda.md"
run_lint "$FX/meetings/$FUTURE-filetrack/agenda.md"; rc=$?
expect_exit "GREEN: file track, capitals and depth-3 all resolve" 0 "$rc"

mk_meeting "$FUTURE-topics" "type: meeting
date: $FUTURE
tracks: [gaps/alpha]
topics:
  - name: \"тема\"
    track: incidents/one" "agenda.md"
run_lint "$FX/meetings/$FUTURE-topics/agenda.md"; rc=$?
expect_exit "RED: topic track outside the meeting's tracks ⇒ exit 1" 1 "$rc"
expect_says "RED: names the offending track" "$OUT" "incidents/one"

echo ""
echo "== scope: what is NOT under contract must stay silent =="

printf '*Speaker 1:* …\n' > "$FX/meetings/$FUTURE-planning/transcript.md"
run_lint "$FX/meetings/$FUTURE-planning/transcript.md"; rc=$?
expect_exit "GREEN: raw transcript without frontmatter ⇒ exit 0" 0 "$rc"
expect_silent "GREEN: and says nothing about it" "$OUT"

printf -- '---\ntype: meeting-handout\n---\n\n# раздатка\n' \
  > "$FX/meetings/$FUTURE-planning/handout.md"
run_lint "$FX/meetings/$FUTURE-planning/handout.md"; rc=$?
expect_exit "GREEN: a project's own type on a non-role file ⇒ exit 0" 0 "$rc"

printf -- '---\ntype: meeting-agenda\ndate: %s\ntracks: [gaps/alpha]\n---\n\n# x\n' "$FUTURE" \
  > "$FX/meetings/$FUTURE-planning/agenda.md"
run_lint "$FX/meetings/$FUTURE-planning/agenda.md"; rc=$?
expect_exit "GREEN: role file with a divergent type still passes" 0 "$rc"
expect_says "GREEN: but the divergence is named" "$OUT" "role file"

printf -- '---\ntype: meeting-series\n---\n\n## Очередь тем\n\n| что-то | своё |\n' \
  > "$FX/meetings/troop.md"
run_lint "$FX/meetings/troop.md"; rc=$?
expect_exit "GREEN: a series file body is never checked" 0 "$rc"

OUT=$(cd "$TMP" && python3 "$LINT" --all --quiet --project-root "$TMP" 2>&1); rc=$?
expect_exit "GREEN: a project with no meetings dir ⇒ exit 0" 0 "$rc"

echo ""
echo "== config: series membership is the invariant, the file is a note =="

mkdir -p "$FX/.claude"
printf '{\n  "comms": {\n    "series": ["plc"]\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
mk_meeting "$FUTURE-series" "type: meeting
date: $FUTURE
series: troop
tracks: [gaps/alpha]" "agenda.md"
run_lint "$FX/meetings/$FUTURE-series/agenda.md"; rc=$?
expect_exit "RED: series outside the declared list ⇒ exit 1" 1 "$rc"
expect_says "RED: names the declared list" "$OUT" "declared list"

printf '{\n  "comms": {\n    "series": ["plc", "troop"]\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
run_lint "$FX/meetings/$FUTURE-series/agenda.md"; rc=$?
expect_exit "GREEN: declared series passes" 0 "$rc"

printf '{\n  "comms": {\n    "series": ["plc", "committee"]\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
mk_meeting "$FUTURE-nofile" "type: meeting
date: $FUTURE
series: committee
tracks: [gaps/alpha]" "agenda.md"
run_lint "$FX/meetings/$FUTURE-nofile/agenda.md"; rc=$?
expect_exit "GREEN: declared series with no file is a warning, not an error" 0 "$rc"
expect_says "GREEN: and the note names the missing file" "$OUT" "committee.md"

printf '{\n  "comms": {\n    "track-roots": ["gaps"]\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
run_lint "$FX/meetings/$FUTURE-filetrack/agenda.md"; rc=$?
expect_exit "RED: track root outside the configured list ⇒ exit 1" 1 "$rc"
expect_says "RED: names the root it rejected" "$OUT" "track root"
rm -f "$FX/.claude/vdm-plugins.json"

echo ""
echo "== draft guard: the path shape, not a list of prefixes =="

payload() { # payload <tool> <path> <content>
  python3 - "$1" "$2" "$3" <<'PY'
import json, sys
print(json.dumps({"tool_name": sys.argv[1],
                  "tool_input": {"file_path": sys.argv[2], "content": sys.argv[3]},
                  "cwd": "."}))
PY
}

SENT=$'---\nsent: 2026-09-21\n---\n\nтекст письма\n'
DRAFT=$'---\ndraft: true\n---\n\nтекст письма\n'

for track in gaps/alpha org incidents/one; do
  mkdir -p "$FX/$track/comms"
  OUT=$(payload Write "$FX/$track/comms/2026-09-21-x-out.md" "$SENT" | bash "$GUARD" 2>&1); rc=$?
  expect_exit "RED: new -out.md claiming sent: under $track ⇒ exit 2" 2 "$rc"
done
expect_says "RED: the message says what to write instead" "$OUT" "draft: true"

OUT=$(payload Write "$FX/gaps/alpha/comms/2026-09-21-y-out.md" "$DRAFT" | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: a real draft passes" 0 "$rc"

# The checklist arrives at the moment the draft is created (executor brief §1; owner
# 13.09: «Скил не лечит — его тоже надо не забыть вызвать»). It rides on the
# guard's own event, as additionalContext — never a block.
# In two outputs since 2026-12-27: the harness puts a hook's output past about 10 000
# characters into a file, and one more line would have cost every draft the whole list.
CHECK2="$P/scripts/comms-draft-checklist.sh"
said() { python3 -c 'import json,sys; d=json.load(sys.stdin)["hookSpecificOutput"]; print(d["hookEventName"]); print(d["additionalContext"])' 2>/dev/null; }
handed() { local p; p="$(payload Write "$FX/gaps/alpha/comms/2026-09-21-y-out.md" "$1")"; bash "$GUARD" <<<"$p" 2>/dev/null | said; bash "$CHECK2" <<<"$p" 2>/dev/null | said; }
ctx="$(handed "$DRAFT")"
expect_says "RED: creating a draft brings the checklist, as PreToolUse context" "$ctx" "PreToolUse"
printf '{\n  "comms": {\n    "language": "Brazilian Portuguese"\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
LONG=$'---\ndraft: true\nregister: arbiter\n---\n\nHi.\n'
sizes="$(for h in "$GUARD" "$CHECK2"; do payload Write "$FX/gaps/alpha/comms/2026-09-21-y-out.md" "$LONG" | bash "$h" 2>/dev/null | said | tail -n +2 | python3 -c 'import sys; print(len(sys.stdin.read()))'; done | tr '\n' ' ')"
fits=1; for n in $sizes; do [ "$n" -gt 200 ] && [ "$n" -lt 9500 ] || fits=0; done
[ "$fits" = 1 ] && [ "$(wc -w <<<"$sizes" | tr -d ' ')" = 2 ] \
  && ok "RED: each output of the checklist fits what the harness hands over whole, the longest register and a language in it" \
  || bad "RED: each output of the checklist fits what the harness hands over whole, the longest register and a language in it" "characters: $sizes"
both="$(handed "$LONG" | grep -E '^([0-9]+\. |Register|Language)' | sort)"
whole="$(cd "$P/scripts" && python3 -B -c 'import comms_checklist as c; print(c.render({"language": "Brazilian Portuguese"}, "arbiter"))' | grep -E '^([0-9]+\. |Register|Language)')"
[ -n "$whole" ] && [ "$both" = "$(sort <<<"$whole")" ] && ok "RED: …and the two hold every line of it once" \
  || bad "RED: …and the two hold every line of it once" "$(diff <(echo "$both") <(sort <<<"$whole") | head -5 | cut -c1-160)"
rm -f "$FX/.claude/vdm-plugins.json"
expect_silent "…the second one is silent on a letter written as sent" "$(payload Write "$FX/gaps/alpha/comms/2026-09-21-y-out.md" $'---\nsent: 2026-09-21\nsent-proof: owner\n---\n\nHi.\n' | bash "$CHECK2" 2>&1)"
expect_silent "…and on a note that is no letter" "$(payload Write "$FX/gaps/alpha/notes.md" "$DRAFT" | bash "$CHECK2" 2>&1)"
expect_says "…the checklist itself" "$ctx" "Before showing this draft"
expect_says "…with the decision-not-backstory line" "$ctx" "not the reader's own decisions retold"
# hq, 2026-09-29: «посмотрели… мы бы закрыли» — the owner's agent did it and
# would do it; the owner sent «посмотрел… я бы закрыл». The pronoun names the actor.
expect_says "…and the pronoun check: who really acts" "$ctx" "the pronoun names who really acts"
# hq, 2026-09-29 (letters-email-form-and-scope): the owner ended a request
# with «Дай знать, пожалуйста, как сделаешь, проверю…» and added «Спасибо!». Two
# checklist lines, compressed past the skill, forbade both: a bare "let me know"
# as an exit, and "courtesies" read as politeness rather than obliging extras.
expect_says "…an exit is putting it off, not a signal that it is done" "$ctx" "let me know when convenient"
expect_not_says "…a courtesy is an obliging extra, not a please or a thanks" "$ctx" "no courtesies"
expect_says "…and the channel sets the body's form" "$ctx" "the greeting or the name on its own line"
# hq, 2026-09-30 (letters-connect-dont-relay): the owner's worker did one
# half of a request, a third person waited on the other half, and the session
# carried the news between them. Owner: connect them — a copy, a mention.
expect_says "…and whoever else waits on the subject is in copy, not us in the middle" "$ctx" "not us in the middle"
# program, 2026-10-04 (vdm-comms-bcc-earlier-witnesses), the owner: someone who
# saw the subject earlier but needs no part in what follows gets a blind copy
# of the first answer — they see it is not lost, and reply-all leaves them out.
expect_says "RED: …and whoever saw it earlier, needing no continuation, gets a blind copy of the first answer" "$ctx" "blind copy of this first answer"
# hq, 2026-10-05 (letters-write-from-their-artifact): a review point on someone
# else's epic was drafted from our own notes, and went out without an edit only
# after the epic was read live and the draft rebuilt from it — its place, terms,
# stages, the full key of our related task, the condition that lifts the
# restriction. A check for each of these was in place; none fired, since each
# reads the finished text and the error was in the material it was built from.
expect_says "RED: …writing into someone else's artifact: read it live first, and build the draft from it" "$ctx" "it was read live first, and the draft is built from it"
expect_says "RED: …and a ticket goes by its full key, never a bare number" "$ctx" "a ticket goes by its full key, never a bare number"
# HQ lessons, 2026-10-08, by way of the access layer (hq-lesson-owner-voice-not-agent-eyes,
# hq-lesson-critique-with-proposal). A reply in the owner's name said what the agent's
# tool could not show, about a file the owner opens themselves; a review drafted five
# remarks and two proposals, and the owner answered «критикуя — предлагай».
expect_says "RED: …in the owner's voice, nothing the agent perceived" "$ctx" "nothing the agent perceived"
expect_says "RED: …and every \"does not fit\" carries its own proposal" "$ctx" "carries its own \"I propose\""
# HQ lesson, 2026-10-09 (hq-lesson-no-reply-when-answer-visible): a reply was drafted
# to a question the deploy bot had already answered in the asker's own ticket.
expect_says "RED: …no draft when the asker already sees the answer" "$ctx" "does not already see the answer"
# Access layer, 2026-10-09 (letters-reply-in-chain): a reply went into the thread
# without the history and reached the recipient as a new letter titled "Re: …".
expect_says "RED: …a reply without the history takes a subject of its own" "$ctx" "without the history, a subject of its own"
expect_says "RED: …and a file already in the thread is named, not attached again" "$ctx" "not attached again"
# Access layer, 2026-10-09 (outgoing-levels-comms), the owner: a draft file by default,
# a step up only when allowed; `sent:` by proof, not by the agent's word.
expect_says "RED: …the step: up only with the right and the owner's word about this letter" "$ctx" "the owner's word about this letter"
# The owner, 2026-12-21 (letters-step2-owner-asked-why-2026-12-21): «Тут огромная разница между
# послать письмо и положить черновик в ящик» — a draft in the owner's own box goes there at once.
expect_says "RED: …a draft in the owner's box goes there with no question, naming the box" "$ctx" "it goes there in the turn the text is shown, with no question — one line names the box"
expect_says "RED: …and sent: only with sent-proof:" "$ctx" "only with \`sent-proof:\`"
expect_not_says "…no register line when none is declared" "$ctx" "Register:"
printf '{\n  "comms": {\n    "register": "peer",\n    "language": "en"\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
OUT=$(payload Write "$FX/gaps/alpha/comms/2026-09-21-y-out.md" "$DRAFT" | bash "$GUARD" 2>/dev/null)
expect_says "RED: the project's register is named" "$OUT" "Register: peer"
expect_says "…a peer doing a favour outside their queue gets a please and a thanks" "$OUT" "please"
expect_says "…and the language" "$OUT" "Language of the letter: en"
OUT=$(payload Write "$FX/gaps/alpha/comms/2026-09-21-y-out.md" $'---\ndraft: true\nregister: volunteer\n---\n\nHi.\n' | bash "$GUARD" 2>/dev/null)
expect_says "RED: the letter's own register wins" "$OUT" "Register: volunteer"
# HQ, 2026-10-07 (parse-practice-home): letters to whoever decides between the
# sides by regulation had their `register:` taken off — the linter knew no word
# for that reader. The owner's three corrections to such a report are its line.
OUT="$(handed "$LONG")"
expect_says "RED: an arbiter gets its own register line" "$OUT" "Register: arbiter"
expect_says "…positions without owners" "$OUT" "no mine / theirs"
# Another project's HQ, 2026-10-08 (letters-recipient-actor-signature): a request
# named the wrong actor on the reader's side, and a signature went where the
# owner never signs.
expect_says "RED: the checklist names who does the work on their side" "$OUT" "who on their side does the work"
expect_says "RED: …and a signature only where the owner signs" "$OUT" "a signature only where the owner signs"
# HQ lessons batch 2026-11-04, taken by step 2 of the queue on 2026-12-18
# (crystal letters-hq-lessons): the lessons that landed in the skill reach the
# checklist a new draft brings, one clause each.
expect_says "RED: the checklist says an assumption is a plan, not a question" "$OUT" "What you can assume is not asked"
expect_says "RED: …one addressee, one letter" "$OUT" "One addressee, one letter"
expect_says "RED: …people's words as a quote, a condition kept" "$OUT" "a condition stays a condition"
expect_says "RED: …a follow-up is named so, its deadline kept" "$OUT" "this is a follow-up"
expect_says "RED: …a brief carries the owner's position, an example is a placeholder" "$OUT" "an example is a placeholder"
expect_says "RED: …a letter that replaces earlier ones says what stands" "$OUT" "says what of theirs stands"
expect_says "RED: …\"sent\" closes the wording" "$OUT" "closes the wording"
# Step 43 of the queue, 2026-12-26 (crystal letters-claim-boundary): the cutting
# pass took the limit of a measurement for a promise, and the owner's own points
# for padding.
expect_says "RED: …the limit of what was checked is not cut" "$OUT" "Not cut: the limit of what was checked"
expect_says "RED: …nor a point the owner dictated" "$OUT" "every point the owner dictated for the text"
expect_says "RED: …an address not meant to be opened is no bare link" "$OUT" "An address not meant to be opened"
expect_says "RED: …no line to an exec about their answer" "$OUT" "not a line about their answer"
# Two HQs, 2026-12-01 (crystal letters-soft-disagreement-exec-sends), the owner on a
# draft to a peer in front of witnesses: soften the verbs; the position stays.
expect_says "RED: …a disagreement is soft in its verbs" "$OUT" "A disagreement is soft in its verbs"
expect_says "RED: …and what is not accepted is still named" "$OUT" "what is not accepted is still named"
expect_says "RED: …a letter to a regulated company is a record" "$OUT" "To a regulated company the letter is a record"
expect_says "RED: …and that is no advice to hide what must be told" "$OUT" "nothing they must be told left out, softened or moved into a conversation"
# Step 44 of the queue, 2026-12-26 (crystals letters-recipient-tone,
# letters-greeting-continuation): the owner struck deadlines and orders out of
# letters to helpers and to their own people alike, and a "hi" to a person
# already spoken to that day.
expect_says "RED: …warm with those who report to the sender too" "$OUT" "those who report to the sender too"
expect_says "RED: …a date only with what breaks without it" "$OUT" "only with what breaks without it"
expect_says "RED: …the greeting goes by when the two last spoke" "$OUT" "by when the two last spoke"
OUT_V=$(payload Write "$FX/gaps/alpha/comms/2026-09-21-y-out.md" $'---\ndraft: true\nregister: volunteer\n---\n\nHi.\n' | bash "$GUARD" 2>/dev/null)
expect_says "RED: …and the volunteer line asks for no bare date" "$OUT_V" "a date only with what breaks without it, and then"
# Same step (crystal letters-thread-ref-and-next-moves): one way of defending a
# boundary went to an ally and to a counterparty on the same day.
expect_says "RED: …the goal comes from the owner's words" "$OUT" "from the owner's words"
expect_says "RED: …an ally or a counterparty comes first" "$OUT" "first, an ally or a counterparty"
expect_says "RED: …\"do not send\" is a result" "$OUT" "is a result too"
expect_says "RED: …and that is no advice to mislead" "$OUT" "never to mislead or keep back what they must be told"
expect_says "RED: …an earlier letter of the thread is the one above" "$OUT" "not its date"
# Step 3 of the queue, 2026-12-21 (crystal meetings-parse-section): the check
# before showing leaves a trace — what the claim rests on, a second reader.
expect_says "RED: …what the claim the reader acts on rests on" "$OUT" "what we would see were it false"
expect_says "RED: …a struck question is not replaced by an unchecked claim" "$OUT" "not replaced by an unchecked claim"
# Another project's HQ, 2026-10-21 (letters-ask-measurable-check): an agenda
# asked a neighbouring head "have you moved to 8.20?" while the metrics showed
# the move by day, and said "mostly the old version" from a stream of warnings.
# The layer's rule is read at session start; the ask is written here.
expect_says "RED: a question about their system's state is measured first" "$OUT" "first measured with your own tools"
expect_says "RED: …\"most\" and \"only\" come from a source that counts everyone" "$OUT" "a source that counts everyone"
# HQ lesson, 2026-10-27, by way of the access layer (letters-ask-after-our-move): a
# draft asked an outside partner to switch on our extension before we had the
# developer account and the moderation it needs. The owner: too early.
expect_says "RED: a request the reader cannot do before our step turns into a report of that step" "$OUT" "with nothing from us first"
# HQ lessons, 2026-10-28, by way of the access layer (letters-mail-over-meetings,
# -refined): a reply in the owner's name widened a meeting to everyone the
# addressee mentioned. The owner: a letter, or a meeting with the one who answered.
expect_says "RED: the step after is a letter first" "$OUT" "a letter first"
expect_says "…and a meeting holds anyone besides the one who answered only by the owner's word" "$OUT" "anyone else in it only if the owner named them"
# Same HQ, 2026-10-21 (letters-closing-status-line): three drafts of a reply each
# ended «Вопрос снимаю.»; the owner sent it without that line.
expect_says "RED: the last sentence is checked for the sender's status" "$OUT" "a last sentence that reports the sender's status"
# Program, 2026-10-16 (vdm-comms-reply-to-sender-address): a person with two
# addresses wrote from one, and the reply went to the other — the one on file —
# because the header check compared addresses with the profile alone.
expect_says "RED: …and a reply goes to the address the letter came from" "$OUT" "a reply goes to the address the letter came from"
# Program, 2026-10-18: the owner rewrote "Hi" out of a reply that answered a bare name.
expect_says "RED: …and opens the way the person opened theirs" "$OUT" "opens the way the person opened theirs"
rm -f "$FX/.claude/vdm-plugins.json"
OUT=$(payload Write "$FX/gaps/alpha/comms/2026-09-21-x-out.md" "$SENT" | bash "$GUARD" 2>/dev/null); rc=$?
expect_exit "GREEN: a blocked letter is still blocked" 2 "$rc"
case "$OUT" in *"Before showing"*) bad "…and gets no checklist" "stdout: $OUT" ;; *) ok "…and gets no checklist" ;; esac

printf '%s' "$SENT" > "$FX/gaps/alpha/comms/2026-09-21-z-out.md"
OUT=$(payload Write "$FX/gaps/alpha/comms/2026-09-21-z-out.md" "$SENT" | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: editing an existing sent letter passes" 0 "$rc"
expect_silent "…and says nothing — the checklist is for a new draft" "$OUT"

OUT=$(payload Write "$FX/gaps/alpha/notes.md" "$SENT" | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: a file outside comms/ passes" 0 "$rc"

echo ""
echo "== draft guard: \"sent\" only with proof, on an edit too =="
# Access layer, 2026-10-09 (outgoing-levels-comms), the owner: only the hooks keep
# the agent from marking a draft as sent. The skill told the agent to set `sent:` by
# an edit, and the guard watched only creation. Crystal `outgoing-ladder`, DL #2–#5.

edit_payload() { # edit_payload <tool> <path> <old> <new>
  python3 - "$1" "$2" "$3" "$4" <<'PY'
import json, sys
tool, path, old, new = sys.argv[1:5]
edit = {"old_string": old, "new_string": new}
ti = {"file_path": path, "edits": [edit]} if tool == "MultiEdit" else dict(file_path=path, **edit)
print(json.dumps({"tool_name": tool, "tool_input": ti, "cwd": "."}))
PY
}

L="$FX/gaps/alpha/comms/2026-10-13-ladder-out.md"
printf '%s' "$DRAFT" > "$L"
OUT=$(edit_payload Edit "$L" "draft: true" "sent: 2026-10-13" | bash "$GUARD" 2>&1); rc=$?
expect_exit "RED: an edit that turns a draft into sent: without proof ⇒ exit 2" 2 "$rc"
expect_says "…and the refusal names the field" "$OUT" "sent-proof: owner"
OUT=$(edit_payload MultiEdit "$L" "draft: true" "sent: 2026-10-13" | bash "$GUARD" 2>&1); rc=$?
expect_exit "RED: …the same by MultiEdit ⇒ exit 2" 2 "$rc"
OUT=$(payload Write "$L" "$SENT" | bash "$GUARD" 2>&1); rc=$?
expect_exit "RED: …and by a Write over the existing draft ⇒ exit 2" 2 "$rc"
OUT=$(edit_payload Edit "$L" "draft: true" $'sent: 2026-10-13\nsent-proof: owner' | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: with sent-proof: owner it passes" 0 "$rc"
# Program, 2026-10-18 (comms-owner-edits-in-client): the owner sent a reply from
# the mail client and rewrote two places in it; the copy in comms/ said otherwise.
expect_says "RED: …and asks to make the copy what left, from Sent" "$OUT" "make this copy the text that left"
expect_says "…the differences into the journal of cuts" "$OUT" "journal of cuts"
expect_not_says "…not the draft checklist: the letter is no longer a draft" "$OUT" "Before showing this draft"
OUT=$(edit_payload Edit "$L" "draft: true" $'sent: 2026-10-13\nsent-proof: <CAF1x@mail.example.com>' | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: …and with an id from the tool's answer" 0 "$rc"
expect_silent "…sent by the tool: the copy is what left, nothing to reconcile" "$OUT"
OUT=$(edit_payload Edit "$L" "draft: true" $'sent: 2026-10-13\nsent-proof: true' | bash "$GUARD" 2>&1); rc=$?
expect_exit "RED: sent-proof: true is not a proof ⇒ exit 2" 2 "$rc"
OUT=$(edit_payload Edit "$L" "no such text" "sent: 2026-10-13" | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: an edit that would not apply writes nothing, and passes" 0 "$rc"
# A project that keeps the send as yes/no: `sent: false` from the first day, `true` after.
printf -- '---\nsent: false\n---\n\nтекст\n' > "$L"
OUT=$(edit_payload Edit "$L" "sent: false" "sent: true" | bash "$GUARD" 2>&1); rc=$?
expect_exit "RED: sent: false → true without proof ⇒ exit 2" 2 "$rc"
# A letter already sent is history: a typo fixed in it needs no proof it never had.
printf '%s' "$SENT" > "$L"
OUT=$(edit_payload Edit "$L" "текст письма" "текст письма, исправленный" | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: editing a letter already sent passes" 0 "$rc"
rm -f "$L"
# Recording a letter the tool itself sent: created sent, with its proof.
OUT=$(payload Write "$L" $'---\nsent: 2026-10-13\nsent-proof: https://tracker.example.com/browse/PROJ-123?focusedCommentId=1\n---\n\nтекст\n' | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: a new letter created sent, with its proof, passes" 0 "$rc"
rm -f "$L"
# A `sent:` YAML reads and the line reader does not is a claim all the same: the
# file would say "sent", and no proof was asked for it (echelon, 2026-12-24).
for form in $'sent:\n  2026-10-13' $'sent:\n  - 2026-10-13' '"sent": 2026-10-13' 'sent : 2026-10-13' $'sent: 2026-10-13\nsent:'; do
  printf '%s' "$DRAFT" > "$L"
  OUT=$(edit_payload Edit "$L" "draft: true" "$form" | bash "$GUARD" 2>&1); rc=$?
  expect_exit "RED: sent: written as $(printf '%s' "$form" | tr '\n' '/') without proof ⇒ exit 2" 2 "$rc"
  OUT=$(edit_payload Edit "$L" "draft: true" "$form"$'\nsent-proof: owner' | bash "$GUARD" 2>&1); rc=$?
  expect_exit "GREEN: …with its proof ⇒ exit 0" 0 "$rc"
done
for form in $'draft: true\nsent:' $'draft: true\nsent:\n  # not yet' $'draft: true\n"sent": false' $'draft: true\nsent:\n  null' $'draft: true\nrecord:\n  sent: 2026-10-13'; do
  printf '%s' "$DRAFT" > "$L"
  OUT=$(edit_payload Edit "$L" "draft: true" "$form" | bash "$GUARD" 2>&1); rc=$?
  expect_exit "GREEN: $(printf '%s' "$form" | tr '\n' '/') claims no send ⇒ exit 0" 0 "$rc"
done
rm -f "$L"
# A guard on Edit is only as good as the matcher that sends it the Edit.
m=$(python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
for e in d["hooks"]["PreToolUse"]:
    if any("comms-draft-guard" in h.get("command", "") for h in e["hooks"]):
        names = set(e.get("matcher", "").split("|"))
        print("yes" if {"Write", "Edit", "MultiEdit"} <= names else e.get("matcher", ""))' "$P/hooks/hooks.json")
case "$m" in
  yes) ok "RED: the guard's matcher sends it Write, Edit and MultiEdit" ;;
  *) bad "RED: the guard's matcher sends it Write, Edit and MultiEdit" "matcher: $m" ;;
esac

echo ""
echo "== after a shell command: a letter left sent without proof is named =="
# Measured 2026-10-13 on this machine's transcripts: 322 Bash calls wrote `sent:`
# into a letter (`sed -i`, a python replace, `cat >`) against 163 Write and Edit.
# The guard cannot see them; this hook looks after the command, against HEAD.
# Crystal `outgoing-ladder`, DL #6. The case of a letter committed as a draft
# needs a commit in its fixture, and lives in tests/comms-pending.test.sh.
SENTCHECK="${COMMS_SENT_CHECK_SH:-$P/scripts/comms-sent-check.sh}"
mkdir -p "$TMP/sx/t/comms"
SX=$(cd "$TMP/sx" && pwd -P)
( cd "$SX" && git init -q . ) >/dev/null 2>&1
bash_payload() { # bash_payload <command> <cwd>
  python3 -c 'import json, sys
print(json.dumps({"tool_name": "Bash", "tool_input": {"command": sys.argv[1]},
                  "tool_response": {"stdout": ""}, "cwd": sys.argv[2]}))' "$1" "$2"
}
SL="t/comms/2026-10-13-shell-out.md"
FLIP="sed -i '' 's/^draft: true\$/sent: 2026-10-13/' $SL"
printf '%s' "$DRAFT" > "$SX/$SL"
OUT=$(bash_payload "$FLIP" "$SX" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "GREEN: a draft is not named" 0 "$rc"
expect_silent "…and nothing is said" "$OUT"
printf '%s' "$SENT" > "$SX/$SL"
OUT=$(bash_payload "$FLIP" "$SX" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "RED: a letter not committed yet, left sent without proof ⇒ exit 2" 2 "$rc"
expect_says "…the letter is named, and why" "$OUT" "$SL — not committed yet"
expect_says "…with the field that fixes it" "$OUT" "sent-proof: owner"
OUT=$(bash_payload "$FLIP" "$SX/t/comms" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "RED: …from a subdirectory too" 2 "$rc"
OUT=$(bash_payload "python3 fix.py" "$SX" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "GREEN: a command that names no letter and writes no sent: is not followed up" 0 "$rc"
expect_silent "…and nothing is said" "$OUT"
OUT=$(bash_payload "python3 -c \"p.write_text(s.replace('draft: true', 'sent: 2026-10-13'))\"" "$SX" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "RED: a script that writes sent: without naming the file is followed up" 2 "$rc"
printf -- '---\nsent:\n  2026-10-13\n---\n\nтекст\n' > "$SX/$SL"
OUT=$(bash_payload "$FLIP" "$SX" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "RED: a sent: with its value a line below is a claim here too ⇒ exit 2" 2 "$rc"
printf '%s' "$SENT" > "$SX/$SL"
( cd "$SX" && git add -A )
OUT=$(bash_payload "git add $SL" "$SX" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "RED: staged is not committed: still named" 2 "$rc"
printf -- '---\nsent: 2026-10-13\nsent-proof: owner\n---\n\nтекст\n' > "$SX/$SL"
OUT=$(bash_payload "$FLIP" "$SX" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "GREEN: with sent-proof: it is not named" 0 "$rc"
expect_says "RED: …sent by the owner's hand, the copy is reconciled with Sent" "$OUT" "make this copy the text that left"
expect_says "…naming the letter" "$OUT" "$SL"
OUT=$(bash_payload "ls t/comms" "$SX" | bash "$SENTCHECK" 2>&1); rc=$?
expect_silent "…once: a later command that writes no sent says nothing" "$OUT"
printf -- '---\nsent: 2026-10-12\n---\n\nтекст\n' > "$SX/t/comms/2026-10-12-them-in.md"
OUT=$(bash_payload "ls t/comms" "$SX" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "GREEN: an inbound letter carries sent: of its own — not ours" 0 "$rc"
mkdir -p "$TMP/nogit/comms"
NG=$(cd "$TMP/nogit" && pwd -P)
printf '%s' "$SENT" > "$NG/comms/2026-10-13-x-out.md"
OUT=$(bash_payload "ls comms" "$NG" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "GREEN: outside a git work tree there is no HEAD to compare with" 0 "$rc"
expect_silent "…and nothing is said" "$OUT"
m=$(python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
for e in d["hooks"].get("PostToolUse", []):
    if any("comms-sent-check" in h.get("command", "") for h in e["hooks"]):
        print("yes" if "Bash" in e.get("matcher", "").split("|") else e.get("matcher", ""))' "$P/hooks/hooks.json")
case "$m" in
  yes) ok "RED: the check is registered after Bash" ;;
  *) bad "RED: the check is registered after Bash" "matcher: ${m:-none}" ;;
esac

echo ""
echo "== the proof is checked against the access layer's journal of sends =="
# Access layer, 2026-10-13 (sent-check-command): `echelon sent <dir> <id>` — 0 the
# send is there, 1 it is not, 2 cannot tell, and "do not refuse on 2". Crystal
# `outgoing-ladder`, DL #7. The stub is the one exported at the top.
J="$FX/gaps/alpha/comms/2026-10-13-journal-out.md"
printf '%s' "$DRAFT" > "$J"
proof_edit() { edit_payload Edit "$J" "draft: true" "sent: 2026-10-13"$'\n'"sent-proof: $1"; }
: > "$STUB_LOG"
OUT=$(proof_edit '<real@mail.example.com>' | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: an id the journal has for this project passes" 0 "$rc"
expect_says "…and the journal was asked" "$(cat "$STUB_LOG")" "<real@mail.example.com>"
OUT=$(proof_edit '<invented@mail.example.com>' | bash "$GUARD" 2>&1); rc=$?
expect_exit "RED: an id the journal does not have ⇒ refused, exit 2" 2 "$rc"
expect_says "…with the journal's own line" "$OUT" "no send <invented@mail.example.com> from fx"
expect_says "…and the way out" "$OUT" "sent-proof: owner"
OUT=$(proof_edit 'https://tracker.example.com/browse/PROJ-123?focusedCommentId=1' | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: a kind of id the journal does not keep — cannot tell, not refused" 0 "$rc"
OUT=$(proof_edit '<garbled@mail.example.com>' | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: an answer that is neither yes nor no is cannot tell" 0 "$rc"
: > "$STUB_LOG"
OUT=$(proof_edit 'owner' | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: owner passes" 0 "$rc"
expect_silent "…and the journal is not asked about the owner's word" "$(cat "$STUB_LOG")"
OUT=$(proof_edit '<invented@mail.example.com>' | ECHELON_BIN="$TMP/no-such/bin/echelon" bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: no access layer on this machine — the field's presence is what is checked" 0 "$rc"
printf -- '---\nsent: 2026-09-21\n---\n\nтекст письма\n' > "$J"
: > "$STUB_LOG"
OUT=$(edit_payload Edit "$J" "sent: 2026-09-21" $'sent: 2026-09-21\nsent-proof: <invented@mail.example.com>' | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: a letter already sent is history — a proof added later is not asked about" 0 "$rc"
expect_silent "…and the journal is not asked" "$(cat "$STUB_LOG")"
rm -f "$J"

# After a shell command: the same question, for a letter written just now.
printf -- '---\nsent: 2026-10-13\nsent-proof: <invented@mail.example.com>\n---\n\nтекст\n' > "$SX/$SL"
OUT=$(bash_payload "$FLIP" "$SX" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "RED: after a command, an id the journal does not have ⇒ exit 2" 2 "$rc"
expect_says "…named, with the journal's line" "$OUT" "the access layer does not confirm: no send <invented@mail.example.com>"
expect_says "RED: …with the ways of an unconfirmed id" "$OUT" "/echelon:pull mail"
expect_exit "RED: …and \`owner\` offered once there, too" 1 "$(printf '%s\n' "$OUT" | grep -c 'sent-proof: owner')"
printf -- '---\nsent: 2026-10-13\n---\n\nтекст\n' > "$SX/t/comms/2026-10-13-bare-out.md"
OUT=$(bash_payload "$FLIP" "$SX" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "RED: beside a letter with no proof at all ⇒ exit 2" 2 "$rc"
expect_says "…that one gets the general list" "$OUT" "A letter becomes \"sent\" by what shows it left"
expect_says "RED: …and the unconfirmed one its own" "$OUT" "/echelon:pull mail"
rm -f "$SX/$SL"
OUT=$(bash_payload "$FLIP" "$SX" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "control: only the letter with no proof ⇒ exit 2" 2 "$rc"
expect_not_says "…and nothing about a collection" "$OUT" "/echelon:pull mail"
rm -f "$SX/t/comms/2026-10-13-bare-out.md"
printf -- '---\nsent: 2026-10-13\nsent-proof: <invented@mail.example.com>\n---\n\nтекст\n' > "$SX/$SL"
: > "$STUB_LOG"
touch -t 202610010000 "$SX/$SL"
OUT=$(bash_payload "ls t/comms" "$SX" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "GREEN: a letter written before this command is not asked about again" 0 "$rc"
expect_silent "…and the journal is not asked" "$(cat "$STUB_LOG")"
printf -- '---\nsent: 2026-10-13\nsent-proof: <real@mail.example.com>\n---\n\nтекст\n' > "$SX/$SL"
OUT=$(bash_payload "$FLIP" "$SX" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "GREEN: after a command, an id the journal has passes" 0 "$rc"
expect_silent "…and nothing is said" "$OUT"

echo ""
echo "== a real id on the wrong letter, and a send the owner made by hand =="
# Access layer, 2026-11-04 (its commit 0538d95): FOUND says on a second line who the
# send went to, and what its journal does not have is looked for in the project's
# mail and chats. Crystal `comms-sent-proof-hand-sent`, DL #2, #3.
R="$SX/t/comms/2026-11-04-recipients-out.md"
OWN_HQ="$TMP/echelon-stub/bin/echelon-own-hq"
cat > "$OWN_HQ" <<STUB
#!/bin/sh
[ "\$1" = hq ] && exit 0
exec "$ECHELON_BIN" "\$@"
STUB
chmod +x "$OWN_HQ"
mkdir -p "$SX/people"
printf -- '---\ntrust: peer\n---\n# John Doe\n\n**Email**: john.doe@example.com\n' > "$SX/people/john-doe.md"
printf -- '---\ntrust: peer\n---\n# Jane Roe\n\n**Email**: jane.roe@example.com\n' > "$SX/people/jane-roe.md"
printf -- '---\ntrust: peer\n---\n# No Mail\n' > "$SX/people/no-mail.md"
# recipients_try <the letter's `to:` line> <proof> — the write that marks it sent
recipients_try() {
  printf -- '---\n%s\ndraft: true\n---\n\nтекст письма\n' "$1" > "$R"
  OUT=$(edit_payload Edit "$R" "draft: true" "sent: 2026-11-04"$'\n'"sent-proof: $2" | ECHELON_BIN="$OWN_HQ" bash "$GUARD" 2>&1); rc=$?
}
recipients_try 'to: jane.roe@example.com' '<hand@mail.example.com>'
expect_exit "RED: a real id, sent to nobody in the letter's to: ⇒ refused, exit 2" 2 "$rc"
expect_says "…it says the send went to someone else" "$OUT" "went to someone else"
expect_says "…what the letter says" "$OUT" "jane.roe@example.com"
expect_says "…who got it" "$OUT" "john.doe@example.com, ann.lee@example.com"
expect_says "…and the way out" "$OUT" "sent-proof: owner"
recipients_try 'to: jane-roe' '<hand@mail.example.com>'
expect_exit "RED: a slug whose profile holds nobody it went to ⇒ exit 2" 2 "$rc"
expect_says "…with the same refusal" "$OUT" "went to someone else"
recipients_try 'to: jane-roe' '1001'
expect_exit "RED: a slug against the people of a direct message ⇒ exit 2" 2 "$rc"
recipients_try 'to: "@jane_roe"' '1003'
expect_exit "RED: a handle against another handle ⇒ exit 2" 2 "$rc"
recipients_try 'to: [jane.roe@example.com, jane-roe]' '<hand@mail.example.com>'
expect_exit "RED: a flow list, nobody of it among those it went to ⇒ exit 2" 2 "$rc"
recipients_try $'to:\n  - jane.roe@example.com' '<tool@mail.example.com>'
expect_exit "RED: a block list, and a send through the tool, are held the same ⇒ exit 2" 2 "$rc"

recipients_try 'to: john.doe@example.com' '<hand@mail.example.com>'
expect_exit "GREEN: the address is among those it went to" 0 "$rc"
recipients_try 'to: John Doe <JOHN.DOE@example.com>' '<hand@mail.example.com>'
expect_exit "GREEN: a name beside the address, and another case, are the same address" 0 "$rc"
recipients_try 'to: [jane.roe@example.com, john.doe@example.com]' '<hand@mail.example.com>'
expect_exit "GREEN: one in common is enough: the owner changes recipients in the client" 0 "$rc"
recipients_try $'to:\n  - jane-roe\n  - john-doe' '<hand@mail.example.com>'
expect_exit "GREEN: a block list of slugs, one profile holding an address it went to" 0 "$rc"
recipients_try 'to: john-doe' '1001'
expect_exit "GREEN: the slug is among the people of the direct message" 0 "$rc"
recipients_try 'to: john-doe' '1002'
expect_exit "GREEN: the slug of a direct message through the tool" 0 "$rc"
recipients_try 'to: "@john_doe"' '1003'
expect_exit "GREEN: the same handle" 0 "$rc"

recipients_try 'draft-note: no to here' '<hand@mail.example.com>'
expect_exit "GREEN: no to: — cannot tell, not refused" 0 "$rc"
recipients_try 'to: no-mail' '<hand@mail.example.com>'
expect_exit "GREEN: a profile with no address — cannot tell" 0 "$rc"
recipients_try 'to: nobody-we-know' '<hand@mail.example.com>'
expect_exit "GREEN: a word with no profile — cannot tell" 0 "$rc"
recipients_try 'to: [jane.roe@example.com, nobody-we-know]' '<hand@mail.example.com>'
expect_exit "GREEN: one item out of reach may be the one who got it — cannot tell" 0 "$rc"
recipients_try 'to: jane.roe@example.com' '1001'
expect_exit "GREEN: an address against people — nothing to compare it with" 0 "$rc"
recipients_try 'to: jane-roe' '1004'
expect_exit "GREEN: a group by its name — cannot tell" 0 "$rc"
recipients_try 'to: jane-roe' '1005'
expect_exit "GREEN: a target of a chat — cannot tell" 0 "$rc"
recipients_try 'to: jane-roe' '1006'
expect_exit "GREEN: a ticket write has no second line" 0 "$rc"
recipients_try 'to: jane.roe@example.com' '<replied@mail.example.com>'
expect_exit "GREEN: confirmed by a reply: its line names who answered, not who it went to" 0 "$rc"
printf -- '---\ntrust: peer\n---\n# Jane Roe\n\n**Email**: jane.roe@example.com\n' > "$SX/people/jane-roe-2.md"
recipients_try 'to: jane.roe' '<hand@mail.example.com>'
expect_exit "GREEN: a word naming two profiles — cannot tell" 0 "$rc"
rm -f "$SX/people/jane-roe-2.md"
printf -- '---\nto: jane-roe\ndraft: true\n---\n\nтекст письма\n' > "$R"
OUT=$(edit_payload Edit "$R" "draft: true" $'sent: 2026-11-04\nsent-proof: <hand@mail.example.com>' | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: the access layer cannot say whose people these are — cannot tell" 0 "$rc"

# What left is the owner's text, whatever proof the letter carries (program, 2026-10-18):
# with a Message-ID in place of `owner`, the moment to say so must not go silent.
recipients_try 'to: john.doe@example.com' '<hand@mail.example.com>'
expect_says "RED: sent by hand, an id found in Sent: the copy is reconciled all the same" "$OUT" "make this copy the text that left"
recipients_try 'to: john-doe' '1001'
expect_says "…a chat message the owner sent, too" "$OUT" "make this copy the text that left"
recipients_try 'to: ann.lee@example.com' '<replied@mail.example.com>'
expect_says "…and a letter known only by a reply to it" "$OUT" "make this copy the text that left"
recipients_try 'to: john.doe@example.com' '<tool@mail.example.com>'
expect_silent "GREEN: through the tool, what left is this copy: nothing to reconcile" "$OUT"
recipients_try 'to: john.doe@example.com' 'owner'
expect_says "RED: on the owner's word, the id found there takes its place" "$OUT" "Message-ID"

# The refusal no longer sends anyone to wait a minute for a journal: what is not
# in the mail or the chats yet waits for a collection, or never comes.
printf -- '---\ndraft: true\n---\n\nтекст письма\n' > "$R"
OUT=$(edit_payload Edit "$R" "draft: true" $'sent: 2026-11-04\nsent-proof: <invented@mail.example.com>' | bash "$GUARD" 2>&1); rc=$?
expect_exit "RED: an id nobody has ⇒ exit 2" 2 "$rc"
expect_says "RED: the access layer's line, first" "$OUT" "no send <invented@mail.example.com> from fx"
expect_says "RED: a letter the owner sent gives its own id" "$OUT" "when the owner sent it by hand, its Message-ID"
expect_says "RED: what is newer than the collection" "$OUT" "next collection"
expect_says "RED: what stays the owner's word" "$OUT" "older than the window"
expect_not_says "RED: no minute to wait" "$OUT" "in a minute"

# A real letter that left after the last collection is refused like an invented
# id, and twice that was answered with `owner` nobody had said (crystal
# `comms-sent-proof-snapshot-lag`). The refusal opens with the collection and the
# command that runs it, and `owner` stands only where nothing else can answer.
way_with() { printf '%s\n' "$OUT" | awk -v w="$1" '/^  - /{if (hit) exit; item=""} {item=item $0 "\n"} index($0,w){hit=1} END{if (hit) printf "%s", item}'; }
OUT=$(edit_payload Edit "$R" "draft: true" $'sent: 2026-11-04\nsent-proof: <newer@mail.example.com>' | bash "$GUARD" 2>&1); rc=$?
expect_exit "RED: newer than the collection: refused still, exit 2" 2 "$rc"
expect_says "…the moment of the collection is in the line" "$OUT" "2026-11-04T17:38:50"
expect_says "RED: …the command that runs it now" "$OUT" "/echelon:pull mail"
NEWER=$(way_with "It left after that moment")
expect_says "RED: …this case ends in the same write, made again" "$NEWER" "write the same two"
expect_not_says "RED: …and does not offer the owner's word" "$NEWER" "sent-proof: owner"
expect_says "RED: …it says so: seen in Sent is not the owner's word" "$NEWER" "That you saw it in Sent yourself does not"
OWNERS=$(printf '%s\n' "$OUT" | grep -c 'sent-proof: owner')
expect_exit "RED: …\`owner\` is offered once in the whole refusal" 1 "$OWNERS"
expect_says "RED: …for what will never show, and once the owner has said it" "$(way_with 'sent-proof: owner')" "only once the owner has said"
expect_says "…the way for what will never show is the one that names it" "$(way_with 'sent-proof: owner')" "never show"

# After a shell command: the same two questions.
SR="t/comms/2026-11-04-recipients-out.md"
printf -- '---\nto: jane.roe@example.com\nsent: 2026-11-04\nsent-proof: <hand@mail.example.com>\n---\n\nтекст\n' > "$R"
OUT=$(bash_payload "sed -i '' 's/^draft: true\$/sent: 2026-11-04/' $SR" "$SX" | ECHELON_BIN="$OWN_HQ" bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "RED: after a command, a real id sent to someone else ⇒ exit 2" 2 "$rc"
expect_says "…named, with who got it" "$OUT" "john.doe@example.com, ann.lee@example.com"
expect_says "…and what the letter says" "$OUT" "jane.roe@example.com"
printf -- '---\nto: john.doe@example.com\nsent: 2026-11-04\nsent-proof: <hand@mail.example.com>\n---\n\nтекст\n' > "$R"
OUT=$(bash_payload "sed -i '' 's/^draft: true\$/sent: 2026-11-04/' $SR" "$SX" | ECHELON_BIN="$OWN_HQ" bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "GREEN: after a command, sent by hand and to the right person" 0 "$rc"
expect_says "RED: …and the copy is reconciled" "$OUT" "make this copy the text that left"
printf -- '---\nto: john.doe@example.com\nsent: 2026-11-04\nsent-proof: <tool@mail.example.com>\n---\n\nтекст\n' > "$R"
OUT=$(bash_payload "sed -i '' 's/^draft: true\$/sent: 2026-11-04/' $SR" "$SX" | ECHELON_BIN="$OWN_HQ" bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "GREEN: after a command, through the tool" 0 "$rc"
expect_silent "…and nothing is said" "$OUT"
rm -f "$R"
rm -rf "$SX/people"

echo ""
echo "== index: generated layer is proposed, never written behind your back =="

rm -rf "$FX/meetings" && mkdir -p "$FX/meetings"
mk_meeting "$PAST-one" "type: meeting
date: $PAST
series: plc
tracks:
  - gaps/alpha
  - org/roles
topics:
  - name: \"важное\"
    track: gaps/alpha" "index.md"

OUT=$(cd "$FX" && python3 "$INDEX" --check --project-root "$FX" 2>&1); rc=$?
expect_exit "RED: missing pointers ⇒ exit 1" 1 "$rc"
expect_says "RED: names the pointer it would write" "$OUT" "gaps/alpha/comms/$PAST-one-meeting.md"
expect_says "RED: a FILE track gets a note, not a pointer" "$OUT" "resolves to a FILE"
expect_says "RED: INDEX.md without markers is reported, not rewritten" "$OUT" "INDEX.md does not exist"

OUT=$(cd "$FX" && python3 "$INDEX" --write --project-root "$FX" 2>&1); rc=$?
expect_exit "WRITE: applying changes reports exit 1 (something changed)" 1 "$rc"
[ -f "$FX/gaps/alpha/comms/$PAST-one-meeting.md" ] \
  && ok "WRITE: the pointer exists" || bad "WRITE: the pointer exists"
expect_says "WRITE: the pointer body carries this meeting's topic" \
  "$(cat "$FX/gaps/alpha/comms/$PAST-one-meeting.md")" "важное"

OUT=$(cd "$FX" && python3 "$INDEX" --check --project-root "$FX" 2>&1); rc=$?
# Exit 0 although INDEX.md is still missing, and that is the intended split: a
# NOTE is not drift. Whether this project wants a registry file at all is its
# own call, and creating one unasked is exactly the "plugin writes into your
# tree" move the field repositories objected to. The note stays visible in
# `--check`; only real staleness sets the exit code and wakes the signal.
expect_exit "GREEN: a second check finds the pointers in sync (a note is not drift)" 0 "$rc"
expect_says "GREEN: the missing registry is still reported as a note" "$OUT" "INDEX.md does not exist"
expect_not_says "GREEN: and no longer proposes the pointer" "$OUT" "update gaps/alpha/comms"

printf '# Реестр\n\n<!-- registry:start -->\n<!-- registry:end -->\n' > "$FX/meetings/INDEX.md"
OUT=$(cd "$FX" && python3 "$INDEX" --write --project-root "$FX" 2>&1); rc=$?
expect_says "WRITE: the registry table lands between the markers" \
  "$(cat "$FX/meetings/INDEX.md")" "$PAST"
OUT=$(cd "$FX" && python3 "$INDEX" --check --project-root "$FX" 2>&1); rc=$?
expect_exit "GREEN: everything in sync ⇒ exit 0" 0 "$rc"

# A pointer whose meeting stopped naming that track is ours to remove.
sed -i.bak 's|  - gaps/alpha|  - incidents/one|' "$FX/meetings/$PAST-one/index.md"
rm -f "$FX/meetings/$PAST-one/index.md.bak"
OUT=$(cd "$FX" && python3 "$INDEX" --check --project-root "$FX" 2>&1); rc=$?
expect_says "RED: a pointer for a dropped track is proposed for removal" "$OUT" "remove gaps/alpha/comms"

# A file we did not generate is never touched.
printf -- '---\ntype: meeting-link\n---\n\nнаписано человеком\n' \
  > "$FX/incidents/one/comms/$PAST-one-meeting.md"
OUT=$(cd "$FX" && python3 "$INDEX" --check --project-root "$FX" 2>&1); rc=$?
expect_says "GREEN: a hand-written pointer is left alone, with a note" "$OUT" "was not generated"

echo ""
echo "== wording of generated files is the project's, not the plugin's =="

# The generator writes into somebody else's repository, so the language of what
# it writes cannot be the language its authors happen to work in. Default is
# English; a project switches with one key, or renames individual columns.
POINTER="$FX/gaps/alpha/comms/$PAST-one-meeting.md"
rm -f "$FX/.claude/vdm-plugins.json" 2>/dev/null
sed -i.bak 's|  - incidents/one|  - gaps/alpha|' "$FX/meetings/$PAST-one/index.md"
rm -f "$FX/meetings/$PAST-one/index.md.bak"
rm -f "$POINTER"
OUT=$(cd "$FX" && python3 "$INDEX" --write --project-root "$FX" 2>&1)
expect_says "GREEN: default wording is English" "$(cat "$POINTER")" "Topics on this track:"
expect_says "GREEN: and the registry header too" "$(cat "$FX/meetings/INDEX.md")" "| Date | Meeting |"

mkdir -p "$FX/.claude"
printf '{\n  "comms": {\n    "labels": "ru"\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
OUT=$(cd "$FX" && python3 "$INDEX" --write --project-root "$FX" 2>&1)
expect_says "GREEN: labels: ru switches the generated wording" "$(cat "$POINTER")" "Темы этого трека:"

printf '{\n  "comms": {\n    "labels": { "col-meeting": "Созвон" }\n  }\n}\n' \
  > "$FX/.claude/vdm-plugins.json"
OUT=$(cd "$FX" && python3 "$INDEX" --write --project-root "$FX" 2>&1)
REG=$(cat "$FX/meetings/INDEX.md")
expect_says "GREEN: a map overrides one column" "$REG" "Созвон"
expect_says "GREEN: …and the rest stays English" "$REG" "| Date |"
rm -f "$FX/.claude/vdm-plugins.json"

echo ""
echo "== pointers: every link is computed from the pointer's own directory =="

# Field report 2026-09-23: `../../<meeting>` was written into every pointer.
# From a one-segment track that is right; from `<root>/<a>/<b>/comms/` it lands
# in `<root>/<a>/meetings/` — 87 of 87 pointers in one repository opened
# nothing. Tracks of depth 1, 2 and 3, each link resolved on disk.
mkdir -p "$FX/solo" "$FX/program/2026-2027/alpine-skills"
mk_meeting "$PAST-deep" "type: meeting
date: $PAST
tracks:
  - solo
  - gaps/alpha
  - program/2026-2027/alpine-skills" "index.md"
OUT=$(cd "$FX" && python3 "$INDEX" --write --project-root "$FX" 2>&1)
resolves() { # resolves <pointer> — every markdown link target in it exists
  python3 - "$1" <<'PY'
import os, re, sys
p = sys.argv[1]; here = os.path.dirname(p)
links = re.findall(r"\]\(([^)]+)\)", open(p, encoding="utf-8").read())
sys.exit(0 if links and all(os.path.exists(os.path.normpath(os.path.join(here, l))) for l in links) else 1)
PY
}
for t in solo gaps/alpha program/2026-2027/alpine-skills; do
  if resolves "$FX/$t/comms/$PAST-deep-meeting.md"; then
    ok "the pointer in $t/comms/ opens the meeting"
  else
    bad "the pointer in $t/comms/ opens the meeting" "$(grep -o '](.*)' "$FX/$t/comms/$PAST-deep-meeting.md" | head -2)"
  fi
done

echo ""
echo "== wikilink mode, registry columns, materials and topic anchors =="

mkdir -p "$FX/people"
printf '# Ivan\n' > "$FX/people/ivan-petrov.md"
mkdir -p "$FX/.claude"
cat > "$FX/.claude/vdm-plugins.json" <<'JSON'
{
  "comms": {
    "link-style": "wikilink",
    "registry-columns": ["date", "meeting", "people", "tracks", "topics", "materials"],
    "series-columns": ["date", "meeting", "people"]
  }
}
JSON
mkdir -p "$FX/meetings/$PAST-rich"
cat > "$FX/meetings/$PAST-rich/index.md" <<EOF
---
type: meeting
date: $PAST
series: plc
people: [ivan-petrov, nobody-profiled]
tracks: [gaps/alpha]
topics:
  - name: "First: the question"
    track: gaps/alpha
  - name: "A tail"
    track: null
    tail: true
---

# A rich meeting

## Topic 1. First: the question

> Track: [[../../gaps/alpha/index|alpha]]

## Topic 2. A tail
EOF
printf 'agenda\n' > "$FX/meetings/$PAST-rich/agenda.md"
printf 'Speaker 1: …\n' > "$FX/meetings/$PAST-rich/transcript.txt"
printf '# alpha\n' > "$FX/gaps/alpha/index.md"
printf -- '---\ntype: meeting-series\nslug: plc\n---\n\n<!-- meetings:start -->\n<!-- meetings:end -->\n' \
  > "$FX/meetings/plc.md"
printf '# Registry\n\n<!-- registry:start -->\n<!-- registry:end -->\n' > "$FX/meetings/INDEX.md"
OUT=$(cd "$FX" && python3 "$INDEX" --write --project-root "$FX" 2>&1)
REG=$(cat "$FX/meetings/INDEX.md")
PTR=$(cat "$FX/gaps/alpha/comms/$PAST-rich-meeting.md")
expect_says "WIKI: the meeting is a wikilink, pipe escaped inside the table" "$REG" "[[$PAST-rich/index\\|A rich meeting]]"
expect_says "WIKI: a profiled person links to the profile" "$REG" "[[../people/ivan-petrov\\|ivan-petrov]]"
expect_says "WIKI: …an unprofiled one stays plain text" "$REG" ", nobody-profiled |"
expect_says "WIKI: a track links to its index" "$REG" "[[../gaps/alpha/index\\|alpha]]"
expect_says "WIKI: topics count their tails" "$REG" "| 2 (+1 tail) |"
expect_says "WIKI: materials list the agenda and the transcript" "$REG" "[[$PAST-rich/agenda\\|agenda]] · [[$PAST-rich/transcript.txt\\|transcript]]"
expect_says "WIKI: the header follows the configured columns" "$REG" "| Date | Meeting | Participants | Tracks | Topics | Materials |"
expect_says "WIKI: a series file takes its own columns" "$(cat "$FX/meetings/plc.md")" "| Date | Meeting | Participants |"
expect_says "WIKI: the pointer links back with a wikilink, three levels up" "$PTR" "[[../../../meetings/$PAST-rich/index|index.md]]"
expect_says "WIKI: the pointer lists the materials" "$PTR" "[[../../../meetings/$PAST-rich/transcript.txt|transcript]]"
expect_says "WIKI: a topic links to its own heading, exactly as written" "$PTR" "[[../../../meetings/$PAST-rich/index#Topic 1. First: the question|First: the question]]"
expect_not_says "WIKI: no markdown link is left in the pointer" "$PTR" "]("

printf '{\n  "comms": {\n    "registry-columns": ["date", "nonsense"]\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
OUT=$(cd "$FX" && python3 "$INDEX" --check --project-root "$FX" 2>&1)
expect_says "an unknown column is named, not silently dropped" "$OUT" "unknown column(s) nonsense"
rm -f "$FX/.claude/vdm-plugins.json"

echo ""
echo "== meeting-rules: a project's own conventions, off until named =="

# Field report 2026-09-23: a deliberately broken agenda and series file — the
# repository's own linter found nine errors, this one answered "ok". Every
# rule below is theirs, so every rule sits behind a key. First: with no key,
# the same broken files stay clean under the floor (the floor is not raised).
mkdir -p "$FX/meetings/$FUTURE-broken"
cat > "$FX/meetings/$FUTURE-broken/agenda.md" <<EOF
---
type: meeting
date: $FUTURE
gap: gaps/alpha
meeting_date: $FUTURE
people: [ivan-petrov, ghost-person]
tracks: [gaps/alpha]
topics:
  - name: "One"
    track: gaps/alpha
    must: true
    owner: ivan-petrov
  - name: "Two"
    track: gaps/alpha
    must: true
    owner: ghost-person
  - name: "Three"
    track: gaps/alpha
    must: true
  - name: "Tail"
    track: null
    tail: true
---

# A broken agenda

## Topic 1. One

> Track: [[../../gaps/alpha/index|alpha]]

## Topic 2. Two

plain prose where the track line should be

## Topic 3. Three

> Track: somewhere unnamed

## Topic 4. Tail

> Track: tail — nobody's yet
EOF
printf -- '---\ntype: meeting-series\nslug: board\n---\n\n# not the board\n' > "$FX/meetings/wrongslug.md"
printf -- '---\ntype: meeting-series\n---\n\n# no slug at all\n' > "$FX/meetings/noslug.md"

rm -f "$FX/.claude/vdm-plugins.json"
run_lint "$FX/meetings/$FUTURE-broken/agenda.md"; rc=$?
expect_exit "GREEN: without meeting-rules the broken agenda passes the floor" 0 "$rc"
run_lint "$FX/meetings/noslug.md"; rc=$?
expect_exit "GREEN: a series file without slug passes the floor" 0 "$rc"
run_lint "$FX/meetings/wrongslug.md"; rc=$?
expect_exit "RED (floor): a slug that disagrees with the file name ⇒ exit 1" 1 "$rc"
expect_says "RED (floor): …names both" "$OUT" "disagrees with the file name wrongslug.md"

cat > "$FX/.claude/vdm-plugins.json" <<'JSON'
{
  "comms": {
    "topic-sections": true,
    "people-dir": "people",
    "meeting-rules": {
      "forbidden-keys": ["gap", "gaps", "sent", "draft", "meeting_date"],
      "people-profiles": true,
      "topic-owner": ["agenda"],
      "tail-owner": true,
      "max-must": 2,
      "topic-track-line": "> Track:",
      "series-slug": true,
      "covered-bool": true,
      "unique-topics": true,
      "required-keys": ["series", "tracks"]
    }
  }
}
JSON
run_lint "$FX/meetings/$FUTURE-broken/agenda.md"; rc=$?
expect_exit "RED: the broken agenda fails once the rules are named" 1 "$rc"
expect_says "rule 1: a retired key" "$OUT" "\`gap:\` is a retired key"
expect_says "rule 1: …each of them" "$OUT" "\`meeting_date:\` is a retired key"
expect_says "rule 2: a person without a profile" "$OUT" "no profile people/ghost-person.md"
expect_says "rule 2: …a topic owner without one" "$OUT" "owner ghost-person has no profile"
expect_says "rule 3: an agenda topic without an owner" "$OUT" "topic 3 «Three» has no \`owner\`"
expect_says "rule 4: a tail without an owner" "$OUT" "topic 4 «Tail» is a tail (no track) with no \`owner\`"
expect_says "rule 5: three must-topics where two are allowed" "$OUT" "3 topics are \`must: true\` — at most 2"
expect_says "rule 6: a section that does not open with the track line" "$OUT" "under «## Topic 2. Two» the first line is not «> Track: …»"
expect_says "rule 6: a track line naming no track and no tail" "$OUT" "«## Topic 3. Three»: the «> Track:» line names neither"
expect_not_says "rule 6: a linked track line passes" "$OUT" "Topic 1. One»"
expect_not_says "rule 6: the word tail passes" "$OUT" "Topic 4. Tail»:"
expect_says "rule 9: a required key that is absent" "$OUT" "no \`series:\`"
expect_not_says "rule 9: a required key that is present is not reported" "$OUT" "no \`tracks:\`"
run_lint "$FX/meetings/noslug.md"; rc=$?
expect_exit "rule 7: series-slug asks every series file for a slug" 1 "$rc"

mkdir -p "$FX/meetings/$PAST-record"
cat > "$FX/meetings/$PAST-record/index.md" <<EOF
---
type: meeting
date: $PAST
series: null
tracks: [gaps/alpha]
topics:
  - name: "Same"
    track: gaps/alpha
    covered: partially
  - name: "Same"
    track: gaps/alpha
    covered: true
---

# A record

## Topic 1. Same

> Track: [[../../gaps/alpha/index|alpha]]

## Topic 2. Same

> Track: [[../../gaps/alpha/index|alpha]]
EOF
run_lint "$FX/meetings/$PAST-record/index.md"; rc=$?
expect_exit "rule 8: covered and repeated names are warnings — no block" 0 "$rc"
expect_says "rule 8: covered that is not a bool" "$OUT" "\`covered: partially\` is neither true nor false"
expect_says "rule 8: a repeated topic name" "$OUT" "topic name «Same» repeats"

mkdir -p "$FX/meetings/$FUTURE-imported"
cat > "$FX/meetings/$FUTURE-imported/agenda.md" <<EOF
---
type: meeting
date: $FUTURE
series: null
migrated_from: [gaps/alpha/comms/old-notes.md]
people: [ghost-person]
tracks: [gaps/alpha]
topics:
  - name: "Imported"
    track: null
    tail: true
    must: true
---

# imported as it was
EOF
run_lint "$FX/meetings/$FUTURE-imported/agenda.md"; rc=$?
expect_exit "migrated_from: an imported record is not failed for predating the rules" 0 "$rc"
expect_says "migrated_from: …the reference rules still say what is missing" "$OUT" "no profile people/ghost-person.md"
rm -f "$FX/.claude/vdm-plugins.json"

echo ""
echo "== who reads which meeting file: the agenda is the owner's, the pitch the counterpart's =="
# Field case (command-center, 2026-10-01): half an hour before a meeting the owner
# could not use the agenda as it stood — the internal and the external were mixed
# in one sentence — and the clean pitch was assembled minutes before it began.
# The pitch names the agenda's topics; a spoken agenda topic says `pitch: true`.
AUD="$FX/meetings/$FUTURE-audience"; mkdir -p "$AUD"
# aud_agenda <topic-1 name> [extra frontmatter line] — the warning is line 18, the speech line 20.
aud_agenda() {
  cat > "$AUD/agenda.md" <<EOF
---
type: meeting
date: $FUTURE
tracks: [gaps/alpha]
topics:
  - name: "$1"
    track: gaps/alpha
    pitch: true
  - name: "Recovery flow"
    track: gaps/alpha
${2:-series: null}
---

# The owner's sheet

## Topic 1. $1

⚠️ No branch is agreed yet; we name the dependency ourselves.

**Pitch**: we ask for the requirements first.
EOF
}
# aud_pitch <file> <topics list> [extra frontmatter line] — lines 15 and 17 are internal.
aud_pitch() {
  cat > "$AUD/$1" <<EOF
---
type: meeting
date: $FUTURE
topics: $2
${3:-series: null}
---

# Meeting

## 1. Passwords: the request from sales

Anna, we need the requirements before development starts.

⚠ Do not name dates.

for myself: they will push back on the timeline.
EOF
}
aud_agenda "Password policy"
run_lint "$AUD/agenda.md"; rc=$?
expect_exit "RED: an agenda topic that is spoken, and no pitch ⇒ exit 1" 1 "$rc"
expect_says "…names the topic and where its words belong" "$OUT" "topic «Password policy» is spoken (\`pitch: true\`), and no pitch*.md here lists it"
aud_pitch pitch.md '["Password policy"]'
run_lint "$AUD/agenda.md"; rc=$?
expect_exit "GREEN: the pitch lists it by name ⇒ exit 0" 0 "$rc"
run_lint "$AUD/pitch.md"; rc=$?
expect_exit "GREEN: …and the pitch's topic is the meeting's ⇒ exit 0" 0 "$rc"
aud_pitch pitch.md '["Passwords"]'
run_lint "$AUD/pitch.md"; rc=$?
expect_exit "RED: a pitch topic the meeting does not have ⇒ exit 1" 1 "$rc"
expect_says "…matched by name, not by order" "$OUT" "pitch topic «Passwords» is not a topic of this meeting"
run_lint "$AUD/agenda.md"; rc=$?
expect_exit "RED: …and the agenda's spoken topic is unlisted again ⇒ exit 1" 1 "$rc"
rm -f "$AUD/pitch.md"
aud_pitch pitch-v2.md '["Password policy"]'
run_lint "$AUD/agenda.md"; rc=$?
expect_exit "GREEN: a later version of the pitch counts ⇒ exit 0" 0 "$rc"
rm -f "$AUD/pitch-v2.md"
aud_agenda "Password policy" "migrated_from: elsewhere"
run_lint "$AUD/agenda.md"; rc=$?
expect_exit "GREEN: an imported agenda is not failed for having no pitch ⇒ exit 0" 0 "$rc"
mkdir -p "$FX/meetings/$FUTURE-solo"
AUD_SAVE="$AUD"; AUD="$FX/meetings/$FUTURE-solo"
aud_pitch pitch.md '["Anything"]'
run_lint "$AUD/pitch.md"; rc=$?
expect_exit "GREEN: a pitch with nothing to be matched against ⇒ exit 0" 0 "$rc"
AUD="$AUD_SAVE"; rm -rf "$FX/meetings/$FUTURE-solo"

aud_agenda "Password policy"
aud_pitch pitch.md '["Password policy"]'
run_lint "$AUD/agenda.md" "$AUD/pitch.md"; rc=$?
expect_exit "GREEN: without the rules, speech in the agenda and the internal in the pitch pass the floor ⇒ exit 0" 0 "$rc"
mkdir -p "$FX/.claude"
cat > "$FX/.claude/vdm-plugins.json" <<'JSON'
{"comms": {"meeting-rules": {"speech-markers": ["**Pitch**"], "internal-markers": ["⚠️", "For myself", "we hold"]}}}
JSON
run_lint "$AUD/agenda.md"; rc=$?
expect_exit "RED: speech in the agenda ⇒ exit 1" 1 "$rc"
expect_says "…named by its line in the file" "$OUT" "line 20 carries «**Pitch**» — what is said aloud lives in pitch.md"
expect_not_says "GREEN: …while a warning in the agenda is the owner's to keep" "$OUT" "line 18 carries"
run_lint "$AUD/pitch.md"; rc=$?
expect_exit "RED: the internal in the pitch ⇒ exit 1" 1 "$rc"
expect_says "…a warning sign without its variation selector is the same mark" "$OUT" "line 14 carries «⚠️»"
expect_says "…and a marker is matched case-blind" "$OUT" "line 16 carries «For myself»"
aud_agenda "Password policy: we hold the line"
run_lint "$AUD/agenda.md"; rc=$?
expect_says "RED: a position in a topic's name — the anchor and the record's heading" "$OUT" "topic name «Password policy: we hold the line» carries «we hold»"
aud_pitch pitch.md '["Password policy"]' "migrated_from: elsewhere"
run_lint "$AUD/pitch.md"; rc=$?
expect_exit "GREEN: an imported pitch is history ⇒ exit 0" 0 "$rc"
cat > "$FX/.claude/vdm-plugins.json" <<'JSON'
{"comms": {"topic-sections": true}}
JSON
aud_agenda "Password policy"
cat > "$AUD/pitch.md" <<EOF
---
type: meeting
date: $FUTURE
topics: ["Password policy"]
---

# Meeting

## 1. Passwords: the request from sales

Anna, we need the requirements before development starts.
EOF
run_lint "$AUD/pitch.md"; rc=$?
expect_exit "GREEN: topic-sections does not ask a pitch for the topics' names as headings ⇒ exit 0" 0 "$rc"
rm -rf "$AUD"

echo ""
echo "== the pitch is shown on the screen whole =="

# The owner, 2026-10-29: "pitch is always what can be shared … I will share the
# whole Obsidian window". The window shows the properties and every link, and a
# link opens on the same screen.
SCR="$FX/meetings/$FUTURE-screen"; mkdir -p "$SCR"
cat > "$FX/.claude/vdm-plugins.json" <<'JSON'
{"comms": {"meeting-rules": {"required-keys": ["series", "tracks"]}}}
JSON
scr_pitch() { # scr_pitch <dir> <date> <extra frontmatter lines> <body>
  printf -- '---\ntype: meeting\ndate: %s\nseries: null\n%s---\n\n# Meeting\n\n%s\n' "$2" "$3" "$4" > "$1/pitch.md"
}
scr_pitch "$SCR" "$FUTURE" "" '![[scheme.png]] and ![flow](flow.svg) — the diagrams they have seen.
The public page: [policy](https://example.com/policy); further down: [below](#2-next), [[#2. Next]].

```
[agenda](agenda.md) inside a code block is text, not a link
```'
run_lint "$SCR/pitch.md"; rc=$?
expect_exit "GREEN: no tracks, embedded images, an outside URL, anchors, a link in a code block ⇒ exit 0" 0 "$rc"
expect_silent "…and the project's required keys are not asked of the pitch" "$OUT"
printf -- '---\ntype: meeting\ndate: %s\nseries: null\n---\n\n# Agenda\n' "$FUTURE" > "$SCR/agenda.md"
run_lint "$SCR/agenda.md"; rc=$?
expect_says "GREEN: …while the agenda still owes them" "$OUT" "no \`tracks:\` — comms.meeting-rules.required-keys asks for it"
rm -f "$SCR/agenda.md"

scr_pitch "$SCR" "$FUTURE" $'tracks: [gaps/alpha]\n' 'Text.'
run_lint "$SCR/pitch.md"; rc=$?
expect_exit "RED: a pitch of a meeting ahead with a track in its properties ⇒ exit 1" 1 "$rc"
expect_says "…the properties are on the screen, the tracks live in the agenda" "$OUT" "\`tracks: gaps/alpha\` — a pitch is shown on the screen with its properties"
scr_pitch "$SCR" "$FUTURE" $'tracks: null\n' 'Text.'
run_lint "$SCR/pitch.md"; rc=$?
expect_exit "GREEN: \`tracks: null\` names no track ⇒ exit 0" 0 "$rc"

scr_pitch "$SCR" "$FUTURE" "" '[agenda](agenda.md) for the order.
See [[../../gaps/alpha/notes]] and [Anna](../../people/anna.md).
![[agenda]]'
run_lint "$SCR/pitch.md"; rc=$?
expect_exit "RED: links into the project from a pitch ⇒ exit 1" 1 "$rc"
expect_says "…named by the line in the file" "$OUT" "line 9 links to «agenda.md»"
expect_says "…a wikilink into a track" "$OUT" "links to «../../gaps/alpha/notes»"
expect_says "…a link to a profile" "$OUT" "links to «../../people/anna.md»"
expect_says "…and a note embedded whole is a link too" "$OUT" "line 11 links to «agenda»"

# The one note to the owner in it (crystal `meetings-pitch-block-and-their-agenda`):
# folded, first under the heading, its title neutral — the title is what shows.
UB="the update block"
upd() { scr_pitch "$SCR" "$FUTURE" "" "$1"; run_lint "$SCR/pitch.md"; rc=$?; }
for t in 'Обновление 19.11' 'Update 19.11'; do
  upd "> [!warning]- $t"$'\n> **Changed:** topic 1, [KEY-1](https://example.com/KEY-1).\n> - watch the date\n\n## 1. One'
  expect_silent "GREEN: a folded «${t}» first under the heading" "$OUT"
done
upd $'Text.\n\n> [!note] The plan\n> three steps\n\nAn update 19.11 in words.'
expect_silent "GREEN: another callout and the word in the text are not the block" "$OUT"
upd $'```\n> [!warning] Update 19.11, long\n```'
expect_silent "GREEN: nor is one inside a code block" "$OUT"
updred() { upd "$2"; expect_says "RED: $1" "$OUT" "$3"; expect_says "…named as the block's line" "$OUT" "line 9, $UB"; expect_exit "…an error" 1 "$rc"; }
updred "unfolded" $'> [!warning] Update 19.11\n> x' "not a folded"
updred "open by default" $'> [!warning]+ Update 19.11\n> x' "not a folded"
updred "not a warning — not noticeable" $'> [!note]- Update 19.11\n> x' "not a folded"
updred "a title that tells" $'> [!warning]- Update 19.11 — they did not answer\n> x' "says more than the word and the date"
updred "a title with no date" $'> [!warning]- Обновление\n> x' "says more than the word and the date"
updred "empty" $'> [!warning]- Update 19.11\n\n## 1. One' "holds nothing"
upd $'Text.\n\n> [!warning]- Update 19.11\n> x'
expect_says "RED: below the text" "$OUT" "line 11, $UB: it is not the first thing under the heading"
upd $'> [!warning]- Update 19.11\n> x\n\n> [!warning]- Update 18.11\n> y'
expect_says "RED: a second one" "$OUT" "line 12, $UB: it is the second one — one block holds the last update; the form is"
expect_not_says "GREEN: …the first is fine" "$OUT" "line 9"
upd $'> [!warning]- Update 19.11\n> see [agenda](agenda.md) and [[KEY-1]]'
expect_says "RED: a link into the project inside the block" "$OUT" "line 10 links to «agenda.md»"
expect_says "RED: …a ticket's wikilink too" "$OUT" "line 10 links to «KEY-1»"
cp "$FX/.claude/vdm-plugins.json" "$TMP/scr.json"
printf '{"comms": {"meeting-rules": {"internal-markers": ["not to say"]}}}' > "$FX/.claude/vdm-plugins.json"
upd $'> [!warning]- Update 19.11\n> not to say: the budget'
expect_says "RED: an internal marker inside the block" "$OUT" "line 10 carries «not to say»"
mv "$TMP/scr.json" "$FX/.claude/vdm-plugins.json"
printf -- '---\ntype: meeting\ndate: %s\n---\n\n> [!warning]- Update 19.11\n> x\n' "$FUTURE" > "$SCR/pitch.md"
run_lint "$SCR/pitch.md"; expect_not_says "GREEN: a pitch with no heading — first is first" "x $OUT" "$UB"
printf -- '---\ntype: meeting\ndate: %s\n---\n\n> [!warning] Update 19.11\n> x\n' "$FUTURE" > "$SCR/agenda.md"
run_lint "$SCR/agenda.md"; expect_not_says "GREEN: the agenda's own block is open and free of the form" "x $OUT" "$UB"
rm -f "$SCR/agenda.md"
OUT=$(python3 "$LINT" --print-contract --project-root "$FX" 2>&1)
expect_says "--print-contract names the block" "$OUT" "[!warning]- Update DD.MM"

# History: a pitch already shown, and a pitch imported as it was.
PSCR="$FX/meetings/$PAST-screen"; mkdir -p "$PSCR"
scr_pitch "$PSCR" "$PAST" $'tracks: [gaps/alpha]\n' $'[agenda](agenda.md)\n\n> [!warning] Update 19.11'
run_lint "$PSCR/pitch.md"; rc=$?
expect_not_says "GREEN: a pitch of a meeting already held is not fitted to the rule" "$OUT" "shown on the screen"
expect_not_says "GREEN: …nor its update block to the form" "$OUT" "$UB"
scr_pitch "$SCR" "$FUTURE" $'tracks: [gaps/alpha]\nmigrated_from: elsewhere\n' $'[agenda](agenda.md)\n\n> [!warning] Update 19.11'
run_lint "$SCR/pitch.md"; rc=$?
expect_exit "GREEN: an imported pitch is history ⇒ exit 0" 0 "$rc"
rm -rf "$SCR" "$PSCR"
rm -f "$FX/.claude/vdm-plugins.json"

# The plugin's templates, filled the way a meeting fills them, meet the floor and
# the audience rules a project would name.
TPL="$FX/meetings/$FUTURE-from-templates"; mkdir -p "$TPL"
cat > "$FX/.claude/vdm-plugins.json" <<'JSON'
{"comms": {"topic-sections": true, "meeting-rules": {"speech-markers": ["**Pitch**"], "internal-markers": ["⚠️", "For myself"]}}}
JSON
for role in agenda prep pitch questions index; do
  sed -e "s/YYYY-MM-DD/$FUTURE/" -e 's/name: ""/name: "Password policy"/' -e 's/track: null/track: gaps\/alpha/' -e 's/<name>/Password policy/' \
      -e 's/tracks: \[\]/tracks: [gaps\/alpha]/' -e 's/^topics: \[\]/topics: ["Password policy"]/' \
      "$P/templates/meeting/$role.md" > "$TPL/$role.md"
done
run_lint "$TPL/agenda.md" "$TPL/prep.md" "$TPL/pitch.md" "$TPL/questions.md" "$TPL/index.md"; rc=$?
expect_exit "GREEN: the five templates, filled, are clean under the rules ⇒ exit 0" 0 "$rc"
expect_silent "…without a single warning" "$OUT"
rm -rf "$TPL"
rm -f "$FX/.claude/vdm-plugins.json"

echo ""
echo "== the letters skill: section numbers and moved files stand =="
# Scripts, other skills and other projects point at `letters § N`; what moved to
# references/ keeps its heading and names its file (crystal letters-skill-weight).
LSK="$P/skills/letters"
missing=""
for n in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  grep -q "^## $n\\. " "$LSK/SKILL.md" || missing="$missing $n"
done
[ -z "$missing" ] && ok "§ 1–15 are all there" || bad "§ 1–15 are all there" "missing:$missing"
for f in "$LSK"/references/*.md; do
  grep -qF "skills/letters/references/${f##*/}" "$LSK/SKILL.md" \
    && ok "SKILL.md says when to read ${f##*/}" || bad "SKILL.md says when to read ${f##*/}" "not named"
done
for r in $(grep -oE 'skills/letters/references/[a-z-]+\.md' "$LSK/SKILL.md" | sort -u); do
  [ -f "$P/$r" ] && ok "$r exists" || bad "$r exists" "no such file"
done
# § 4 let an urgent track move any recurring meeting the owner organises — the
# owner's own block, held for hours they cannot give, included (crystal
# letters-mail-over-meetings). The item alone is read, its lines joined.
STEP="$(awk '/^- \*\*The step after goes by letter/{p=1; print; next} /^- /{p=0} p' "${COMMS_LETTERS_MD:-$LSK/SKILL.md}" | tr -s ' \n' '  ')"
expect_says "RED: what can move is a recurring meeting with other attendees" "$STEP" "What can move is a recurring meeting the owner organises with other attendees."
expect_says "RED: …the owner's own block with no one else in it stays" "$STEP" "own block with no one else in it is busy time and stays"
expect_says "…and anything else moves only by the owner's word" "$STEP" "anything else moves only by the owner's word"
expect_says "RED: the window tool is named with its limit — not every project has it" "$STEP" "\`meeting_windows\`, where open to the project"
expect_says "RED: a recurring meeting's window is free at every occurrence" "$STEP" "free at every occurrence"

echo "== outgoing letters: what to attach is a checklist the sender can click =="

# Field report 2026-09-23: a draft said "attached", listed the file in
# frontmatter and as a path in backticks in the header — and the person sending
# it by hand never saw either. The shape below is that draft's.
mkdir -p "$FX/gaps/alpha/comms/attachments"
LETTER="$FX/gaps/alpha/comms/2026-09-23-reply-out.md"
cat > "$LETTER" <<'EOF'
---
draft: true
attachments:
  - attachments/summary.pdf
---

> 📎 attach when sending: `attachments/summary.pdf`

The summary is attached.
EOF
run_lint "$LETTER"; rc=$?
expect_exit "RED: attachments in frontmatter and a path in backticks ⇒ exit 1" 1 "$rc"
expect_says "RED: …says where the sender actually looks" "$OUT" "reads the body, not the frontmatter"

cat > "$LETTER" <<'EOF'
---
draft: true
attachments:
  - attachments/summary.pdf
---

## 📎 Attach before sending

- [ ] [Summary of the survey.pdf](attachments/summary.pdf) — the numbers; the recipient is new to the thread, so earlier attachments do not carry over

The summary is attached.
EOF
run_lint "$LETTER"; rc=$?
expect_exit "RED: a checklist item linking a file that is not there ⇒ exit 1" 1 "$rc"
expect_says "RED: …names the missing file" "$OUT" "attachments/summary.pdf, which does not exist"
printf '%%PDF-1.7\n' > "$FX/gaps/alpha/comms/attachments/summary.pdf"
run_lint "$LETTER"; rc=$?
expect_exit "GREEN: one linked checkbox per existing file ⇒ exit 0" 0 "$rc"

sed -i.bak 's|^- \[ \] \[Summary of the survey.pdf\](attachments/summary.pdf)|- [ ] `attachments/summary.pdf`|' "$LETTER"
rm -f "$LETTER.bak"
run_lint "$LETTER"; rc=$?
expect_exit "RED: an item that is a path in backticks, not a link ⇒ exit 1" 1 "$rc"
expect_says "RED: …and says why" "$OUT" "is not a link to the file"

printf -- '---\nsent: 2026-09-20\nattachments:\n  - attachments/gone.pdf\n---\n\nSent long ago.\n' > "$LETTER"
run_lint "$LETTER"; rc=$?
expect_exit "GREEN: a letter that went out is history — not checked" 0 "$rc"
printf -- '---\ndraft: true\n---\n\nNothing attached here.\n' > "$LETTER"
run_lint "$LETTER"; rc=$?
expect_exit "GREEN: a draft that attaches nothing is never asked about attachments" 0 "$rc"

printf -- '---\ndraft: true\nattachments: [attachments/summary.pdf]\n---\n\nAttached.\n' > "$LETTER"
OUT=$(payload Write "$LETTER" "x" | (cd "$FX" && bash "$LINTSH" --hook) 2>&1); rc=$?
expect_exit "HOOK: a letter written without its checklist comes back as feedback (exit 2)" 2 "$rc"
expect_says "HOOK: …headed as a letter, not a meeting" "$OUT" "this outgoing letter does not meet the contract"
rm -f "$LETTER"

echo ""
echo "== fail-closed: the two blocking hooks with python3 stripped from PATH =="

FARM="$TMP/bin-nopy"
mkdir -p "$FARM"
for t in bash sh grep sed awk cat tr mktemp date git printf head tail sort uniq wc find \
         dirname basename cut env mv rm mkdir readlink stat diff cp touch ls tee xargs \
         cmp true false test expr realpath id uname; do
  p=$(command -v "$t" 2>/dev/null) && ln -sf "$p" "$FARM/$t"
done
JQ=$(command -v jq 2>/dev/null || true)
[ -n "$JQ" ] && ln -sf "$JQ" "$FARM/jq"

hook_payload=$(payload Write "$FX/meetings/$PAST-one/index.md" "x")
OUT=$(printf '%s' "$hook_payload" | env -i HOME="$HOME" LC_ALL=C PATH="$FARM" \
      bash -c "bash '$LINTSH' --hook" 2>&1); rc=$?
expect_exit "RED: comms-lint hook without python3 ⇒ exit 2" 2 "$rc"
expect_says "RED: it says NOT CHECKED" "$OUT" "NOT CHECKED"
expect_says "…and here the way out is python3" "$OUT" "install python3"
# The way out names the cause (crystal-wake, Sidetrack #20).
LINTFARM="$TMP/bin-halfpy-lint"
mkdir -p "$LINTFARM"
for f in "$FARM"/*; do ln -sf "$(readlink "$f")" "$LINTFARM/${f##*/}"; done
printf '#!/bin/bash\nif [ "$1" = -c ]; then exec "%s" "$@"; fi\necho "ZeroDivisionError: boom" >&2\nexit 3\n' "$(command -v python3)" > "$LINTFARM/python3"
chmod +x "$LINTFARM/python3"
OUT=$(printf '%s' "$hook_payload" | env -i HOME="$HOME" LC_ALL=C PATH="$LINTFARM" \
      bash -c "bash '$LINTSH' --hook" 2>&1); rc=$?
expect_exit "comms-lint: the linter failed ⇒ exit 2" 2 "$rc"
expect_says "RED: …it is the gate" "$OUT" "defect of the gate, not of this machine"
expect_says "RED: …with the error" "$OUT" "ZeroDivisionError: boom"
expect_not_says "RED: …not «install»" "$OUT" "install python3"
printf '#!/bin/sh\necho "ZeroDivisionError: boom" >&2\nexit 1\n' > "$LINTFARM/python3"
OUT=$(printf '%s' "$hook_payload" | env -i HOME="$HOME" LC_ALL=C PATH="$LINTFARM" \
      bash -c "bash '$LINTSH' --hook" 2>&1); rc=$?
expect_exit "comms-lint: python3 broken ⇒ exit 2" 2 "$rc"
expect_says "RED: …repair it" "$OUT" "python3 is on PATH and did not answer"
expect_not_says "RED: …not «install»" "$OUT" "install python3"

out_payload=$(payload Write "$FX/gaps/alpha/comms/2026-09-21-new-out.md" "$SENT")
OUT=$(printf '%s' "$out_payload" | env -i HOME="$HOME" LC_ALL=C PATH="$FARM" \
      bash -c "bash '$GUARD'" 2>&1); rc=$?
expect_exit "RED: draft guard without python3 ⇒ exit 2" 2 "$rc"
printf -- '---\ndraft: true\n---\n' > "$FX/gaps/alpha/comms/2026-10-13-farm-out.md"
edit_json=$(edit_payload Edit "$FX/gaps/alpha/comms/2026-10-13-farm-out.md" "draft: true" "sent: 2026-10-13")
OUT=$(printf '%s' "$edit_json" | env -i HOME="$HOME" LC_ALL=C PATH="$FARM" \
      bash -c "bash '$GUARD'" 2>&1); rc=$?
expect_exit "RED: an edit marking a letter sent, without python3 ⇒ NOT CHECKED, exit 2" 2 "$rc"
rm -f "$FX/gaps/alpha/comms/2026-10-13-farm-out.md"
sh_json=$(bash_payload "$FLIP" "$SX")
OUT=$(printf '%s' "$sh_json" | env -i HOME="$HOME" LC_ALL=C PATH="$FARM" \
      bash -c "bash '$SENTCHECK'" 2>&1); rc=$?
expect_exit "RED: the check after a shell command that names a letter, without python3 ⇒ exit 2" 2 "$rc"
expect_says "…and it says NOT CHECKED" "$OUT" "NOT CHECKED"
sh_json=$(bash_payload "ls -la" "$SX")
OUT=$(printf '%s' "$sh_json" | env -i HOME="$HOME" LC_ALL=C PATH="$FARM" \
      bash -c "bash '$SENTCHECK'" 2>&1); rc=$?
expect_exit "GREEN: same broken env, a command that touches no letter ⇒ exit 0" 0 "$rc"

printf -- '---\ndraft: true\n---\n' > "$FX/gaps/alpha/comms/2026-09-23-farm-out.md"
letter_payload=$(payload Write "$FX/gaps/alpha/comms/2026-09-23-farm-out.md" "x")
OUT=$(printf '%s' "$letter_payload" | env -i HOME="$HOME" LC_ALL=C PATH="$FARM" \
      bash -c "bash '$LINTSH' --hook" 2>&1); rc=$?
expect_exit "RED: an outgoing letter written without python3 ⇒ NOT CHECKED, exit 2" 2 "$rc"
rm -f "$FX/gaps/alpha/comms/2026-09-23-farm-out.md"

src_payload=$(payload Write "$FX/gaps/alpha/notes.md" "ordinary text")
OUT=$(printf '%s' "$src_payload" | env -i HOME="$HOME" LC_ALL=C PATH="$FARM" \
      bash -c "bash '$LINTSH' --hook" 2>&1); rc=$?
expect_exit "GREEN: same broken env, a file outside meetings/ ⇒ exit 0" 0 "$rc"

OUT=$(printf '%s' "$src_payload" | env -i HOME="$HOME" LC_ALL=C PATH="$FARM" \
      bash -c "bash '$GUARD'" 2>&1); rc=$?
expect_exit "GREEN: same broken env, a file outside comms/ ⇒ exit 0" 0 "$rc"

echo ""
echo "== frontmatter: valid YAML is read, not refused =="
# Field case, 2026-09-23 (program): `goal: |` — a block scalar — in 92
# files, because that repository's rule is that a goal has two halves on two
# lines. The reader stopped at the first continuation line; the hook turned
# that into a blocked write. 0.4.0 hid it for outgoing letters by reading them
# leniently, and the report stopped reproducing — while role files, series
# files and incoming letters kept failing. These cases are those survivors.

BS='goal: |
  На сейчас: первая половина.
  На будущее: вторая половина.'
mk_meeting "$FUTURE-bs" "type: meeting
date: $FUTURE
$BS
tracks: [gaps/alpha]" agenda.md
run_lint "$FX/meetings/$FUTURE-bs/agenda.md"; rc=$?
expect_exit "RED: a role file with a block-scalar goal is read ⇒ exit 0" 0 "$rc"
expect_silent "…and says nothing — no 'cannot read line'" "$OUT"

printf -- '---\ntype: meeting-series\n%s\n---\n\n# series\n' "$BS" > "$FX/meetings/bsseries.md"
run_lint "$FX/meetings/bsseries.md"; rc=$?
expect_exit "RED: a series file with a block scalar ⇒ exit 0" 0 "$rc"

mkdir -p "$FX/meetings/$FUTURE-bs/comms"
printf -- '---\ntype: comms\n%s\n---\n\n# incoming\n' "$BS" > "$FX/meetings/$FUTURE-bs/comms/$FUTURE-x-in.md"
run_lint "$FX/meetings/$FUTURE-bs/comms/$FUTURE-x-in.md"; rc=$?
expect_exit "RED: an incoming letter in a meeting dir with a block scalar ⇒ exit 0" 0 "$rc"

mk_meeting "$FUTURE-bstopic" "type: meeting
date: $FUTURE
tracks: [gaps/alpha]
topics:
  - name: Первая
    note: |
      строка один
      строка два
    track: gaps/alpha" agenda.md
run_lint "$FX/meetings/$FUTURE-bstopic/agenda.md"; rc=$?
expect_exit "RED: a block scalar INSIDE a topic item, siblings still read ⇒ exit 0" 0 "$rc"

mk_meeting "$FUTURE-plainml" "type: meeting
date: $FUTURE
goal: first half
  second half
tracks: [gaps/alpha]" agenda.md
run_lint "$FX/meetings/$FUTURE-plainml/agenda.md"; rc=$?
expect_exit "a value continued without a block header is still refused" 1 "$rc"
expect_says "…and the refusal names the shape and the fix" "$OUT" "needs a block scalar"

echo ""
echo "== frontmatter: a comment is never a value =="
# `sent: false  # not yet` used to come back as the string "false" — every caller
# reads a non-empty `sent` as SENT, so an unsent letter left the unsent list.

mkdir -p "$FX/gaps/alpha/comms"
cat > "$FX/gaps/alpha/comms/2026-09-20-cmt-out.md" <<'EOF'
---
sent: false   # not yet
attachments: [plan.pdf]
---

# a letter whose attachment was never listed in the body
EOF
OUT=$(cd "$FX" && COMMS_TODAY="$TODAY" python3 "$LINT" --project-root "$FX" "$FX/gaps/alpha/comms/2026-09-20-cmt-out.md" 2>&1); rc=$?
expect_exit "RED: 'sent: false  # comment' is NOT sent — the letter is checked ⇒ exit 1" 1 "$rc"
expect_says "…and its real defect is reported" "$OUT" "no \`## 📎"

mk_meeting "$FUTURE-cmt" "type: meeting
date: $FUTURE
tracks: [gaps/alpha]   # the one track
series: null           # not a series meeting" agenda.md
run_lint "$FX/meetings/$FUTURE-cmt/agenda.md"; rc=$?
expect_exit "RED: a flow list and a null followed by comments are read as such ⇒ exit 0" 0 "$rc"

echo ""
echo "== skipped is said, not implied =="
# Field case, 2026-09-23: a letter outside the contract gave empty output, and
# 88 files with a broken goal read as having passed.

run_skip() { OUT=$(cd "$FX" && COMMS_TODAY="$TODAY" python3 "$LINT" --project-root "$FX" "$@" 2>&1); return $?; }
printf '# notes\n' > "$FX/gaps/alpha/notes.md"
run_skip "$FX/gaps/alpha/notes.md"; rc=$?
expect_says "RED: a file outside the contract, named explicitly ⇒ 'skipped'" "$OUT" "skipped (not under the meetings contract"
expect_exit "…with exit 0 — skipping is not a failure" 0 "$rc"

printf -- '---\ndraft: true\n---\n\n# a letter that attaches nothing\n' > "$FX/gaps/alpha/comms/2026-09-20-plain-out.md"
run_skip "$FX/gaps/alpha/comms/2026-09-20-plain-out.md"
expect_says "RED: a letter with nothing to check ⇒ 'skipped', not 'ok'" "$OUT" "skipped (a letter that attaches nothing"
expect_not_says "…and never 'ok'" "$OUT" ": ok"

printf -- '---\nsent: 2026-09-20\n---\n\n# gone\n' > "$FX/gaps/alpha/comms/2026-09-20-gone-out.md"
run_skip "$FX/gaps/alpha/comms/2026-09-20-gone-out.md"
expect_says "a sent letter ⇒ 'skipped (… already sent …)'" "$OUT" "already sent"

run_skip "$FX/meetings/$FUTURE-bs/agenda.md"
expect_says "GREEN: a file that WAS checked still says ok" "$OUT" "agenda.md: ok"

OUT=$(cd "$FX" && COMMS_TODAY="$TODAY" python3 "$LINT" --quiet --project-root "$FX" "$FX/gaps/alpha/notes.md" 2>&1)
expect_silent "GREEN: under --quiet (the hook) a skip prints nothing" "$OUT"

echo ""
echo "== counterparts under people-profiles =="
mkdir -p "$FX/people"; printf '# known\n' > "$FX/people/known-person.md"
printf -- '---\ntype: meeting-series\ncounterparts: [known-person, nobody-yet]\n---\n\n# s\n' > "$FX/meetings/cpseries.md"
printf '{\n  "comms": {\n    "meeting-rules": {"people-profiles": true}\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
run_skip "$FX/meetings/cpseries.md"; rc=$?
expect_says "RED: a counterpart with no profile is named" "$OUT" "\`counterparts\`: no profile people/nobody-yet.md"
expect_not_says "…the one with a profile is not" "$OUT" "known-person.md"
expect_exit "…as a warning — the verdict of the tool it replaced ⇒ exit 0" 0 "$rc"
rm -f "$FX/.claude/vdm-plugins.json"
run_skip "$FX/meetings/cpseries.md"
expect_not_says "GREEN: without the rule, nothing about profiles" "$OUT" "no profile"

echo ""
echo "== session start names what is behind =="
OUT=$(cd "$FX" && CLAUDE_PROJECT_DIR="$FX" COMMS_TODAY="$TODAY" bash "$INDEXCHECK" </dev/null 2>&1)
expect_says "RED: the signal lists a stale path, not only a count" "$OUT" "        update "

echo ""
echo "== an ordinary session with a live HQ session of the project hears neither signal (hq-session-quiet, DL #2) =="
# A python sleeper: macOS hides a platform binary's environment (`sleep`). This
# suite's HOME is the real one, so the session files live in a directory of their own.
HQCFG="$TMP/hqcfg"; mkdir -p "$HQCFG/sessions"
HQSOCKS="$(mktemp -d /tmp/hqsock.XXXXXX)"
env VDX_HQ=1 python3 -c 'import time; time.sleep(1800)' & HQ_PID=$!; disown "$HQ_PID" 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  { [ -r "/proc/$HQ_PID/environ" ] || ps -wwE -p "$HQ_PID" -o command= 2>/dev/null | grep -q 'VDX_HQ=1'; } && break
  python3 -c 'import time; time.sleep(0.2)'
done
python3 -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$HQSOCKS/hq.sock"
hq_session() {  # hq_session <file> <cwd> — the live HQ session, as the harness writes it
  jq -n --argjson pid "$HQ_PID" --arg cwd "$2" --arg sock "$HQSOCKS/hq.sock" \
    '{pid:$pid, sessionId:"sid-hq", cwd:$cwd, messagingSocketPath:$sock}' > "$HQCFG/sessions/$1"
}
index_check() { ( cd "$FX" && CLAUDE_CONFIG_DIR="$HQCFG" CLAUDE_PROJECT_DIR="$FX" COMMS_TODAY="$TODAY" bash "$INDEXCHECK" </dev/null 2>&1 ); }
PX="$TMP/hqpending"; mkdir -p "$PX/.claude"; PX="$(cd "$PX" && pwd -P)"; git -C "$PX" init -q
printf '{"comms": {"pending-paths": ["open.md"]}}\n' > "$PX/.claude/vdm-plugins.json"
printf -- '- [ ] Петров — прислать акт (due: %s)\n' "$PAST" > "$PX/open.md"
pending_check() { ( cd "$PX" && CLAUDE_CONFIG_DIR="$HQCFG" CLAUDE_PROJECT_DIR="$PX" COMMS_TODAY="$TODAY" bash "$P/scripts/comms-pending-check.sh" </dev/null 2>&1 ); }
expect_says "without an HQ session: what is behind" "$(index_check)" "generated artefact(s) are behind"
expect_says "…and what is overdue" "$(pending_check)" "[comms] pending:"
OUT=$(export VDX_FOCUSED=1; pending_check); expect_says "RED: a focused session without one hears it: it may be the only reader (DL #6)" "$OUT" "[comms] pending:"
hq_session fx.json "$FX"; hq_session px.json "$PX"
expect_silent "RED: with one, nothing about what is behind" "$(index_check)"
expect_silent "RED: …nothing about what is overdue" "$(pending_check)"
OUT=$(export VDX_HQ=1; index_check); expect_says "RED: the HQ session hears what is behind" "$OUT" "generated artefact(s) are behind"
OUT=$(export VDX_HQ=1; pending_check); expect_says "RED: …and what is overdue" "$OUT" "[comms] pending:"
OUT=$(export VDX_INTERCOM=1; pending_check); expect_says "an intercom session, as before" "$OUT" "[comms] pending:"
OUT=$(export VDX_FOCUSED=1; pending_check); expect_silent "RED: a focused session with one does not (DL #6)" "$OUT"
OUT=$(export VDX_FOCUSED=1; index_check); expect_silent "RED: …nor what is behind" "$OUT"
kill "$HQ_PID" 2>/dev/null
for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$HQ_PID" 2>/dev/null || break; python3 -c 'import time; time.sleep(0.2)'; done
expect_says "RED: closed, the ordinary session hears it again" "$(pending_check)" "[comms] pending:"
rm -rf "$HQSOCKS"

echo ""
echo "== comms.generate: an artefact the project writes itself is not ours to call stale =="
# Field case, hq 2026-09-25: its own linter writes meetings/INDEX.md and the
# series blocks, and every session start said "79 artefacts behind — rebuild",
# a rebuild that would cut their table to this plugin's format. The fixture's
# registry and series tables are hand-written, so without the key they ARE
# behind — the control below proves it, or the silence after it proves nothing.
GX="$TMP/gx"; mkdir -p "$GX/.claude" "$GX/meetings/2026-09-01-sync" "$GX/tracks/alpha/comms"
GX=$(cd "$GX" && pwd -P); ( cd "$GX" && git init -q . ) >/dev/null 2>&1
printf -- '---\ntype: meeting\ndate: 2026-09-01\nseries: sync\ntracks:\n  - tracks/alpha\n---\n\n# Sync\n' \
  > "$GX/meetings/2026-09-01-sync/index.md"
printf '# Registry\n\n<!-- registry:start -->\n| ours | seven | columns |\n<!-- registry:end -->\n' > "$GX/meetings/INDEX.md"
printf -- '---\ntype: meeting-series\n---\n\n# sync\n\n<!-- meetings:start -->\n| ours |\n<!-- meetings:end -->\n' > "$GX/meetings/sync.md"
cp "$GX/meetings/INDEX.md" "$TMP/gx-index.orig"; cp "$GX/meetings/sync.md" "$TMP/gx-sync.orig"
gx_cfg() { printf '{"comms": {"series": ["sync"]%s}}\n' "$1" > "$GX/.claude/vdm-plugins.json"; }
gx_check() { OUT=$(cd "$GX" && python3 "$INDEX" --check --project-root "$GX" 2>&1); }

gx_cfg ""
gx_check; rc=$?
expect_says "CONTROL: without the key the hand-written registry is behind" "$OUT" "update meetings/INDEX.md"
expect_says "CONTROL: …and so is the series table" "$OUT" "update meetings/sync.md"

gx_cfg ', "generate": ["pointers"]'
gx_check; rc=$?
expect_not_says "RED: a registry the project writes is not proposed" "$OUT" "meetings/INDEX.md"
expect_not_says "RED: nor are its series tables" "$OUT" "meetings/sync.md"
expect_says "GREEN: the artefact still named ours is checked" "$OUT" "tracks/alpha/comms/2026-09-01-sync-meeting.md"
OUT=$(cd "$GX" && python3 "$INDEX" --write --project-root "$GX" 2>&1)
cmp -s "$GX/meetings/INDEX.md" "$TMP/gx-index.orig" && ok "RED: --write leaves the project's registry byte for byte" \
  || bad "RED: --write leaves the project's registry byte for byte"
cmp -s "$GX/meetings/sync.md" "$TMP/gx-sync.orig" && ok "RED: …and its series file" \
  || bad "RED: …and its series file"
rm -f "$GX/meetings/INDEX.md"
gx_check
expect_silent "RED: no INDEX.md is no note when the registry is not ours (the pointer is in sync)" "$OUT"

gx_cfg ', "generate": []'
rm -f "$GX/tracks/alpha/comms/2026-09-01-sync-meeting.md"
gx_check; rc=$?
expect_exit "RED: nothing named ours ⇒ nothing behind, exit 0" 0 "$rc"
OUT=$(cd "$GX" && CLAUDE_PROJECT_DIR="$GX" bash "$INDEXCHECK" </dev/null 2>&1)
expect_silent "RED: …and session start says nothing" "$OUT"

gx_cfg ', "generate": ["registry", "indexes"]'
gx_check
expect_says "RED: an unknown artefact name is reported, not dropped" "$OUT" "\`indexes\`"

echo ""
echo "== a dated promise in a meeting record fires nowhere — when the summary is on =="
# Field case, command-center 2026-09-23: `- [ ] ⏰ **Пересмотр 17.09**` in a
# meeting record's «Our actions»; the summary reads tracks, nobody read the
# record, the promise to a lawyer surfaced by accident the evening before.

mk_meeting "$PAST-legal" "type: meeting
date: $PAST
series: legal
tracks: [gaps/alpha]" index.md
cat >> "$FX/meetings/$PAST-legal/index.md" <<'EOF'

## Наши действия

- [ ] ⏰ **Пересмотр 17.09**: созвон должен состояться в течение недели
- [x] ⏰ 2026-09-02 закрыто и оставлено в файле
- [ ] ~~⏰ 2026-09-03 снято~~
- обычный пункт без даты
EOF
run_lint "$FX/meetings/$PAST-legal/index.md"; rc=$?
expect_exit "GREEN: without the pending summary the record is left alone" 0 "$rc"

printf '{\n  "comms": {\n    "pending-paths": ["gaps/*/index.md"]\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
run_skip "$FX/meetings/$PAST-legal/index.md"; rc=$?
expect_exit "RED: summary on, record not read by it ⇒ exit 1" 1 "$rc"
expect_says "…names the line" "$OUT" "line 14: a dated promise in a meeting record"
expect_says "…and where it belongs: this meeting's track" "$OUT" "Move it to gaps/alpha/index.md"
n=$(printf '%s' "$OUT" | grep -c "dated promise")
expect_exit "…only the open one — closed, struck and undated lines are not promises" 1 "$n"

printf '{\n  "comms": {\n    "pending-paths": ["gaps/*/index.md", "meetings/*/index.md"]\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
run_skip "$FX/meetings/$PAST-legal/index.md"; rc=$?
expect_exit "GREEN: records added to pending-paths ⇒ the rule steps aside" 0 "$rc"

printf '{\n  "comms": {\n    "pending-paths": ["gaps/*/index.md"]\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
sed -i.bak 's/^series: legal$/series: legal\nmigrated_from: old-notes/' "$FX/meetings/$PAST-legal/index.md" && rm -f "$FX/meetings/$PAST-legal/index.md.bak"
run_skip "$FX/meetings/$PAST-legal/index.md"; rc=$?
expect_exit "an imported record (migrated_from) is warned, not failed" 0 "$rc"
expect_says "…but the promise is still named" "$OUT" "dated promise"
rm -f "$FX/.claude/vdm-plugins.json"

echo ""
echo "== promises made at a meeting: the record lists them, each linked to its track item =="
# Crystal `meetings-promise-section`. Field case (command-center, 2026-12-02):
# of ten promises left hanging, three had no line in any track — the record
# was written and the promise stayed in its text; a promise with no date was
# seen by nothing. Off until the project names its section.
mkdir -p "$FX/gaps/beta" "$FX/notes"
printf -- '# beta\n\n- [ ] **Мы** пришлём список ^p1\n- [x] **Мы** отправили ^p2\n- просто строка ^p3\n' \
  > "$FX/gaps/beta/index.md"
printf -- '- [ ] вне сводки ^p4\n' > "$FX/notes/side.md"
pr_cfg() { # pr_cfg [<since>] [<extra keys of the rule>]
  printf '{"comms": {"pending-paths": ["gaps/*/index.md"], "meeting-rules": {"promises": {"heading": "Обещания", "since": "%s"%s}}}}\n' \
    "${1:-$PAST}" "${2-, \"none\": \"Обещаний нет\"}" > "$FX/.claude/vdm-plugins.json"
}
pr_rec() { # pr_rec <date> <extra frontmatter lines> <body>
  mkdir -p "$FX/meetings/$1-pr"
  printf -- '---\ntype: meeting\ndate: %s\ntracks: [gaps/beta]\n%s---\n\n# Встреча\n\n%s\n' "$1" "$2" "$3" \
    > "$FX/meetings/$1-pr/index.md"
  PR="$FX/meetings/$1-pr/index.md"
}
PR_SEC=$'## Тема 1. x\n\nтекст\n\n## Обещания\n\n<!-- шаблон:\nв две строки -->\n'

pr_rec "$PAST" $'transcript: transcript.txt\n' "$PR_SEC"
run_skip "$PR"; rc=$?
expect_says "GREEN: the rule not named — an empty section is nobody's business" "$OUT" "index.md: ok"

pr_cfg
pr_rec "$PAST" $'transcript: transcript.txt\n' $'## Тема 1. x\n\nтекст'
run_skip "$PR"; rc=$?
expect_says "RED: a record with a transcript and no section ⇒ named" "$OUT" "no «Обещания» section"
expect_exit "…as a warning: the run still passes" 0 "$rc"
pr_rec "$PAST" "" $'## Тема 1. x\n\nтекст'
touch "$FX/meetings/$PAST-pr/transcript-raw.txt"
run_skip "$PR"
expect_says "RED: a transcript FILE beside the record counts the same as the key" "$OUT" "no «Обещания» section"
rm -f "$FX/meetings/$PAST-pr/transcript-raw.txt"
run_skip "$PR"
expect_says "GREEN: no transcript ⇒ the section is not asked for" "$OUT" "index.md: ok"
pr_rec 2026-08-20 $'transcript: transcript.txt\n' $'## Тема 1. x\n\nтекст'
run_skip "$PR"
expect_says "GREEN: a record held before \`since\` is not looked at" "$OUT" "index.md: ok"

pr_rec "$PAST" $'transcript: transcript.txt\n' "$PR_SEC"
run_skip "$PR"
expect_says "RED: a section holding only the template's comment is empty" "$OUT" "section is empty"
pr_rec "$PAST" $'transcript: transcript.txt\n' "$PR_SEC"$'\nОбещаний нет.'
run_skip "$PR"
expect_says "GREEN: «Обещаний нет.» is a legal value" "$OUT" "index.md: ok"
pr_rec "$PAST" $'transcript: transcript.txt\n' "$PR_SEC"$'\n- обещаний нет'
run_skip "$PR"
expect_says "GREEN: …as a list line too, case-blind" "$OUT" "index.md: ok"

pr_rec "$PAST" $'transcript: transcript.txt\n' "$PR_SEC"$'
- Владелец: «пришлём список» 12:30 → [[../../gaps/beta/index#^p1]]
  продолжение пункта выше
- Владелец: «отправили» → [[../../gaps/beta/index#^p2|сделано]]
- Владелец: «то же ссылкой markdown» → [список](../../gaps/beta/index.md#^p1)
- Владелец: «имя без пути» → [[index#^p1]]
- Владелец: «путь от корня проекта» → [[gaps/beta/index#^p2]]

## Наши действия

- текст без ссылки здесь не проверяется'
run_skip "$PR"
expect_says "GREEN: open and closed items, wiki, alias, markdown and a bare name all lead to an item" \
  "$OUT" "index.md: ok"

pr_rec "$PAST" $'transcript: transcript.txt\n' "$PR_SEC"$'
- Владелец: «без ссылки» 14:00
- Владелец: «не чекбокс» → [[../../gaps/beta/index#^p3]]
- Владелец: «нет id» → [[../../gaps/beta/index#^zz]]
- Владелец: «вне сводки» → [[../../notes/side#^p4]]
- Владелец: «в самом протоколе» → [[#^p9]]
Владелец обещал прозой'
run_skip "$PR"; rc=$?
expect_says "RED: a promise with no link" "$OUT" "line 19: a promise with no link to its track item"
expect_says "RED: a link to a line that is not a checkbox" "$OUT" "^p3 in gaps/beta/index.md is not a checkbox item"
expect_says "RED: a link to an id that is not there, named by the resolved path" "$OUT" \
  "^zz is not found in gaps/beta/index.md"
expect_says "RED: an item the pending summary does not read fires nowhere" "$OUT" \
  "notes/side.md is not read by the pending summary"
expect_says "RED: a link into the record itself is not a track" "$OUT" "^p9 points into this record"
expect_says "RED: a promise written as prose is named" "$OUT" "line 24: text in «Обещания» that is neither"
expect_exit "…all warnings: the run passes" 0 "$rc"

sed -i.bak 's/^tracks: \[gaps\/beta\]$/tracks: [gaps\/beta]\nmigrated_from: old-notes/' "$PR" && rm -f "$PR.bak"
run_skip "$PR"
expect_says "GREEN: an imported record (migrated_from) is left alone" "$OUT" "index.md: ok"

pr_cfg "$PAST" ""
pr_rec "$PAST" $'transcript: transcript.txt\n' "$PR_SEC"$'\nNo promises were made.'
run_skip "$PR"
expect_says "GREEN: without \`none\` the phrase is «No promises»" "$OUT" "index.md: ok"
pr_cfg "3 декабря"
run_skip "$PR"
expect_says "RED: a \`since\` that is not a date is named, not taken for «always»" "$OUT" \
  "promises.since is '3 декабря', not a date"
rm -rf "$FX/meetings/$PAST-pr" "$FX/meetings/2026-08-20-pr" "$FX/gaps/beta" "$FX/notes"
rm -f "$FX/.claude/vdm-plugins.json"

echo ""
echo "== questions a meeting left for the owner: checkboxes in «Unclear» =="
# Crystal `meetings-parse-section` (the parse-practice survey, 2026-10): a doubtful
# place is marked where it stands, and its question goes into one block of the
# record; the session-start summary lists the open checkboxes there and nothing
# else, so a plain list line is a question nobody is shown again. In one field
# repository the block was a plain list in 24 records.
un_cfg() { printf '{"comms": {"meeting-rules": {"unclear": {"heading": "Неясное", "since": "%s"}}}}\n' "$1" > "$FX/.claude/vdm-plugins.json"; }
mkdir -p "$FX/gaps/beta"   # the record's track
UN_SEC=$'## Тема 1. x\n\nтекст ❓\n\n## Неясное\n\n'
pr_rec "$PAST" "" "$UN_SEC"$'- Кто проверит прод после выкатки.\n- [ ] Чьё «тоже» в 00:05.\n'
run_skip "$PR"
expect_says "GREEN: the rule not named — a plain list is nobody's business" "$OUT" "index.md: ok"
un_cfg "$PAST"
run_skip "$PR"; rc=$?
expect_exit "RED: a question that is not a checkbox is a warning, not a failure ⇒ exit 0" 0 "$rc"
expect_says "…and the line is named" "$OUT" "line 15: a question in «Неясное» that is not a checkbox"
expect_not_says "…the checkbox beside it is not" "$OUT" "line 16"
pr_rec "$PAST" "" "$UN_SEC"$'- [ ] Кто проверит прод.\n- [x] Чьё «тоже» — их, ответил владелец.\n\nКонтекст строкой, не вопрос.\n'
run_skip "$PR"
expect_says "GREEN: checkboxes, open or answered, and a plain sentence ⇒ ok" "$OUT" "index.md: ok"
un_cfg "2099-01-01"
pr_rec "$PAST" "" "$UN_SEC"$'- Кто проверит прод.\n'
run_skip "$PR"
expect_says "GREEN: a record held before \`since\` is not looked at" "$OUT" "index.md: ok"
un_cfg "вчера"
run_skip "$PR"
expect_says "RED: a \`since\` that is not a date is named" "$OUT" "unclear.since is 'вчера', not a date"
rm -rf "$FX/meetings/$PAST-pr" "$FX/gaps/beta"
rm -f "$FX/.claude/vdm-plugins.json"

echo ""
echo "== the agenda's stage: prepared: skeleton | draft | approved =="
# Crystal `meetings-agenda-stage`, DL #5: the field the field sample grew; the
# pending summary compares it with the ladder, so a value outside the three
# compares with nothing.
mk_meeting "$FUTURE-stage" "type: meeting
date: $FUTURE
prepared: almost" agenda.md
run_skip "$FX/meetings/$FUTURE-stage/agenda.md"; rc=$?
expect_exit "RED: a stage outside the three ⇒ exit 1" 1 "$rc"
expect_says "…and names the three" "$OUT" "\`prepared: almost\` is not a stage — skeleton, draft or approved"
mk_meeting "$FUTURE-stage" "type: meeting
date: $FUTURE
prepared: draft   # gathered on Monday, not approved" agenda.md
run_skip "$FX/meetings/$FUTURE-stage/agenda.md"; rc=$?
expect_exit "GREEN: a stage with the comment the field writes beside it" 0 "$rc"
mk_meeting "$FUTURE-stage" "type: meeting
date: $FUTURE" agenda.md
run_skip "$FX/meetings/$FUTURE-stage/agenda.md"
expect_says "GREEN: no stage at all — nothing is asked" "$OUT" "agenda.md: ok"
mk_meeting "$FUTURE-stage" "type: meeting
date: $FUTURE
prepared: almost" prep.md
run_skip "$FX/meetings/$FUTURE-stage/prep.md"
expect_says "GREEN: the field is the agenda's — another role file's is not read" "$OUT" "prep.md: ok"
rm -rf "$FX/meetings/$FUTURE-stage"

echo ""
echo "== a topic of the agenda says where it comes from: meeting-rules.topic-lines =="
# Crystal `agenda-topic-backstory`: an owner went through a call by an agenda that
# kept the contract and could not say where a topic came from or what it asked.
TLF="$FX/meetings/$FUTURE-tl/agenda.md"
tl_cfg() { printf '{"comms": {"meeting-rules": {"topic-lines": %s}}}\n' "$1" > "$FX/.claude/vdm-plugins.json"; }
tl_ag() { # tl_ag <extra frontmatter lines> <body> [<dir date>] [<leaf>]
  TLF="$FX/meetings/${3:-$FUTURE}-tl/${4:-agenda.md}"; mkdir -p "$(dirname "$TLF")"
  printf -- '---\ntype: meeting\ndate: %s\n%s---\n\n# Sync\n\n%s\n' "${3:-$FUTURE}" "$1" "$2" > "$TLF"
}
TL_ON='{"lines": ["**Откуда.**", "**Нужно от"], "since": "2026-11-01"}'
TL_BARE=$'## Тема 1. Пароли\n\n> Трек: x\n\nСказать: пора менять.\n'
TL_GOOD=$'## Тема 1. Пароли\n\n> Трек: x\n\n**Откуда.** В ноябре продажи просили общий доступ.\n\n**Нужно от Петрова.** Назвать дату.\n'
rm -f "$FX/.claude/vdm-plugins.json"
tl_ag "" "$TL_BARE"; run_skip "$TLF"
expect_says "GREEN: the rule not named — nothing is asked" "$OUT" "agenda.md: ok"
tl_cfg "$TL_ON"
run_skip "$TLF"; rc=$?
expect_exit "RED: a topic without the lines fails" 1 "$rc"
expect_says "…one finding for the topic names both lines" "$OUT" "«## Тема 1. Пароли» has no line with text of its own: «**Откуда.**», «**Нужно от» —"
tl_ag "" "$TL_GOOD"; run_skip "$TLF"; rc=$?
expect_exit "GREEN: both lines with text" 0 "$rc"
expect_says "…the file was looked at" "$OUT" "agenda.md: ok"
tl_ag "" "$TL_GOOD"$'\n## Тема 2. Доступы\n\n**Откуда.** Письмо от 01.11.\n\n### Подробнее\n\n**Нужно от Петрова.** Ответ.\n\n## Тема 3. Сроки\n\n**Откуда.** Просьба команды.\n\n## Не поднимаю\n\n**Нужно от Петрова.** Ничего.\n'
run_skip "$TLF"
expect_says "RED: each topic answers for itself — a line after the next heading is not its own" "$OUT" "«## Тема 3. Сроки» has no line with text of its own: «**Нужно от» —"
expect_not_says "…a neighbour that has both is not named" "$OUT" "Тема 1."
expect_not_says "…a line under a subheading is the topic's" "$OUT" "Тема 2."
tl_ph() { # tl_ph <desc> <the ask line, as written>
  tl_ag "" $'## Тема 1. Пароли\n\n**Откуда.** Письмо.\n\n'"$2"$'\n'; run_skip "$TLF"
  expect_says "RED: $1 is not a line" "$OUT" "of its own: «**Нужно от» —"
}
tl_ph "a placeholder text" "**Нужно от Петрова.** <одно действие>"
tl_ph "a placeholder in the label" "**Нужно от <имя>.** Назвать дату."
tl_ph "a label with nothing after it" "**Нужно от Петрова.**"
tl_ph "a line inside a comment" $'<!--\n**Нужно от Петрова.** Назвать дату.\n-->'
tl_ag "" $'## Тема 1. Пароли\n\n**Откуда.**\n**Нужно от Петрова.** Назвать дату.\n'; run_skip "$TLF"
expect_says "RED: an empty label does not borrow the next one's text" "$OUT" "of its own: «**Откуда.**» —"
tl_cfg '{"lines": ["**Откуда**"]}'
tl_ag "" $'## Тема 1. Пароли\n\n**Откуда**: <кто и когда>\n'; run_skip "$TLF"
expect_says "RED: a colon after the label is not text either" "$OUT" "of its own: «**Откуда**» —"
tl_cfg "$TL_ON"
tl_ph "a line inside a fence" $'```\n**Нужно от Петрова.** Назвать дату.\n```'
tl_ag "" $'## Тема 1. Пароли\n\n**Откуда.**\nПисьмо от 01.11.\n\n**Нужно от Петрова.** <https://example.com/form> — заполнить.\n'
run_skip "$TLF"; rc=$?
expect_exit "GREEN: the text wrapped under its label, and an address in brackets, are text" 0 "$rc"
tl_ag $'prepared: skeleton\n' "$TL_BARE"; run_skip "$TLF"; rc=$?
expect_exit "RED: a skeleton is warned, not failed" 0 "$rc"
expect_says "…the warning is there" "$OUT" "of its own: «**Откуда.**», «**Нужно от» —"
tl_ag $'prepared: draft\n' "$TL_BARE"; run_skip "$TLF"; rc=$?
expect_exit "RED: …a draft is failed" 1 "$rc"
tl_ag $'topics:\n  - name: "Пароли"\n    tail: true\n' $'Пароли: сменить.\n'; run_skip "$TLF"
expect_says "RED: topics declared and no topic section to read — said, not passed" "$OUT" "no «## Topic N. <name>» section"
printf '{"comms": {"topic-sections": true, "meeting-rules": {"topic-lines": %s}}}\n' "$TL_ON" > "$FX/.claude/vdm-plugins.json"
run_skip "$TLF"
expect_says "GREEN: with topic-sections on, that rule says it" "$OUT" "topic section(s) but frontmatter declares"
expect_not_says "…and it is said once" "$OUT" "no «## Topic N. <name>» section"
tl_cfg '{"lines": ["**Откуда.**"], "since": "2026-12-02"}'
tl_ag "" "$TL_BARE"; run_skip "$TLF"
expect_says "GREEN: a meeting before \`since\` is not looked at" "$OUT" "agenda.md: ok"
tl_cfg "{\"lines\": [\"**Откуда.**\"], \"since\": \"$FUTURE\"}"; run_skip "$TLF"; rc=$?
expect_exit "RED: …one on the day itself is" 1 "$rc"
tl_cfg '{"lines": ["**Откуда.**"]}'
tl_ag "" "$TL_BARE"; run_skip "$TLF"; rc=$?
expect_exit "RED: no \`since\` — every meeting ahead" 1 "$rc"
tl_ag $'cancelled: 2026-09-01 — ill\n' "$TL_BARE"; run_skip "$TLF"; rc=$?
expect_exit "GREEN: a cancelled meeting owes no lines" 0 "$rc"
tl_ag $'migrated_from: old.md\n' "$TL_BARE"; run_skip "$TLF"; rc=$?
expect_exit "GREEN: nor does an imported file" 0 "$rc"
tl_ag "" "$TL_BARE" "$FUTURE" questions.md; run_skip "$TLF"; rc=$?
expect_exit "GREEN: nor questions.md — the owner does not go" 0 "$rc"
tl_ag "" "$TL_BARE" "$PAST"; printf -- '---\ntype: meeting\ndate: %s\n---\n\n# Sync\n' "$PAST" > "$FX/meetings/$PAST-tl/index.md"
run_skip "$TLF"; rc=$?
expect_exit "GREEN: a meeting already held is not refitted" 0 "$rc"
tl_ag "" "$TL_BARE"
for bad in '["**Откуда.**"]' '{"lines": []}' '{"lines": ["**Откуда.**"], "since": "вчера"}'; do
  tl_cfg "$bad"; run_skip "$TLF"; rc=$?
  expect_exit "a value it cannot read ($bad) fails nothing" 0 "$rc"
  expect_says "RED: …and says the rule is not applied" "$OUT" "comms.meeting-rules.topic-lines"
done
expect_says "--print-contract names the rule" "$(python3 "$LINT" --print-contract --project-root "$FX" 2>&1)" "topic-lines {lines, since}"
# The templates: started from either, an agenda is asked for the lines; filled, it passes.
tl_cfg '{"lines": ["**Where from.**", "**What we need from"]}'
for leaf in agenda questions; do
  TLF="$FX/meetings/$FUTURE-tl/agenda.md"
  sed -e "s/^date: .*/date: $FUTURE/" -e "s/^prepared: skeleton/prepared: draft/" "$P/templates/meeting/$leaf.md" > "$TLF"
  run_skip "$TLF"
  expect_says "RED: the $leaf template as copied — its placeholders are not text" "$OUT" "of its own: «**Where from.**», «**What we need from» —"
  sed -e 's/^\*\*Where from\.\*\* .*/**Where from.** Sales asked in November./' -e 's/^\*\*What we need from .*/**What we need from John Doe.** Name the date./' "$TLF" > "$TLF.x" && mv "$TLF.x" "$TLF"
  run_skip "$TLF"
  expect_not_says "GREEN: the $leaf template with both filled" "x $OUT" "of its own"
done
rm -rf "$FX/meetings/$FUTURE-tl" "$FX/meetings/$PAST-tl"
rm -f "$FX/.claude/vdm-plugins.json"

echo ""
echo "== the crystal that prepared a meeting is closed after it =="
# Crystal `meeting-prep-crystal-after-held`: one stood open six weeks after its
# meeting with twenty overdue items, and the protocol said nothing about it.
MSK="$(tr '\n' ' ' < "$P/skills/meetings/SKILL.md" | tr -s ' ')"
expect_says "RED: the parse ends by closing it" "$MSK" "8. **The crystal that prepared the meeting is closed**"
expect_says "RED: a cancelled meeting's is closed the same way" "$MSK" "is closed as after a held one (step 8 of *Parsing a meeting*)"
expect_says "RED: a moved meeting's goes on" "$MSK" "goes on, its dates counted from the new day"
for leaf in agenda questions; do
  expect_says "RED: the $leaf template's list after the meeting names it" "$(sed -n '/^## After the meeting/,$p' "$P/templates/meeting/$leaf.md")" "- [ ] The crystal that prepared this meeting"
done

echo ""
echo ""
echo "== a meeting that did not take place: cancelled: <date> — <why> =="
# Crystal `meetings-cancelled-not-held`: the linter asked every past meeting for
# its record, and there was no way to say there was nothing to record.
CC="$TMP/cancelled"; mkdir -p "$CC/.claude" "$CC/meetings" "$CC/gaps/alpha"
( cd "$CC" && git init -q . ) >/dev/null 2>&1
cat > "$CC/.claude/vdm-plugins.json" <<'JSON'
{ "comms": { "series": ["sync"], "meeting-rules": { "promises": { "heading": "Promises" } } } }
JSON
ccm() { # ccm <dir> <leaf> <frontmatter lines> [<body>]
  mkdir -p "$CC/meetings/$1"
  printf -- '---\ntype: meeting\ndate: %s\n%s---\n\n# The %s\n%s\n' "${1:0:10}" "$3" "${1:11}" "${4:-}" > "$CC/meetings/$1/$2.md"
}
ccl() { OUT=$(cd "$CC" && COMMS_TODAY="$TODAY" python3 "$LINT" --quiet --project-root "$CC" "$CC/meetings/$1" 2>&1); rc=$?; }
ccm "$PAST-off" agenda $'cancelled: 2026-09-01 — the lawyer is ill\n'
ccm "$PAST-off" pitch ''
ccl "$PAST-off/agenda.md"; expect_silent "RED: a cancelled past meeting owes no index.md" "$OUT"
ccl "$PAST-off/pitch.md";  expect_silent "RED: …asked of any file of it" "$OUT"
ccm "$PAST-plain" agenda ''
ccl "$PAST-plain/agenda.md"
expect_exit "CONTROL: without the mark it does" 1 "$rc"
expect_says "RED: …and the finding names the way to say so" "$OUT" "cancelled: <YYYY-MM-DD> — <why>"
ccbad() { # ccbad <desc> <line> <said>
  ccm "$PAST-bad" agenda "$2"$'\n'; ccl "$PAST-bad/agenda.md"
  expect_says "RED: $1" "$OUT" "$3"
  expect_says "RED: …and the record is still owed" "$OUT" "index.md does not exist"
}
ccbad "an empty value" "cancelled:" "holds no date"
ccbad "true" "cancelled: true" "holds no date"
ccbad "a reason with no date" "cancelled: the lawyer is ill" "holds no date"
ccbad "an impossible date" "cancelled: 2026-02-30 — ill" "holds no date"
ccbad "a date with no reason" "cancelled: 2026-09-01 —" "does not say why"
ccbad "a comment is no reason" "cancelled: 2026-09-01   # why" "does not say why"
ccbad "the new day of a moved meeting in place of the day it was called off" "cancelled: 2026-10-05 — moved" "ahead of today"
ccbad "the other spelling" "canceled: 2026-09-01 — ill" "is read by nothing"
ccm "$PAST-rec" index $'cancelled: 2026-09-02 — nobody came\n' $'\n## Promises\n'
ccl "$PAST-rec/index.md"; expect_silent "RED: a cancelled meeting's record owes no promises" "$OUT"
ccm "$PAST-rec" index '' $'\n## Promises\n'
ccl "$PAST-rec/index.md"; expect_says "CONTROL: an empty section of a held one is named" "$OUT" "section is empty"
ccm "$PAST-rec" index $'cancelled: 2026-09-02 — nobody came\n' $'\n## Promises\n\n- John: «I will send it»\n'
ccl "$PAST-rec/index.md"; expect_says "GREEN: a promise written there is checked as any other" "$OUT" "no link to its track item"
printf 'Speaker 1: …\n' > "$CC/meetings/$PAST-off/transcript.txt"
ccl "$PAST-off/agenda.md"
expect_says "RED: cancelled, and a transcript beside it — one of the two is wrong" "$OUT" "has a transcript"
rm -f "$CC/meetings/$PAST-off/transcript.txt"; rm -rf "$CC/meetings/$PAST-bad"
for leaf in agenda prep index; do
  mkdir -p "$CC/meetings/$PAST-tpl"
  sed -e "s/^date: .*/date: $PAST/" -e "s/^# cancelled: YYYY-MM-DD — why/cancelled: $PAST — ill/" "$P/templates/meeting/$leaf.md" > "$CC/meetings/$PAST-tpl/$leaf.md"
  ccl "$PAST-tpl/$leaf.md"
  expect_not_says "the $leaf template's commented line, uncommented, is a cancellation" "x $OUT" "cancelled"
  grep -q "^cancelled: $PAST" "$CC/meetings/$PAST-tpl/$leaf.md" && ok "…and it is there to uncomment" || bad "…and it is there to uncomment"
done
rm -rf "$CC/meetings/$PAST-tpl"
OUT=$(python3 "$LINT" --print-contract --project-root "$CC" 2>&1)
expect_says "--print-contract names the key" "$OUT" "cancelled: <YYYY-MM-DD> — <why>"

ccm "$PAST-off" agenda $'cancelled: 2026-09-01 — the lawyer is ill\nseries: sync\ntracks: [gaps/alpha]\n'
ccm "$PAST-plain" agenda $'series: sync\ntracks: [gaps/alpha]\n'
printf '<!-- registry:start -->\n<!-- registry:end -->\n' > "$CC/meetings/INDEX.md"
printf -- '---\ntype: meeting-series\n---\n<!-- meetings:start -->\n<!-- meetings:end -->\n' > "$CC/meetings/sync.md"
COMMS_TODAY="$TODAY" python3 "$INDEX" --write --project-root "$CC" >/dev/null 2>&1
expect_says "RED: the registry says the meeting was cancelled" "$(cat "$CC/meetings/INDEX.md")" "[The off — cancelled]"
expect_says "GREEN: …and nothing of a held one" "$(cat "$CC/meetings/INDEX.md")" "[The plain]"
expect_says "RED: so does the series' list" "$(cat "$CC/meetings/sync.md")" "[The off — cancelled]"
expect_says "RED: so does the track's pointer" "$(cat "$CC/gaps/alpha/comms/$PAST-off-meeting.md")" "# The off — cancelled"

echo ""
echo "== does the owner go, and whose meeting it is: presence:, organizer:, questions.md =="
# Crystal `meetings-pitch-block-and-their-agenda`. Three agendas of one day, one
# of them for a meeting the owner had said they would not be at; and an agenda
# written for a meeting somebody else runs, as if the order were ours.
PQ="$TMP/presence"; mkdir -p "$PQ/.claude" "$PQ/meetings" "$PQ/gaps/alpha"
( cd "$PQ" && git init -q . ) >/dev/null 2>&1
cat > "$PQ/.claude/vdm-plugins.json" <<'JSON'
{ "comms": { "series": ["sync"], "meeting-rules": { "topic-track-line": "> Track:" } } }
JSON
pqm() { # pqm <dir> <leaf> <frontmatter lines> [<body>]
  mkdir -p "$PQ/meetings/$1"
  printf -- '---\ntype: meeting\ndate: %s\n%s---\n\n# The %s\n%s\n' "${1:0:10}" "$3" "${1:11}" "${4:-}" > "$PQ/meetings/$1/$2.md"
}
pql() { OUT=$(cd "$PQ" && COMMS_TODAY="$TODAY" python3 "$LINT" --quiet --project-root "$PQ" "$PQ/meetings/$1" 2>&1); rc=$?; }
NOTGO="the owner does not go, and the meeting has"

pqm "$FUTURE-ask" questions ''
pql "$FUTURE-ask/questions.md"; expect_silent "RED: questions.md is a known role, lawful with no presence" "$OUT"
pqm "$PAST-ask" questions ''
pql "$PAST-ask/questions.md"; expect_says "GREEN: …and once past it owes its record like any other" "$OUT" "index.md does not exist"
pqm "$PAST-ask" questions $'cancelled: 2026-09-01 — the lawyer is ill\n'
pql "$PAST-ask/questions.md"; expect_silent "RED: cancelled: is read from questions.md" "$OUT"
printf 'raw\n' > "$PQ/meetings/$FUTURE-ask/questions.md"
pql "$FUTURE-ask/questions.md"; expect_says "RED: it is under contract — no frontmatter is an error" "$OUT" "a role file (questions.md) is under contract"
pqm "$FUTURE-ask" questions '' $'\n## Topic 1. One\n\nno track line\n'
pql "$FUTURE-ask/questions.md"; expect_says "RED: the project's topic-track-line reads it too" "$OUT" "the first line is not «> Track: …»"
rm -rf "$PQ/meetings/$FUTURE-ask" "$PQ/meetings/$PAST-ask"

pqm "$FUTURE-read" questions $'presence: read   # their word\n'
pql "$FUTURE-read/questions.md"; expect_silent "GREEN: read, with questions alone" "$OUT"
for leaf in agenda pitch pitch-v2; do
  pqm "$FUTURE-read" "$leaf" ''
  pql "$FUTURE-read/$leaf.md"; expect_says "RED: read, and $leaf.md is there — said of that file" "$OUT" "$NOTGO $leaf.md"
  pql "$FUTURE-read/questions.md"; expect_says "RED: …and of the file that says read" "$OUT" "$NOTGO $leaf.md"
  rm -f "$PQ/meetings/$FUTURE-read/$leaf.md"
done
pqm "$FUTURE-read" prep ''
pql "$FUTURE-read/prep.md"; expect_silent "GREEN: a prep is not refused" "$OUT"
pqm "$FUTURE-read" agenda ''; pqm "$FUTURE-read" index $'presence: read\n'
pql "$FUTURE-read/agenda.md"; expect_silent "GREEN: held already, its record written the same day" "$OUT"
rm -f "$PQ/meetings/$FUTURE-read/index.md"; pqm "$FUTURE-read" questions $'presence: read\ncancelled: 2026-09-01 — ill\n'
pql "$FUTURE-read/agenda.md"; expect_silent "GREEN: called off — nothing to prepare" "$OUT"
rm -rf "$PQ/meetings/$FUTURE-read"
pqm "$PAST-read" agenda $'presence: read\n'; pqm "$PAST-read" pitch ''; pqm "$PAST-read" index $'presence: read\n'
pql "$PAST-read/agenda.md"; expect_silent "GREEN: a meeting already held keeps the agenda it had" "$OUT"
pql "$PAST-read/index.md"; expect_silent "GREEN: …its record says read and is clean" "$OUT"
pqm "$PAST-norec" agenda $'presence: read\n'
pql "$PAST-norec/agenda.md"; expect_says "GREEN: past with no record owes the record" "$OUT" "index.md does not exist"
expect_not_says "GREEN: …and is not told to drop its agenda" "$OUT" "$NOTGO"
rm -rf "$PQ/meetings/$PAST-norec"
pqm "$FUTURE-go" agenda $'presence: attend\n'; pqm "$FUTURE-go" pitch ''
pql "$FUTURE-go/agenda.md"; expect_silent "GREEN: attend has its agenda and pitch" "$OUT"
pqm "$FUTURE-go" agenda $'presence:\n'
pql "$FUTURE-go/agenda.md"; expect_silent "GREEN: an empty value is 'not said yet'" "$OUT"
for v in Read maybe true '[read]'; do
  pqm "$FUTURE-go" agenda "presence: $v"$'\n'
  pql "$FUTURE-go/agenda.md"; expect_says "RED: \`presence: $v\` is an error" "$OUT" "is neither \`attend\` nor \`read\`"
  expect_not_says "GREEN: …and the meeting is treated as any other" "$OUT" "$NOTGO"
done
pqm "$FUTURE-go" agenda $'presence: read\n'; pqm "$FUTURE-go" prep $'presence: attend\n'
pql "$FUTURE-go/agenda.md"; expect_says "RED: two files that disagree" "$OUT" "disagree on \`presence:\` (agenda.md: read, prep.md: attend)"
expect_not_says "GREEN: …say nothing about the meeting" "$OUT" "$NOTGO"
rm -rf "$PQ/meetings/$FUTURE-go"
pqm "$PAST-plan" agenda $'presence: attend\n'; pqm "$PAST-plan" index $'presence: read\n'
pql "$PAST-plan/agenda.md"; expect_silent "GREEN: planned to go, did not — the record's word wins, no error" "$OUT"

pqm "$FUTURE-their" agenda $'organizer: Petrov (no profile)\ntopics:\n  - name: One\n    tail: true\n    must: true\n  - name: Two\n    tail: true\n    must: true\n'
pql "$FUTURE-their/agenda.md"; expect_silent "GREEN: an organizer in free words, and must topics at their meeting" "$OUT"
pqm "$FUTURE-their" agenda $'organizer: true\n'
pql "$FUTURE-their/agenda.md"; expect_says "RED: \`organizer: true\` names nobody" "$OUT" "names nobody"
expect_exit "…a warning, not an error" 0 "$rc"
rm -rf "$PQ/meetings/$FUTURE-their"

T="$P/templates/meeting/questions.md"
for as in questions agenda; do
  mkdir -p "$PQ/meetings/$FUTURE-tpl"; rm -f "$PQ/meetings/$FUTURE-tpl/"*
  sed -e "s/YYYY-MM-DD/$FUTURE/" -e 's/^# organizer: <who runs it>/organizer: Petrov/' -e 's/name: ""/name: "One"/' \
      -e 's/<name>/One/' -e 's/track: null/track: gaps\/alpha/' -e 's/tracks: \[\]/tracks: [gaps\/alpha]/' -e 's/Track: <link>/Track: [a](a)/' "$T" > "$PQ/meetings/$FUTURE-tpl/$as.md"
  pql "$FUTURE-tpl/$as.md"; expect_silent "GREEN: the questions template, filled as $as.md, is clean" "$OUT"
done
expect_not_says "the questions template has no part on running the meeting" "$(cat "$T")" "If "
grep -q '^# presence: read' "$T" && ok "…and carries presence to uncomment" || bad "…and carries presence to uncomment"
grep -qE '^# (presence|organizer)' "$P/templates/meeting/pitch.md" && bad "the pitch template keeps neither key: its properties are on the screen" || ok "the pitch template keeps neither key: its properties are on the screen"
rm -rf "$PQ/meetings/$FUTURE-tpl"
OUT=$(python3 "$LINT" --print-contract --project-root "$PQ" 2>&1)
expect_says "--print-contract names presence" "$OUT" "presence: attend | read"

n=$(cd "$P/scripts" && grep -lE 'index\|prep\|agenda.*pitch' *.py | xargs grep -lE 're\.compile\(r"\^\((index|prep)' | tr '\n' ' ')
expect_exit "one definition of the roles" "comms_meeting.py " "$n"

pqm "$PAST-read" index $'presence: read\nseries: sync\ntracks: [gaps/alpha]\n'; rm -f "$PQ/meetings/$PAST-read/agenda.md"
pqm "$PAST-read" questions ''
pqm "$PAST-plain" index $'series: sync\n'
pqm "$FUTURE-ask" questions $'tracks: [gaps/alpha]\n'; pqm "$FUTURE-ask" prep ''
pqm "$FUTURE-goes" agenda $'presence: attend\n'
pqm "$PAST-both" index $'presence: read\ncancelled: 2026-09-01 — ill\n'
printf '<!-- registry:start -->\n<!-- registry:end -->\n' > "$PQ/meetings/INDEX.md"
printf -- '---\ntype: meeting-series\n---\n<!-- meetings:start -->\n<!-- meetings:end -->\n' > "$PQ/meetings/sync.md"
COMMS_TODAY="$TODAY" python3 "$INDEX" --write --project-root "$PQ" >/dev/null 2>&1
OUT=$(cat "$PQ/meetings/INDEX.md")
expect_says "RED: the registry says the owner only reads it" "$OUT" "[The read — read, not attended]"
expect_says "GREEN: …and nothing of a meeting with no word" "$OUT" "[The plain]"
expect_says "GREEN: …nor of one they go to" "$OUT" "[The goes]"
expect_says "RED: planned to go, did not — the record's word is what is shown" "$OUT" "[The plan — read, not attended]"
expect_says "GREEN: called off says cancelled, not read" "$OUT" "[The both — cancelled]"
expect_says "RED: so does the series' list" "$(cat "$PQ/meetings/sync.md")" "[The read — read, not attended]"
OUT=$(cat "$PQ/gaps/alpha/comms/$PAST-read-meeting.md")
expect_says "RED: so does the track's pointer" "$OUT" "# The read — read, not attended"
expect_says "RED: …and questions.md is one of its materials" "$OUT" "[questions]("
expect_says "RED: a meeting ahead with questions and a prep points at the questions" "$(cat "$PQ/gaps/alpha/comms/$FUTURE-ask-meeting.md")" "[questions.md]("

echo "== who is named as the source of words: comms.meeting-rules.outside-speaker =="

# Field case (an HQ, 2026-11-05): the recogniser turned a place name into a
# surname, the record said "<surname> said", the person was never there, and the
# next session built a conclusion on it. Not knowing a participant must read as
# silence: a false "was not there" about someone who was is worse than a miss.
SPK="$TMP/spk"
mkdir -p "$SPK/people" "$SPK/meetings/$PAST-talk"
spk_on()  { printf '{ "comms": { "meeting-rules": { "outside-speaker": %s } } }\n' "${1:-true}" > "$SPK/.claude/vdm-plugins.json"; }
mkdir -p "$SPK/.claude"; spk_on
spk_card() { printf -- '---\ntrust: peer\n---\n\n# %s\n' "$2" > "$SPK/people/$1.md"; }
spk_card ivan-petrov "Петров Иван"
spk_card maria-sidorova "Сидорова Мария"
# spk <people> <line> [<leaf> [<extra key>]] — the linter's answer on a record of this one line.
spk() {
    local leaf="${3:-index.md}"
    { printf -- '---\ntype: meeting\ndate: %s\npeople: [%s]\ntracks: []\n' "$PAST" "$1"
      [ -z "${4:-}" ] || printf '%s\n' "$4"
      printf -- '---\n\n# Созвон\n\n%s\n' "$2"; } > "$SPK/meetings/$PAST-talk/$leaf"
    OUT=$(python3 "$LINT" --quiet --project-root "$SPK" "$SPK/meetings/$PAST-talk/$leaf" 2>&1); rc=$?
}
spk_red()    { spk "$2" "$3"; expect_says "RED: $1" "$OUT" "«$4» is named as the source of words"; }
spk_silent() { spk "$2" "$3" "${4:-}" "${5:-}"; expect_silent "GREEN: $1" "$OUT"; }

FIELD="- Готово. Сидорова — Петров сказал, что контакты могут различаться."
spk_red "someone who was not there «сказал», no timecode" maria-sidorova "$FIELD" "Петров"
expect_exit "…a warning, not an error" 0 "$rc"
expect_says "…with its line in the file" "$OUT" "line 10:"
expect_says "…and what to do: the transcript, the timecode" "$OUT" "put the timecode beside it"
expect_says "…or name a participant left out of people:" "$OUT" "add them to \`people:\`"
spk_red "«по словам Петрова»" maria-sidorova "По словам Петрова, всё готово." "Петрова"
spk_red "a full name" maria-sidorova "Со слов Ивана Петрова: всё готово." "Ивана Петрова"
spk_red "a bold name" maria-sidorova "**Петров** сообщил, что готово." "Петров"
spk_red "a link to the person's own card is not where the words come from" maria-sidorova "[[../../people/ivan-petrov|Петров]] говорит: готово." "Петров"
spk_card ivan-petrov "Иван Петров"
spk_red "a card headed «Name Surname»: the surname is found by the slug" maria-sidorova "$FIELD" "Петров"
spk_silent "…and its first name is not taken for a surname" maria-sidorova "Иван сказал, что готово."
spk_card ivan-petrov "Петров Иван"

spk_silent "a timecode in the line" maria-sidorova "Петров сказал, что готово (00:41:36)."
spk_silent "a short timecode" maria-sidorova "Петров сказал, что готово, 41:36."
spk_silent "a date: when it was said" maria-sidorova "Готово со слов Петрова 02.10."
spk_silent "a link: where it was said" maria-sidorova "По словам Петрова, готово ([[../../tracks/a/notes|заметки]])."
spk_silent "a web address" maria-sidorova "Петров сказал, что готово: https://example.com/t/1"
spk_silent "a participant" "maria-sidorova, ivan-petrov" "$FIELD"
spk_silent "a participant in an oblique case" maria-sidorova "По словам Сидоровой, готово."
spk_silent "a participant by first name alone" maria-sidorova "Мария сказала, что готово. Со слов Марии — завтра."
spk_silent "someone told, not telling" maria-sidorova "Петрову сказал владелец. Со слов Марии Петрову — готово."
spk_silent "a surname with no card: it may be any word" maria-sidorova "Файл говорит, что готово. Котов сказал, что нет."
spk_silent "a comment" maria-sidorova "<!-- Петров сказал -->"

# Every way not to know a participant.
spk_card petya-petrov "Петров Петя"
spk_silent "a participant with the same surname as someone absent" "maria-sidorova, petya-petrov" "$FIELD"
spk_card masha-petrova "Петрова Маша"
spk_silent "a participant whose surname differs by its ending" "maria-sidorova, masha-petrova" "По словам Петрова, готово."
spk_card ivan-petrov "Ivan Petrov"
rm -f "$SPK/people/masha-petrova.md"
spk_silent "a participant's card with no Cyrillic heading" "maria-sidorova, ivan-petrov" "$FIELD"
spk_card ivan-petrov "Иван"
spk_silent "a participant's card with a first name alone" "maria-sidorova, ivan-petrov" "$FIELD"
rm -f "$SPK/people/ivan-petrov.md"
spk_silent "a participant with no card" "maria-sidorova, ivan-petrov" "$FIELD"
spk_silent "no people: at all" "" "$FIELD"
rm -f "$SPK/people/petya-petrov.md"
printf -- '---\n# Сидорова Мария: как обращаться\ntrust: peer\n---\n\n# Петров Иван\n' > "$SPK/people/ivan-petrov.md"
spk_red "a comment in a card's frontmatter is not its heading" maria-sidorova "$FIELD" "Петров"
spk_card ivan-pletnec "Плетнец Иван"; spk_card petya-pletnec "Плетнец Петя"
spk_silent "a fleeting vowel" ivan-pletnec "По словам Плетнца, готово."
rm -f "$SPK/people/petya-pletnec.md"
spk_red "…while someone absent is known by it" maria-sidorova "По словам Плетнца, готово." "Плетнца"
spk_card ivan-zaitsev "Зайцёв Иван"
spk_red "ё and е are one letter" maria-sidorova "Зайцев сказал, что готово." "Зайцев"

# Where the rule does not look.
spk_silent "an imported record" maria-sidorova "$FIELD" index.md "migrated_from: old/notes.md"
spk_silent "an agenda" maria-sidorova "$FIELD" agenda.md
rm -f "$SPK/meetings/$PAST-talk/agenda.md"
spk_on false; spk_silent "the rule switched off" maria-sidorova "$FIELD"
rm -f "$SPK/.claude/vdm-plugins.json"; spk_silent "the rule not named" maria-sidorova "$FIELD"
spk_on; rm -f "$SPK"/people/*.md
spk maria-sidorova "$FIELD"
expect_says "RED: with no readable card the rule says it has nothing to read" "$OUT" "outside-speaker has nothing to read"
expect_says "--print-contract names the rule" "$(python3 "$LINT" --print-contract --project-root "$SPK" 2>&1)" "outside-speaker true"
rm -rf "$SPK"

echo ""
echo "== a series names its next meeting =="
printf -- '---\ntype: meeting-series\nnext: soon\n---\n\n# s\n' > "$FX/meetings/nxbad.md"
run_lint "$FX/meetings/nxbad.md"; rc=$?
expect_exit "RED: a next: that is not a date ⇒ exit 1" 1 "$rc"
expect_says "…and says so" "$OUT" "is not a date"
printf -- '---\ntype: meeting-series\nnext: 2026-10-01\n---\n\n# s\n' > "$FX/meetings/nxgood.md"
run_lint "$FX/meetings/nxgood.md"; rc=$?
expect_exit "GREEN: a dated next: passes" 0 "$rc"

echo ""
echo "== the form of an outgoing draft, per channel (comms.letter-form) =="
# Field case, 2026-09-25 (hq): an email draft with no subject line and the
# channel "not chosen" passed the linter in silence. The form is a project's
# own, so it is configured; the one default is what every email has — a subject.
LF="$FX/gaps/alpha/comms/2026-09-25-form-out.md"

printf -- '---\ndraft: true\nchannel: email\n---\n\n# → Anna\n\n> service header\n\n---\n\nHello.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: an email draft with no subject line ⇒ exit 1" 1 "$rc"
expect_says "…says what is missing" "$OUT" "no \`**Subject**:\` line"
printf -- '---\ndraft: true\nchannel: email\n---\n\n# → Anna\n\n> service header\n\n**Subject**: Access for the pilot\n\n---\n\nHello.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "GREEN: the same draft with its subject line ⇒ exit 0 (the brief's acceptance)" 0 "$rc"
expect_says "…and reads as checked, not skipped" "$OUT" ": ok"

printf -- '---\ndraft: true\nchannel: email\n---\n\n> service header\n> **Subject**: hidden\n\n---\n\nHello.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: a subject hidden inside the > header ⇒ exit 1" 1 "$rc"
expect_says "…named as hidden, not as missing" "$OUT" "inside the \`>\` header"

printf -- '---\ndraft: true\nchannel: "Email (to Anna, cc the team)"\n---\n\nHello.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: free-text channel is read by its first word — 'Email (…)' is email" 1 "$rc"

# Since 0.30.0 every channel whose receiver does not render Markdown is checked
# for wrapped paragraphs, so only a Markdown channel asks nothing by default.
printf -- '---\ndraft: true\nchannel: intercom\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "GREEN: a channel the default asks nothing of ⇒ exit 0" 0 "$rc"
expect_says "…and says it was skipped, not ok" "$OUT" "skipped (a letter that attaches nothing"
printf -- '---\ndraft: true\nchannel: telegram\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "GREEN: a telegram draft on one line is checked and clean ⇒ exit 0" 0 "$rc"
expect_not_says "…and is not reported as skipped: the wrap check applied" "$OUT" "skipped (a letter that attaches nothing"

printf -- '---\nsent: 2026-09-20\nchannel: email\n---\n\nGone.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "GREEN: a sent email without a subject is history, not refitted" 0 "$rc"

printf '{\n  "comms": {\n    "letter-form": {"*": ["channel", "separator"]}\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
printf -- '---\ndraft: true\n---\n\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: '*' asks for a channel, the draft declares none ⇒ exit 1" 1 "$rc"
expect_says "…says so" "$OUT" "no \`channel:\`"
# Field report 2026-09-26 (program): an SMS draft marked `sent: false`, the
# project's way of saying "not gone yet", passed with exit 0 — the check looked
# for `draft: true` only, and a skip read as "nothing wrong".
printf -- '---\nsent: false\n---\n\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: a draft marked sent: false owes the same form ⇒ exit 1" 1 "$rc"
expect_says "…says what is missing" "$OUT" "no \`channel:\`"
printf -- '---\ndraft: true\nchannel: telegram\n---\n\n> header\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: '*' asks for the separator, there is none ⇒ exit 1" 1 "$rc"
expect_says "…says so" "$OUT" "no \`---\` separator"
printf -- '---\ndraft: true\nchannel: telegram\n---\n\n> header\n\n---\n\n   \n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: a separator with nothing after it ⇒ exit 1" 1 "$rc"
expect_says "…says so" "$OUT" "nothing after the \`---\` separator"
printf -- '---\ndraft: true\nchannel: telegram\n---\n\n> header\n\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "GREEN: channel and separator present ⇒ exit 0" 0 "$rc"
printf -- '---\ndraft: true\nchannel: email\n---\n\n> header\n\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: a project's '*' is merged over the default — email still owes a subject" 1 "$rc"

printf '{\n  "comms": {\n    "letter-form": {"email": ["subjekt"]}\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
printf -- '---\ndraft: true\nchannel: email\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: an unknown element in the config ⇒ exit 1, not ignored" 1 "$rc"
expect_says "…names it" "$OUT" "\`subjekt\`"

# The letter's goal lives in `goal:` (owner, 2026-09-28). Any YAML form: executor
# writes it as a block (`goal: |`) in 105 letters, and the reader takes that.
printf '{\n  "comms": {\n    "letter-form": {"*": ["goal"]}\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
printf -- '---\ndraft: true\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: 'goal' asked for, the draft has none ⇒ exit 1" 1 "$rc"
expect_says "…says so" "$OUT" "no \`goal:\`"
printf -- '---\ndraft: true\ngoal:\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: an empty goal: is no goal ⇒ exit 1" 1 "$rc"
expect_says "…for that reason, not another" "$OUT" "no \`goal:\`"
printf -- '---\ndraft: true\ngoal: |\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: a block marker with nothing under it is no goal ⇒ exit 1" 1 "$rc"
expect_says "…for that reason, not another" "$OUT" "no \`goal:\`"
printf -- '---\ndraft: true\ngoal: know by Friday whether the room is ours\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "GREEN: a one-line goal ⇒ exit 0" 0 "$rc"
printf -- '---\nsent: false\ngoal: |\n  know by Friday whether the room is ours,\n  and who asks the rector\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "GREEN: a block goal, the form executor writes, ⇒ exit 0" 0 "$rc"

# «Знаем сами» before the questions (hq, 2026-09-26): a colleague was asked
# what the chats, tickets and meeting notes already held. A warning, not an
# error — a question mark is a loose sign, and hq asked for a warning.
printf '{\n  "comms": {\n    "letter-form": {"*": ["known"]}\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
printf -- '---\ndraft: true\n---\n\n> service header\n\n---\n\nWhich Langfuse runs on prod? Where do the keys come from?\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: questions with no «What we know» line are a warning, not a failure ⇒ exit 0" 0 "$rc"
expect_says "…and the warning is there" "$OUT" "What we know"
printf -- '---\ndraft: true\n---\n\n> **Знаем сами** (разбор 26.09): prod runs the corporate Langfuse, per the ticket.\n\n---\n\nWhere do the keys come from?\n' > "$LF"
run_skip "$LF"; rc=$?
expect_not_says "GREEN: the header says what we know ⇒ no warning" "$OUT" "What we know"
printf -- '---\ndraft: true\n---\n\n> **What we know**: the ticket says corporate.\n\n---\n\nWhere do the keys come from?\n' > "$LF"
run_skip "$LF"; rc=$?
expect_not_says "GREEN: the English form counts too" "$OUT" "the text asks"
printf -- '---\ndraft: true\n---\n\n> Why write this? A header question is not the text.\n\n---\n\nThe keys are rotated on Friday. Details: https://example.invalid/page?id=4 .\n' > "$LF"
run_skip "$LF"; rc=$?
expect_not_says "GREEN: no question in the text — a URL query and a header question do not count" "$OUT" "the text asks"

# A warning is worth something only if the assistant reads it. PostToolUse shows
# stderr to the model only on exit 2; on exit 0 it went to the transcript and
# nowhere else — measured 2026-09-28: a Write the linter warned about reached the
# session as silence. Warnings now travel as additionalContext on stdout.
printf -- '---\ndraft: true\n---\n\n> service header\n\n---\n\nWhich Langfuse runs on prod?\n' > "$LF"
OUT=$(payload Write "$LF" "x" | (cd "$FX" && bash "$LINTSH" --hook) 2>/dev/null); rc=$?
expect_exit "HOOK: a warning does not block (exit 0)" 0 "$rc"
if printf '%s' "$OUT" | python3 -c 'import json,sys; d=json.load(sys.stdin)["hookSpecificOutput"]; sys.exit(0 if d["hookEventName"]=="PostToolUse" and "What we know" in d["additionalContext"] else 1)' 2>/dev/null; then
  ok "HOOK: …and reaches the assistant as additionalContext on stdout"
else
  bad "HOOK: …and reaches the assistant as additionalContext on stdout" "stdout was: ${OUT:-<empty>}"
fi
printf -- '---\ndraft: true\n---\n\n> **What we know**: the ticket says corporate.\n\n---\n\nWhich Langfuse runs on prod?\n' > "$LF"
OUT=$(payload Write "$LF" "x" | (cd "$FX" && bash "$LINTSH" --hook) 2>&1); rc=$?
expect_silent "HOOK: nothing to say ⇒ nothing on either stream" "$OUT"

# «Rests on» (an HQ of a working line, 2026-12-18): above the separator, the claim
# the reader will act on — what we saw ourselves; what we would see were it false.
# A question the owner struck was replaced by a claim, the screenshot that "proved"
# it would have looked the same were it false, and `known` went quiet with the
# question mark. Warnings: whether a claim is load-bearing is a reading.
printf '{\n  "comms": {\n    "letter-form": {"*": ["rests-on"]}\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
printf -- '---\ndraft: true\n---\n\n> service header\n\n---\n\nThe new error text is already with the clients; updating the app is enough.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: no «Rests on» line is a warning, not a failure ⇒ exit 0" 0 "$rc"
expect_says "…and the warning names the line" "$OUT" 'no `**Rests on:**`'
printf -- '---\ndraft: true\n---\n\n**Rests on:**\n\n---\n\nText.\n' > "$LF"
run_skip "$LF"
expect_says "RED: the scaffold's empty line is not an answer" "$OUT" "line is empty"
printf -- '---\ndraft: true\n---\n\n> **Держится на:** новый текст уже у клиентов — вывод по снимку экрана клиента.\n\n---\n\nТекст.\n' > "$LF"
run_skip "$LF"
expect_says "RED: a line that names its own guess is named back" "$OUT" "rests on a guess («вывод»)"
printf -- '---\ndraft: true\n---\n\n> **Rests on**: the fix is probably in the release.\n\n---\n\nText.\n' > "$LF"
run_skip "$LF"
expect_says "RED: …in English too, the colon outside the bold" "$OUT" "rests on a guess («probably»)"
printf -- '---\ndraft: true\n---\n\n> **Держится на:** правка модуля есть в сборке 4.12 — видели коммит в истории приложения;\n> будь иначе, сборка 4.12 показывала бы старый текст на экране входа.\n\n---\n\nТекст.\n' > "$LF"
run_skip "$LF"
expect_not_says "GREEN: a claim, what we saw, what we would see were it false ⇒ no warning" "$OUT" "Rests on"
printf -- '---\ndraft: true\n---\n\n> **Проверка**\n> - 40 %% отказов — по метрикам за неделю.\n> - довод «дешевле» — тест противника: им тоже дешевле.\n\n---\n\nТекст.\n' > "$LF"
run_skip "$LF"
expect_not_says "GREEN: another HQ's visible «Проверка» block is the same trace" "$OUT" "Rests on"
printf -- '---\ndraft: true\n---\n\n> **Проверка**\n> - причина отказов, похоже, в старых сборках.\n\n---\n\nТекст.\n' > "$LF"
run_skip "$LF"
expect_says "RED: …and a guess inside the block is named" "$OUT" "rests on a guess («похоже»)"

# `reviewed:` — the trace of a second reader (program, 2026-10-12): a date and what
# was done with the remarks, or `skip — why`. `false` is no review: the program's
# own check once read `reviewed: false` as a pass.
printf '{\n  "comms": {\n    "letter-form": {"*": ["reviewed"]}\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
printf -- '---\ndraft: true\n---\n\nText.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: no reviewed: is a warning, not a failure ⇒ exit 0" 0 "$rc"
expect_says "…and says what to write" "$OUT" 'no `reviewed:`'
printf -- '---\ndraft: true\nreviewed: false\n---\n\nText.\n' > "$LF"
run_skip "$LF"
expect_says "RED: reviewed: false is no review" "$OUT" 'no `reviewed:`'
printf -- '---\ndraft: true\nreviewed: 2026-12-21\n---\n\nText.\n' > "$LF"
run_skip "$LF"
expect_says "RED: a date alone does not say what was done with the remarks" "$OUT" "what was done with the remarks — write"
printf -- '---\ndraft: true\nreviewed: skip\n---\n\nText.\n' > "$LF"
run_skip "$LF"
expect_says "RED: a skip says why" "$OUT" "does not say why"
printf -- '---\ndraft: true\nreviewed: looks fine\n---\n\nText.\n' > "$LF"
run_skip "$LF"
expect_says "RED: neither a date nor skip" "$OUT" "is neither a date nor"
printf -- '---\ndraft: true\nreviewed: 2026-12-21 — 3 remarks, 2 applied, 1 rejected: the reader knows the date\n---\n\nText.\n' > "$LF"
run_skip "$LF"
expect_not_says "GREEN: a date and what was done ⇒ no warning" "$OUT" "reviewed"
printf -- '---\ndraft: true\nreviewed: skip — a one-line reply in a running thread\n---\n\nText.\n' > "$LF"
run_skip "$LF"
expect_not_says "GREEN: a skip with its reason ⇒ no warning" "$OUT" "reviewed"

# The recipients line (program, 2026-10-04/06): whoever saw the subject earlier
# is in the blind copy of the first answer, and the header shows the blind copy
# was decided, not forgotten — `—` when nobody. The program's own line is
# `**Кому:** … · **копия:** … · **скрытая копия:** …`, colon inside the bold.
printf '{\n  "comms": {\n    "letter-form": {"email": ["recipients"]}\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
printf -- '---\ndraft: true\nchannel: email\n---\n\n# → x\n\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: an email draft with no recipients line ⇒ exit 1" 1 "$rc"
expect_says "…and the line is named" "$OUT" "recipients line"
printf -- '---\ndraft: true\nchannel: email\n---\n\n**To:** anna · **Cc:** boris\n\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: a recipients line with no blind-copy segment ⇒ exit 1" 1 "$rc"
expect_says "…and it asks for the blind copy to be decided" "$OUT" "Bcc"
printf -- '---\ndraft: true\nchannel: email\n---\n\n**Кому:** A · **копия:** B · **скрытая копия:** —\n\n---\n\nПривет.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "GREEN: the program's form — Russian, colon inside the bold, the blind copy decided as — ⇒ exit 0" 0 "$rc"
printf -- '---\ndraft: true\nchannel: email\n---\n\n**To**: anna · **Bcc**: vera\n\n---\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "GREEN: colon outside the bold, no Cc segment — a copy is optional ⇒ exit 0" 0 "$rc"
rm -f "$FX/.claude/vdm-plugins.json" "$LF"

echo ""
echo "== a draft starts from the scaffold, not from a neighbour's file =="
# Field report 2026-09-26 (program): with no scaffold, an SMS draft was made
# by copying a neighbouring letter's header — and the copy carried that letter's
# habits along. The scaffold writes the header the PROJECT's letter-form asks for.
NEW="${COMMS_NEW_BIN:-$P/scripts/comms-new.py}"
run_new() { OUT=$(cd "$FX" && COMMS_TODAY="$TODAY" python3 "$NEW" --project-root "$FX" "$@" 2>&1); return $?; }
SC="$FX/gaps/alpha/comms/$TODAY-anna-out.md"
rm -f "$SC"
run_new --channel email --to Anna --track gaps/alpha --subject "Access for the pilot"; rc=$?
expect_exit "RED: an email draft is scaffolded ⇒ exit 0" 0 "$rc"
expect_says "…and the path is printed" "$OUT" "gaps/alpha/comms/$TODAY-anna-out.md"
expect_says "RED: …and the checklist, since a scaffold is created by Bash where no Write hook fires" "$OUT" "Before showing this draft"
body="$(cat "$SC" 2>/dev/null)"
expect_says "…a draft by the plugin's own marker" "$body" "draft: true"
expect_says "…with its channel declared" "$body" "channel: email"
expect_says "…with the goal field waiting to be filled" "$body" "goal:"
expect_says "…and the subject line an email owes" "$body" "**Subject**: Access for the pilot"
run_skip "$SC"; rc=$?
expect_exit "GREEN: the scaffold meets the default letter-form ⇒ exit 0" 0 "$rc"
printf 'hand-written\n' > "$SC"
run_new --channel email --to anna --track gaps/alpha; rc=$?
expect_exit "RED: an existing letter is never overwritten ⇒ exit 1" 1 "$rc"
expect_says "…the file is untouched" "$(cat "$SC")" "hand-written"
rm -f "$SC"
run_new --channel sms --to anna --track org/roles; rc=$?
expect_exit "RED: a track that is a FILE has no comms/ ⇒ exit 1" 1 "$rc"
printf '{\n  "comms": {\n    "labels": "ru",\n    "letter-form": {"*": ["channel", "separator"]}\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
SC="$FX/gaps/alpha/comms/$TODAY-boris-out.md"; rm -f "$SC"
run_new --channel telegram --to boris --track gaps/alpha; rc=$?
body="$(cat "$SC" 2>/dev/null)"
expect_exit "GREEN: a messenger draft ⇒ exit 0" 0 "$rc"
expect_not_says "…no subject line where the channel asks none" "$body" "Subject"
expect_says "…the separator the project asks for" "$body" $'\n---\n'
run_skip "$SC"; rc=$?
expect_exit "GREEN: …and it meets the project's letter-form ⇒ exit 0" 0 "$rc"
SC="$FX/gaps/alpha/comms/$TODAY-vera-out.md"; rm -f "$SC"
run_new --channel email --to vera --track gaps/alpha --subject "Доступ"
expect_says "RED: the project's wording — ru ⇒ **Тема**:" "$(cat "$SC" 2>/dev/null)" "**Тема**: Доступ"
printf '{\n  "comms": {\n    "labels": "ru",\n    "letter-form": {"email": ["subject", "recipients"]}\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
SC="$FX/gaps/alpha/comms/$TODAY-gleb-out.md"; rm -f "$SC"
run_new --channel email --to gleb --track gaps/alpha --subject "Доступ"
expect_says "RED: a project that asks for recipients gets the line, the blind copy included" "$(cat "$SC" 2>/dev/null)" "**скрытая копия:** —"
run_skip "$SC"; rc=$?
expect_exit "GREEN: …and the scaffold meets that letter-form ⇒ exit 0" 0 "$rc"
rm -f "$SC"
printf '{\n  "comms": {\n    "labels": "ru",\n    "letter-form": {"*": ["channel", "separator"]}\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
# The file name is a latin slug, as in people/ — a Cyrillic name made a Cyrillic
# file name on the first field try (hq names its letters in latin).
run_new --channel email --to "Пётр Коваленко" --track gaps/alpha; rc=$?
expect_exit "RED: a non-latin --to is refused ⇒ exit 2" 2 "$rc"
expect_says "…and says how to write it" "$OUT" "--name"
# The name it hands back is one word for the shell, whatever is in it: in double
# quotes `$145` was gone before the script started (shell-dollar-in-double-quotes).
odd="Пётр 'П.' \$145 \`echo no\` \"К\""
run_new --channel email --to "$odd" --track gaps/alpha
for sh in bash zsh; do
  command -v "$sh" >/dev/null 2>&1 || continue
  name="$("$sh" -c "printf '%s' $(printf '%s\n' "$OUT" | sed -n 's/.*--to <slug> --name //p')" 2>&1)"
  if [ "$name" = "$odd" ]; then ok "RED: $sh reads that name back whole"; else bad "RED: $sh reads that name back whole" "got: $name"; fi
done
OUT="$(grep -nE -- '--(name|subject|goal|text|title|note)[ =]"' "$P/scripts/comms-new.py" "$P/skills/meetings/SKILL.md"; echo scanned)"
if [ "$OUT" = scanned ]; then ok "RED: no example gives free text in double quotes"; else bad "RED: no example gives free text in double quotes" "$OUT"; fi
SC="$FX/gaps/alpha/comms/$TODAY-kovalenko-out.md"; rm -f "$SC"
run_new --channel email --to kovalenko --name "Пётр Коваленко" --track gaps/alpha; rc=$?
expect_exit "GREEN: slug for the file, name for the heading ⇒ exit 0" 0 "$rc"
expect_says "…the heading carries the name" "$(cat "$SC" 2>/dev/null)" "# → Пётр Коваленко"
printf '{\n  "comms": {\n    "labels": "ru",\n    "letter-form": {"*": ["rests-on", "reviewed"]}\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
SC="$FX/gaps/alpha/comms/$TODAY-lida-out.md"; rm -f "$SC"
run_new --channel email --to lida --track gaps/alpha --subject "Доступ"
body="$(cat "$SC" 2>/dev/null)"
expect_says "RED: a project that asks for rests-on gets the empty line, in its wording" "$body" "**Держится на:**"
expect_says "RED: …and for reviewed, the empty field" "$body" $'\nreviewed:\n'
run_skip "$SC"
expect_says "…which the linter names until it is filled: rests-on" "$OUT" "line is empty"
expect_says "…and reviewed" "$OUT" 'no `reviewed:`'
# An incoming letter from another agent, filed as it came (crystal
# `meetings-parse-section`, the parse-practice survey): two projects keep agents'
# letters in their own files, one by a script of its own, one by hand.
IN_SRC="$TMP/store-letter.md"
printf -- '---\nintercom: v1\nfrom: neighbour\nto: here\ncreated: 2026-12-02T03:56:05Z\nslug: rule-example\nreply-to: here/earlier-ask\nstatus: done\n---\n\n> 📤 **FROM:** `neighbour`\n> 📥 **TO:** `here`\n> **Action:** review\n\n# A lesson about examples\n\nThe body keeps its trailing spaces   \n> and a quote of its own\nand no newline at the end' > "$IN_SRC"
IN_OUT="$FX/gaps/alpha/comms/2026-12-01-rule-example-in.md"; rm -f "$IN_OUT"
OUT=$(cd "$FX" && TZ=America/New_York python3 "$NEW" --project-root "$FX" --in "$IN_SRC" --track gaps/alpha 2>&1); rc=$?
expect_exit "RED: a letter from the store is filed ⇒ exit 0" 0 "$rc"
expect_says "…under the letter's own date on this machine's calendar, not UTC's" "$OUT" "gaps/alpha/comms/2026-12-01-rule-example-in.md"
if python3 - "$IN_SRC" "$IN_OUT" <<'PY'
import sys
src = open(sys.argv[1], encoding="utf-8", newline="").read()
out = open(sys.argv[2], encoding="utf-8", newline="").read()
body = src[src.index("# A lesson"):]
sys.exit(0 if out.endswith(body) and "FROM:" not in out and "status: done" not in out else 1)
PY
then ok "…the body byte for byte, the envelope and the banner left out"; else bad "…the body byte for byte, the envelope and the banner left out" "$(cat "$IN_OUT" 2>/dev/null)"; fi
expect_says "…under a heading that says where it came from" "$(cat "$IN_OUT" 2>/dev/null)" "# ← neighbour"
expect_says "…and what it answers" "$(cat "$IN_OUT" 2>/dev/null)" "reply-to: here/earlier-ask"
run_skip "$IN_OUT"; rc=$?
expect_exit "GREEN: the filed letter is no draft, and the linter leaves it be ⇒ exit 0" 0 "$rc"
OUT=$(cd "$FX" && TZ=America/New_York python3 "$NEW" --project-root "$FX" --in "$IN_SRC" --track gaps/alpha 2>&1); rc=$?
expect_exit "RED: filed twice — never overwritten ⇒ exit 1" 1 "$rc"
printf 'From: a@example.com\nSubject: hi\n\nbody\n' > "$TMP/mail.eml"
OUT=$(cd "$FX" && python3 "$NEW" --project-root "$FX" --in "$TMP/mail.eml" --track gaps/alpha 2>&1); rc=$?
expect_exit "RED: a mail file is not taken here ⇒ exit 1" 1 "$rc"
expect_says "…and the way for mail is named" "$OUT" "Incoming mail"
mkdir -p "$FX/agents-mail"
OUT=$(cd "$FX" && TZ=America/New_York python3 "$NEW" --project-root "$FX" --in "$IN_SRC" --dir agents-mail 2>&1); rc=$?
expect_exit "GREEN: a project's own folder for agents' letters ⇒ exit 0" 0 "$rc"
expect_says "…the file lands there" "$OUT" "agents-mail/2026-12-01-rule-example-in.md"
OUT=$(cd "$FX" && python3 "$NEW" --project-root "$FX" --channel email 2>&1); rc=$?
expect_exit "RED: a draft still needs --to and --track ⇒ exit 2" 2 "$rc"
rm -rf "$IN_OUT" "$FX/agents-mail" "$IN_SRC" "$TMP/mail.eml"
rm -f "$FX/.claude/vdm-plugins.json" "$FX"/gaps/alpha/comms/"$TODAY"-*-out.md

echo ""
echo "== register: the project's default, the letter's own when it differs =="
# Owner, 2026-09-28: three profiles (volunteer / executor / peer); the project
# declares its usual reader, a letter to someone else says so in `register:`.
printf '{\n  "comms": {\n    "register": "volunteer"\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
SC="$FX/gaps/alpha/comms/$TODAY-dana-out.md"; rm -f "$SC"
run_new --channel telegram --to dana --track gaps/alpha
expect_says "RED: the scaffold writes the project's register into the letter" "$(cat "$SC" 2>/dev/null)" "register: volunteer"
printf -- '---\ndraft: true\nchannel: email\nregister: friend\n---\n\n**Subject**: x\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: an unknown register in a draft ⇒ exit 1" 1 "$rc"
expect_says "…and the known ones are named" "$OUT" "volunteer, executor, peer, arbiter"
printf -- '---\ndraft: true\nchannel: email\nregister: arbiter\n---\n\n**Subject**: x\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: arbiter is a known register ⇒ exit 0" 0 "$rc"
printf -- '---\ndraft: true\nchannel: email\nregister: peer\n---\n\n**Subject**: x\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "GREEN: a letter overriding the project's register ⇒ exit 0" 0 "$rc"
printf '{\n  "comms": {\n    "register": "boss"\n  }\n}\n' > "$FX/.claude/vdm-plugins.json"
printf -- '---\ndraft: true\nchannel: email\n---\n\n**Subject**: x\n\nHi.\n' > "$LF"
run_skip "$LF"; rc=$?
expect_exit "RED: an unknown comms.register is reported on the draft it governs ⇒ exit 1" 1 "$rc"
expect_says "…naming the key" "$OUT" "comms.register"
rm -f "$FX/.claude/vdm-plugins.json" "$LF" "$SC"

echo ""
echo "== a draft's outgoing text, hard-wrapped =="
# A paragraph wrapped at ~70 columns looks right wherever Markdown is rendered and
# arrives broken mid-sentence in mail, SMS or a chat: those keep every line break
# (crystal outgoing-text-unwrapped). Checked for a draft that declares a channel
# whose receiver does not render Markdown, in the text after the separator.
UNWRAP="${COMMS_UNWRAP_BIN:-$P/scripts/comms-unwrap.py}"
UW="$FX/gaps/alpha/comms/2026-10-14-unwrap-out.md"
W1="We have moved the meeting to Thursday because the room on Tuesday was"
W2="booked by another team, and the projector there does not work either,"
W3="so please bring your laptop and the printed agenda if you can manage."
# draft_text <channel> <line>... — the text starts at line 10, after the separator.
draft_text() { local ch="$1"; shift; { printf -- '---\ndraft: true\nchannel: %s\n---\n\n> to: the parents\n\n---\n\n' "$ch"; printf '%s\n' "$@"; } > "$UW"; }
draft_text sms "$W1" "$W2" "$W3"
run_skip "$UW"; rc=$?
expect_exit "RED: an sms draft with a wrapped paragraph ⇒ exit 1" 1 "$rc"
expect_says "…names its lines in the file" "$OUT" "at L10–12"
expect_says "…and the command that joins this file" "$OUT" "comms-unwrap.py --fix $UW"
expect_says "…and the way out for a channel whose receiver joins the lines" "$OUT" "name the channel in comms.markdown-channels"
OUT=$(payload Write "$UW" "x" | (cd "$FX" && bash "$LINTSH" --hook) 2>&1); rc=$?
expect_exit "HOOK: it comes back at write time (exit 2)" 2 "$rc"
expect_says "HOOK: …with the finding" "$OUT" "hard-wrapped paragraph"
OUT=$(python3 "$UNWRAP" --fix "$UW" 2>&1); rc=$?
expect_exit "RED: the named command joins it ⇒ exit 0" 0 "$rc"
expect_says "…one paragraph, one line" "$(sed -n 10p "$UW")" "$W1 $W2 $W3"
expect_says "…and the header above the separator is as it was" "$(sed -n 6p "$UW")" "> to: the parents"
run_skip "$UW"; rc=$?
expect_exit "GREEN: the joined draft is clean ⇒ exit 0" 0 "$rc"
OUT=$(python3 "$UNWRAP" --fix "$UW" 2>&1); rc=$?
expect_exit "GREEN: a second --fix finds nothing ⇒ exit 0" 0 "$rc"

{ printf -- '---\ndraft: true\nchannel: sms\n---\n\n%s\n%s\n%s\n' "$W1" "$W2" "$W3"; } > "$UW"
run_skip "$UW"; rc=$?
expect_exit "RED: with no separator the whole body is what is sent ⇒ exit 1" 1 "$rc"
{ printf -- '---\ndraft: true\nchannel: sms\n---\n\n%s\n%s\n%s\n\n---\n\nSee you on Thursday.\n' "$W1" "$W2" "$W3"; } > "$UW"
run_skip "$UW"; rc=$?
expect_exit "GREEN: wrapped notes above the separator stay ours, they are not sent ⇒ exit 0" 0 "$rc"
draft_text intercom "$W1" "$W2" "$W3"
run_skip "$UW"; rc=$?
expect_exit "GREEN: intercom renders Markdown ⇒ exit 0" 0 "$rc"
# GitLab's own Markdown endpoint joined the lines (the access layer, 2026-10-14);
# mail and a chat showed the break, so they stay checked.
draft_text gitlab "$W1" "$W2" "$W3"
run_skip "$UW"; rc=$?
expect_exit "GREEN: GitLab joins the lines, by default ⇒ exit 0" 0 "$rc"
draft_text zulip "$W1" "$W2" "$W3"
run_skip "$UW"; rc=$?
expect_exit "RED: a chat that showed the break is checked ⇒ exit 1" 1 "$rc"
{ printf -- '---\nsent: 2026-10-01\nchannel: sms\n---\n\n> to: the parents\n\n---\n\n'; printf '%s\n' "$W1" "$W2" "$W3"; } > "$UW"
run_skip "$UW"; rc=$?
expect_exit "GREEN: a letter already sent is history ⇒ exit 0" 0 "$rc"

mkdir -p "$FX/.claude"
printf '{"comms": {"markdown-channels": ["Wiki"]}}\n' > "$FX/.claude/vdm-plugins.json"
draft_text wiki "$W1" "$W2" "$W3"
run_skip "$UW"; rc=$?
expect_exit "GREEN: a channel the project names as Markdown is not checked, read by its first word ⇒ exit 0" 0 "$rc"
draft_text intercom "$W1" "$W2" "$W3"
run_skip "$UW"; rc=$?
expect_exit "GREEN: …and intercom stays one: the project's list is added to the default ⇒ exit 0" 0 "$rc"
draft_text gitlab "$W1" "$W2" "$W3"
run_skip "$UW"; rc=$?
expect_exit "GREEN: …and so does gitlab ⇒ exit 0" 0 "$rc"
draft_text sms "$W1" "$W2" "$W3"
run_skip "$UW"; rc=$?
expect_exit "RED: …while sms is still checked ⇒ exit 1" 1 "$rc"
printf '{"comms": {"markdown-channels": "wiki"}}\n' > "$FX/.claude/vdm-plugins.json"
run_skip "$UW"; rc=$?
expect_exit "RED: markdown-channels as a string ⇒ exit 1" 1 "$rc"
expect_says "…says it is a list" "$OUT" "is a list of channels"
rm -f "$FX/.claude/vdm-plugins.json"

# The five classes of false findings met on a live tree (2026-10-07), and two
# more met on the letters of three projects (2026-10-14). Each pair of lines is
# 55–125 characters, within the spread, the first ending mid-sentence: what a
# wrap looks like to the band alone.
uw_quiet() { draft_text chat "$2" "$3"; run_skip "$UW"; rc=$?; expect_exit "GREEN: $1 ⇒ exit 0" 0 "$rc"; }
uw_quiet "class 1, a heading and the line under it" \
  "## The meeting moved to Thursday and the room changed as well" "$W1"
uw_quiet "class 2, checklist lines with no list marker" \
  "[x] PROJ-123 the export to the archive runs every night at two and" \
  "[ ] PROJ-124 the import from the archive still needs a manual start"
uw_quiet "class 3, label: value lines without bold" \
  "Now: the client enters the number by hand and the portal checks it" \
  "Goal: the client picks the number from the list kept in the profile"
uw_quiet "class 4, identifiers one per line without a fence" \
  "auth_login_success_total counts every login that ended with a token" \
  "auth_login_failure_total counts every login that ended without one"
uw_quiet "class 5, a first line that ends with a link" \
  "Here is the task for the change in the profile: https://example.com/PROJ-45" \
  "Is anything needed from me so that it gets into the next plan?"
uw_quiet "a bold label whose colon stands inside the emphasis" \
  "**The table is a link, keep no copy of it, there is one source:**" \
  "\`/srv/records/summer-camp/participation-final-table-for-the-troop.csv\`"
uw_quiet "a line that ends with an arrow before its example" \
  "For example, the body with two paragraphs and a signature becomes →" \
  "\`<div dir=\"ltr\">Hi,<br><br>Thanks for registering.<br><br>Thanks</div>\`"

# The fix keeps the structure, not only the words. Joining with a space keeps
# the text identical by construction, so that invariant could never see a
# heading or a checklist swallowed — the way --fix broke both on 2026-10-07.
OUT=$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import comms_unwrap as u
lines = ["# A heading", "and the line that would be glued to it", ""]
try:
    u.unwrap(lines, [[(0, lines[0]), (1, lines[1])]]); print("written")
except u.Refused as exc:
    print("refused: %s" % exc)' "$P/scripts" 2>&1)
expect_says "RED: a join that would swallow a heading is refused, whatever grouped it" "$OUT" "refused: a heading"
OUT=$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import comms_unwrap as u
lines = ["[x] PROJ-1 the export runs every night", "[ ] PROJ-2 the import needs a start", ""]
try:
    u.unwrap(lines, [[(0, lines[0]), (1, lines[1])]]); print("written")
except u.Refused as exc:
    print("refused: %s" % exc)' "$P/scripts" 2>&1)
expect_says "RED: …and so is one that would merge two checklist items" "$OUT" "refused: a list item"
draft_text sms "$W1" "2FA: the codes go to the number kept in the table of connected phones"
cp "$UW" "$TMP/uw-before.md"
OUT=$(python3 "$UNWRAP" --fix "$UW" 2>&1); rc=$?
expect_exit "RED: a label that detection does not know refuses the fix ⇒ exit 2" 2 "$rc"
expect_says "…says it was not written" "$OUT" "not written"
if cmp -s "$UW" "$TMP/uw-before.md"; then ok "…and the file is as it was"; else bad "…and the file is as it was" "the refused fix changed the file"; fi
rm -f "$UW" "$TMP/uw-before.md"

echo ""
echo "== markup below the separator that the channel does not show =="
# Field report (2026-11-12): a letter went to Drafts with headings and Markdown
# links in it, and the linter had said `ok`. What a channel shows is a set, not
# yes or no (crystal `outgoing-text-markup`, DL #3): mail built by the access
# layer shows bold, italics, web links, highlight and colour; Telegram nothing.
MK="$TMP/mk"; mkdir -p "$MK/.git" "$MK/.claude" "$MK/gaps/alpha/comms"
MKF="$MK/gaps/alpha/comms/2026-11-12-plan-out.md"
# mk_draft <channel> <line>... — the text starts at line 12, after the separator.
mk_draft() { local ch="$1"; shift; { printf -- '---\ndraft: true\nchannel: %s\n---\n\n# → Anna\n**Subject**: Plan\n> `notes.md`, [ours](notes.md)\n\n---\n\n' "$ch"; printf '%s\n' "$@"; } > "$MKF"; }
mk_lint() { OUT=$(cd "$MK" && COMMS_TODAY="$TODAY" python3 "$LINT" --project-root "$MK" "$MKF" 2>&1); return $?; }
mk_red() { # mk_red <name> <channel> <what the finding names> <line>...
  local name="$1" ch="$2" says="$3"; shift 3
  mk_draft "$ch" "$@"; mk_lint; local rc=$?
  expect_exit "RED: $ch: $name ⇒ exit 1" 1 "$rc"
  expect_says "…named with its line" "$OUT" "$says"
}
mk_green() { # mk_green <name> <channel> <line>...
  local name="$1" ch="$2"; shift 2
  mk_draft "$ch" "$@"; mk_lint; local rc=$?
  expect_exit "GREEN: $ch: $name ⇒ exit 0" 0 "$rc"
}
BT='`'
mk_red   "a heading"                        email "heading \`#\` at L12" "# Goal" "" "We meet on Friday."
expect_says "…and how to write it for this channel" "$OUT" "a bold line of its own"
expect_says "…with the way out for a channel that renders Markdown" "$OUT" "comms.markdown-channels"
mk_red   "inline code"                      email "backquotes at L13" "Hello," "Run ${BT}make all${BT} first."
mk_red   "a fenced block, named once"       email "backquotes at L12" "${BT}${BT}${BT}sh" "# a comment, not a heading" "${BT}${BT}${BT}"
expect_not_says "…what is inside the fence is not judged on its own" "$OUT" "heading"
mk_red   "a link to a file"                 email "not to a web address at L12" "See [the plan](plan.md)."
mk_red   "a mailto link"                    email "not to a web address at L12" "Write to [Anna](mailto:anna@example.com)."
mk_red   "a web link the mail does not read (brackets in the address)" email "not to a web address at L12" "See [the page](https://example.com/a_(b))."
mk_red   "a wikilink"                       email "wikilink at L12" "See [[notes/plan|the plan]]."
mk_red   "a tag mail does not take"         email "HTML tag at L12" "<div>Important</div>"
mk_red   "a colour tag with no pair"        email "HTML tag at L12" "<mark>Important"
mk_green "bold and italics"                 email "**Goal**" "" "We meet on *Friday*, ***really***."
mk_green "a web link, its underscores and all" email "See [the plan](https://example.com/__plan__/a_b_c#top)."
mk_green "highlight and paired colour tags" email "==Important== and <mark>this</mark>, <span style=\"color: red\">that</span>."
mk_green "an Obsidian block id and a comment, which the mail drops" email "We meet on Friday. ^when" "" "<!-- # not sent, ${BT}either${BT} -->"
mk_green "signs that are no markup"         email "It is 5 * 3, a == b, #1 in the list, price*, <anna@example.com>." "- one" "- two" "2 < 3 > 1, the <title> of the page"
mk_green "\`Mail\` is email under another name" Mail "**Goal**"
mk_red   "\`Mail\` is email under another name" Mail "heading \`#\` at L12" "## Goal"
mk_red   "bold"                             telegram "bold or italics at L12" "**Goal**"
mk_red   "italics"                          telegram "bold or italics at L12" "We meet on *Friday*."
mk_red   "a web link"                       telegram "link at L12" "See [the plan](https://example.com/plan)."
mk_red   "highlight"                        telegram "highlight at L12" "==Important=="
mk_red   "a heading"                        telegram "heading \`#\` at L12" "# Goal"
mk_green "plain text and a bare address"    telegram "See https://example.com/__plan__/a?x=_b_&y=1 — 5 * 3." "- one"
mk_green "\`## Message N\` marks where one message ends and is not pasted" telegram "## Message 1" "" "Hello" "" "## Сообщение 2" "" "Bye"
mk_red   "bold"                             sms "bold or italics at L12" "**Goal**"
mk_red   "double underscores"               zulip "underscores at L12" "This is __important__."
mk_green "the rest of Markdown"             zulip "# Goal" "**bold** *it* ~~no~~ [a](b.md) ${BT}x${BT}"
mk_green "Markdown is rendered"             intercom "# Goal" "**bold** [a](b.md) ${BT}x${BT} __u__"
mk_green "what the channel shows is not known — nothing is claimed" jira "# Goal" "**bold** ${BT}x${BT}"
printf '{"comms": {"markdown-channels": ["email"]}}\n' > "$MK/.claude/vdm-plugins.json"
mk_green "a project whose mail renders Markdown says so" email "# Goal" "${BT}x${BT}"
rm -f "$MK/.claude/vdm-plugins.json"
mk_draft email "# Goal" "text" "## Data"; mk_lint
expect_says "several lines of one kind are named together" "$OUT" "at L12, L14"
{ printf -- '---\ndraft: true\nchannel: telegram\n---\n\n**Goal**\n'; } > "$MKF"; mk_lint; rc=$?
expect_exit "RED: no separator — the whole body goes out and is checked ⇒ exit 1" 1 "$rc"
{ printf -- '---\ndraft: true\nchannel: telegram\n---\n\n# → Anna\n**Subject**: Plan\n> `notes.md`\n\nHello\n'; } > "$MKF"; mk_lint; rc=$?
expect_exit "GREEN: the header of a draft with no separator is ours, not the text's ⇒ exit 0" 0 "$rc"
{ printf -- '---\ndraft: true\nchannel: telegram\n---\n\n# → Anna\n> `notes.md`\n\n**Hello**\n'; } > "$MKF"; mk_lint; rc=$?
expect_exit "RED: …and the text under it is checked ⇒ exit 1" 1 "$rc"
expect_says "…at its own line" "$OUT" "bold or italics at L9"
{ printf -- '---\nsent: 2026-11-12\nchannel: telegram\n---\n\n---\n\n**Goal**\n'; } > "$MKF"; mk_lint; rc=$?
expect_exit "GREEN: a letter already sent is history ⇒ exit 0" 0 "$rc"
mk_draft email "# Goal"
OUT=$(payload Write "$MKF" "x" | (cd "$MK" && bash "$LINTSH" --hook) 2>&1); rc=$?
expect_exit "HOOK: it comes back at write time (exit 2)" 2 "$rc"
OUT=$(python3 "$P/scripts/comms_checklist.py" --project-root "$MK" 2>&1)
expect_says "the checklist at a draft's birth says what mail shows" "$OUT" "a heading is a bold line, not \`#\`"
# «@Иван Петров» in a group chat went out as plain text and notified nobody (crystal `letters-chat-mention`).
expect_says "…and how a group chat mentions the addressee: Telegram" "$OUT" "\`@username\` or the tool's mention field in Telegram"
expect_says "…and Zulip" "$OUT" "\`@**Full Name**\` in Zulip"
OUT=$(python3 "$LINT" --print-contract --project-root "$MK" 2>&1)
expect_says "--print-contract names the check" "$OUT" "markup the channel does not show"
# A pasted log or a data URL: thousands of unpaired signs on one line. With no
# bound on a pair each sign read on to the end of the line — 20 s and more a
# case, past the hook's 30 s timeout. CPU time, so a loaded machine does not lie.
OUT=$(python3 -c 'import sys, time; sys.path.insert(0, sys.argv[1]); import comms_markup as m
for name, unit, n in (("asterisks", " **a", 20000), ("spaces", " ", 20000), ("comments", "<!--", 40000)):
    t = time.process_time(); m.findings([unit * n], 0, 1, "telegram"); t = time.process_time() - t
    print("%s: %s" % (name, "fast" if t < 8 else "slow, %.1f s" % t))' "$P/scripts" 2>&1)
for what in asterisks spaces comments; do expect_says "a long line of unpaired $what is read within the hook's time" "$OUT" "$what: fast"; done
rm -rf "$MK"

echo ""
echo "== a mail that greets one person, with more in To =="
# Field case (2026-11-11): the text spoke to one participant of a thread, `to:`
# held two, and the owner moved the second to copy by hand. To is whoever the
# text asks (owner, 2026-11-06; crystal `letters-to-cc-by-ask`).
SD="$TMP/sides"; mkdir -p "$SD/.git" "$SD/.claude" "$SD/gaps/alpha/comms"
SDF="$SD/gaps/alpha/comms/2026-11-12-plan-out.md"
# sd <channel> <frontmatter lines> <header line> <text line>... — a draft, linted into $OUT.
sd() { local ch="$1" fm="$2" hd="$3"; shift 3
  { printf -- '---\ndraft: true\nchannel: %s\n%s\n---\n\n# → Иван\n**Subject**: Plan\n%s\n\n---\n\n' "$ch" "$fm" "$hd"; printf '%s\n' "$@"; } > "$SDF"
  OUT=$(cd "$SD" && COMMS_TODAY="$TODAY" python3 "$LINT" --project-root "$SD" "$SDF" 2>&1); rc=$?; }
TWO='to: [anna@example.com, petr@example.com]'
W_TO="the text speaks to one person"
sd email "$TWO" "" "Иван, завёл PROJ-123 — посмотри, пожалуйста."
expect_says "RED: one person greeted, two in To: named" "$OUT" "$W_TO («Иван»), and To holds 2"
expect_exit "…as a warning, not a refusal" 0 "$rc"
sd email $'to:\n  - anna-petrova\n  - john-doe\n  - jane-roe' "" "Hi Anna," "" "Could you look at PROJ-123?"
expect_says "RED: …slugs in a block list, an English greeting" "$OUT" "(«Anna»), and To holds 3"
sd mail "$TWO" "" "Иван, добрый день!" "" "Подскажите, пожалуйста, срок. Отлично, что вход заработал."
expect_says "RED: …an imperative or an adverb before a comma is nobody's name" "$OUT" "$W_TO"
quiet_to() { local name="$1"; shift; sd "$@"; expect_not_says "GREEN: $name" "$OUT" "$W_TO"; }
quiet_to "one person in To"                        email "to: anna@example.com" "" "Иван, посмотри, пожалуйста."
quiet_to "two boxes of one person"                 email "to: [anna@example.com, anna@example.org]" "" "Иван, посмотри, пожалуйста."
quiet_to "the second person is asked in the text"  email "$TWO" "" "Иван, привет!" "" "Срок знаю." "" "Пётр, подскажи, пожалуйста, адрес."
quiet_to "two names in the greeting"               email "$TWO" "" "Hi Anna and Peter," "" "The plan is attached."
quiet_to "…through a comma"                        email "$TWO" "" "Иван, Пётр, добрый день!"
quiet_to "a group in the greeting"                 email "$TWO" "" "Иван, коллеги, привет!"
quiet_to "no greeting at all"                      email "$TWO" "" "Перенесли на пятницу."
quiet_to "To is wider on purpose, with the reason" email "$TWO"$'\nasks: "none — a letter to both parents"' "" "Иван, посмотри, пожалуйста."
quiet_to "a channel with no copy"                  telegram "$TWO" "" "Иван, посмотри, пожалуйста."
sd email "$TWO"$'\nasks:' "" "Иван, посмотри, пожалуйста."
expect_says "RED: an empty \`asks:\` is no reason" "$OUT" "$W_TO"
sd email "$TWO" "> Иван, письмо к вам обоим." "Перенесли на пятницу."
expect_not_says "GREEN: a greeting in our own notes above the separator" "$OUT" "$W_TO"
sd email "$TWO" "" "Иван, посмотри, пожалуйста."
sed -e 's/^draft: true/sent: 2026-11-12/' "$SDF" > "$SDF.t" && mv "$SDF.t" "$SDF"
OUT=$(cd "$SD" && COMMS_TODAY="$TODAY" python3 "$LINT" --project-root "$SD" "$SDF" 2>&1)
expect_not_says "GREEN: a letter already sent is history" "$OUT" "$W_TO"
OUT=$(python3 "$LINT" --print-contract --project-root "$SD" 2>&1)
expect_says "--print-contract names the check" "$OUT" "email that greets one person"
OUT=$(python3 "$P/scripts/comms_checklist.py" --project-root "$SD" 2>&1)
expect_says "RED: the checklist says who is in To" "$OUT" "To is whoever the text asks"

echo "== a \"we\" that may be the owner and their agent =="
# Field case (2026-12-02): «от нас два вопроса» — the owner and the agent had
# put them together; to the reader "we" was the group they are in themselves.
# Any «мы» is not a finding: 130 letters measured, nearly all lawful (crystal
# `letters-sides-by-name`).
W_WE="who is this «мы»"
sd telegram "to: petr-ivanov" "" "Пётр, к пятнице от нас два вопроса."
expect_says "RED: questions «от нас»" "$OUT" "«от нас два вопроса» — $W_WE"
expect_exit "…as a warning, not a refusal" 0 "$rc"
sd email "to: anna@example.com" "" "Срок хранения мы в описании не нашли."
expect_says "RED: «мы … не нашли», a mail, two words between" "$OUT" "«мы в описании не нашли»"
sd email "to: anna@example.com" "" "Мы бы закрыли задачу."
expect_says "RED: «мы бы», a promise for nobody" "$OUT" "«Мы бы»"
quiet_we() { local name="$1"; shift; sd "$@"; expect_not_says "GREEN: $name" "$OUT" "$W_WE"; }
quiet_we "a system's, a team's or a family's «мы»" telegram "to: x" "" "У нас на dev метод уже есть, мы выкатим его в среду. Наша часть готова."
quiet_we "«от нас» with no question"               telegram "to: x" "" "От нас нужен перевыпуск ключа."
quiet_we "a > quote"                               telegram "to: x" "" "Отвечаю на это:" "> от нас два вопроса"
quiet_we "words in quotation marks"                email "to: x" "" "Вы писали «мы не нашли» — уже нашлось."
quiet_we "our own notes above the separator"       telegram "to: x" "> мы не нашли у себя, от нас два вопроса" "Подскажи срок."
quiet_we "the header says who «мы» is"             telegram "to: x" "**«Мы» — это:** команда входа, Пётр в неё не входит" "От нас два вопроса."
quiet_we "a letter to an agent"                    intercom "to: x" "" "От нас два вопроса."
sd telegram "to: x" "**«Мы» — это:**" "От нас два вопроса."
expect_says "RED: an empty line about «мы» answers nothing" "$OUT" "$W_WE"
OUT=$(printf '{"tool_name":"Write","tool_input":{"file_path":"%s"}}' "$SDF" | CLAUDE_PROJECT_DIR="$SD" bash "$P/scripts/comms-lint.sh" --hook 2>/dev/null)
expect_says "HOOK: the warning reaches the session as context" "$OUT" "additionalContext"
expect_says "…with the word it found" "$OUT" "От нас два вопроса"
OUT=$(python3 "$P/scripts/comms_checklist.py" --project-root "$SD" 2>&1)
expect_says "RED: the checklist: a side goes by its name" "$OUT" "between teams a side goes by its name"

OUT=$(python3 -c 'import sys, time; sys.path.insert(0, sys.argv[1]); import comms_sides as m
for name, unit, n in (("names", "Anna ", 40000), ("comments", "<!--", 40000), ("quotes", "\"«", 40000)):
    t = time.process_time(); m.extra_recipients("Anna, hi. " + unit * n, ["a", "b"]); m.unowned_we(unit * n, []); t = time.process_time() - t
    print("%s: %s" % (name, "fast" if t < 8 else "slow, %.1f s" % t))' "$P/scripts" 2>&1)
for what in names comments quotes; do expect_says "a long line of $what is read within the hook's time" "$OUT" "$what: fast"; done
rm -rf "$SD"

echo ""
echo "== an outgoing draft declared outside comms/ =="
# Field case, 2026-09-25 (hq): a board post for two outside readers lived a
# day in a working file of its track, and no tool saw it — every one of them
# recognised outgoing text by the folder. `channel:` makes it a letter by its own
# word; outside comms/ the draft guard and pending still cannot see it, so the
# linter says so at the one moment it costs nothing.
GR="$FX/gaps/alpha/grill.md"
printf -- '---\ndraft: true\nchannel: board\n---\n\n> for the security team\n\n---\n\nText.\n' > "$GR"
run_skip "$GR"; rc=$?
expect_exit "RED: channel + draft outside comms/ ⇒ exit 1" 1 "$rc"
expect_says "…names why it matters" "$OUT" "outside comms/"
OUT=$(payload Write "$GR" "x" | (cd "$FX" && bash "$LINTSH" --hook) 2>&1); rc=$?
expect_exit "HOOK: comes back as feedback at write time (exit 2)" 2 "$rc"
expect_says "HOOK: …headed as a letter" "$OUT" "this outgoing letter does not meet the contract"
printf -- '---\nsent: false\nchannel: board\n---\n\n> for the security team\n\n---\n\nText.\n' > "$GR"
run_skip "$GR"; rc=$?
expect_exit "RED: channel + sent: false outside comms/ ⇒ exit 1 — the same draft, marked the other way" 1 "$rc"
printf -- '---\nchannel: board\n---\n\nPublished notes.\n' > "$GR"
run_skip "$GR"; rc=$?
expect_exit "GREEN: a channel without draft: true outside comms/ ⇒ exit 0" 0 "$rc"
rm -f "$GR"

# PostToolUse runs after the write, so the file is on disk — as it is here.
printf -- '---\ndraft: true\nchannel: board\n---\n\nText.\n' > "$GR"
gr_payload=$(payload Write "$GR" "$(cat "$GR")")
OUT=$(printf '%s' "$gr_payload" | env -i HOME="$HOME" LC_ALL=C PATH="$FARM" \
      bash -c "bash '$LINTSH' --hook" 2>&1); rc=$?
expect_exit "RED: a declared letter written without python3 ⇒ NOT CHECKED, exit 2" 2 "$rc"
expect_says "…it says NOT CHECKED" "$OUT" "NOT CHECKED"
EML_GUARD="$P/scripts/comms-eml-guard.sh"
# An Edit carries no frontmatter; the file on disk has to be the witness.
ed_payload=$(python3 -c 'import json,sys; print(json.dumps({"tool_name":"Edit","tool_input":{"file_path":sys.argv[1],"old_string":"Text.","new_string":"More."}}))' "$GR")
OUT=$(printf '%s' "$ed_payload" | env -i HOME="$HOME" LC_ALL=C PATH="$FARM" \
      bash -c "bash '$LINTSH' --hook" 2>&1); rc=$?
if [ -n "$JQ" ]; then
  expect_exit "RED: an Edit of a declared letter without python3 ⇒ exit 2 (the file is read)" 2 "$rc"
else
  ok "SKIP: an Edit without python3 needs jq to learn the path — none on this machine"
fi
rm -f "$GR"

echo ""
echo "== the raw .eml stays out of comms/ and meetings/ =="
# Owner's rule, 2026-09-25, for every project: the letter's text goes to
# comms/*-in.md, the attachments that matter to comms/attachments/, the raw .eml
# stays in the mail system. The files arrive by `cp` in Bash as often as by
# Write, so both are read. Territory only (workitem DL #5): a mail-parser repo's
# fixtures are legitimately .eml, and the plugin is installed everywhere.
bash_payload() { # bash_payload <command> [cwd]
  python3 - "$1" "${2:-$FX}" <<'PY'
import json, sys
print(json.dumps({"tool_name": "Bash", "tool_input": {"command": sys.argv[1]}, "cwd": sys.argv[2]}))
PY
}
eml_run() { OUT=$(printf '%s' "$1" | (cd "$FX" && CLAUDE_PROJECT_DIR="$FX" bash "$EML_GUARD") 2>&1); return $?; }
mkdir -p "$FX/gaps/alpha/comms/attachments" "$FX/tests/fixtures" "$FX/meetings/$PAST-mail"
printf 'From: a\n\nbody\n' > "$TMP/letter.eml"

eml_run "$(payload Write "$FX/gaps/alpha/comms/attachments/letter.eml" "raw")"; rc=$?
expect_exit "RED: Write of an .eml into comms/attachments/ ⇒ exit 2" 2 "$rc"
expect_says "…says what goes where instead" "$OUT" "comms/<date>-<slug>-in.md"
eml_run "$(bash_payload "cp '$TMP/letter.eml' gaps/alpha/comms/attachments/")"; rc=$?
expect_exit "RED: cp of an .eml into a comms/ directory ⇒ exit 2" 2 "$rc"
expect_says "…names where it would have landed" "$OUT" "gaps/alpha/comms/attachments/letter.eml"
eml_run "$(bash_payload "mv \"$TMP/letter.eml\" \"meetings/$PAST-mail/\"")"; rc=$?
expect_exit "RED: mv of an .eml into the meetings tree ⇒ exit 2" 2 "$rc"
eml_run "$(bash_payload "cd gaps/alpha && cp '$TMP/letter.eml' comms/")"; rc=$?
expect_exit "RED: cd is followed along the chain ⇒ exit 2" 2 "$rc"
eml_run "$(bash_payload "cat '$TMP/letter.eml' > gaps/alpha/comms/copy.eml")"; rc=$?
expect_exit "RED: a > redirect into comms/ ⇒ exit 2" 2 "$rc"
eml_run "$(bash_payload "curl -sS -o gaps/alpha/comms/attachments/x.eml https://example.org/x.eml")"; rc=$?
expect_exit "RED: curl -o into comms/ ⇒ exit 2" 2 "$rc"
eml_run "$(bash_payload "cp -t gaps/alpha/comms/attachments '$TMP/letter.eml'")"; rc=$?
expect_exit "RED: cp -t <dir> form ⇒ exit 2" 2 "$rc"

eml_run "$(bash_payload "python3 -c 'import email,sys; print(email.message_from_file(open(sys.argv[1])))' '$TMP/letter.eml'")"; rc=$?
expect_exit "GREEN: reading an .eml where it lies ⇒ exit 0" 0 "$rc"
eml_run "$(bash_payload "cp '$TMP/letter.eml' /tmp/")"; rc=$?
expect_exit "GREEN: copying an .eml outside the project ⇒ exit 0" 0 "$rc"
eml_run "$(bash_payload "cp '$TMP/letter.eml' tests/fixtures/")"; rc=$?
expect_exit "GREEN: an .eml fixture outside comms/ and meetings/ ⇒ exit 0" 0 "$rc"
eml_run "$(payload Write "$FX/tests/fixtures/sample.eml" "raw")"; rc=$?
expect_exit "GREEN: Write of an .eml fixture ⇒ exit 0" 0 "$rc"
eml_run "$(bash_payload "git rm gaps/alpha/comms/attachments/old.eml")"; rc=$?
expect_exit "GREEN: removing an .eml — the cleanup — is never blocked" 0 "$rc"
eml_run "$(payload Write "$FX/gaps/alpha/comms/2026-09-25-x-in.md" "the text of the letter")"; rc=$?
expect_exit "GREEN: the letter's text as -in.md ⇒ exit 0" 0 "$rc"
eml_run "$(bash_payload "cp '$TMP/letter.eml' 'gaps/alpha/comms/attachments/letter.eml")"; rc=$?
expect_exit "RED: unbalanced quotes near comms/ ⇒ NOT CHECKED, exit 2" 2 "$rc"
expect_says "…and says so" "$OUT" "NOT CHECKED"
expect_says "RED: …naming what stopped it — the quotes" "$OUT" "quotes do not close"
expect_not_says "RED: …and not sending the reader to install the python3 that just ran" "$OUT" "install python3"

OUT=$(printf '%s' "$(payload Write "$FX/gaps/alpha/comms/attachments/letter.eml" "raw")" | \
      env -i HOME="$HOME" LC_ALL=C PATH="$FARM" bash -c "cd '$FX' && bash '$EML_GUARD'" 2>&1); rc=$?
expect_exit "RED: .eml into comms/ without python3 ⇒ NOT CHECKED, exit 2" 2 "$rc"
expect_says "…and here the way out is python3" "$OUT" "install python3"
BADPY="$TMP/bin-badpy"
mkdir -p "$BADPY"
for f in "$FARM"/*; do ln -sf "$(readlink "$f")" "$BADPY/${f##*/}"; done
printf '#!/bin/sh\necho "Traceback (most recent call last):" >&2\necho "ZeroDivisionError: boom" >&2\nexit 1\n' > "$BADPY/python3"
chmod +x "$BADPY/python3"
OUT=$(printf '%s' "$(payload Write "$FX/gaps/alpha/comms/attachments/letter.eml" "raw")" | \
      env -i HOME="$HOME" LC_ALL=C PATH="$BADPY" bash -c "cd '$FX' && bash '$EML_GUARD'" 2>&1); rc=$?
expect_exit "RED: the guard crashes ⇒ NOT CHECKED, exit 2" 2 "$rc"
expect_says "RED: …and it quotes the crash" "$OUT" "the guard failed (exit 1): ZeroDivisionError: boom"
expect_not_says "RED: …not a python3 that is plainly there" "$OUT" "install python3"
OUT=$(printf '%s' "$(bash_payload "cp '$TMP/letter.eml' tests/fixtures/")" | \
      env -i HOME="$HOME" LC_ALL=C PATH="$FARM" bash -c "cd '$FX' && bash '$EML_GUARD'" 2>&1); rc=$?
expect_exit "GREEN: same broken env, an .eml nowhere near comms/ ⇒ exit 0" 0 "$rc"
OUT=$(printf '%s' "$(bash_payload "ls -la")" | \
      env -i HOME="$HOME" LC_ALL=C PATH="$FARM" bash -c "cd '$FX' && bash '$EML_GUARD'" 2>&1); rc=$?
expect_exit "GREEN: same broken env, a call with no .eml at all ⇒ exit 0" 0 "$rc"

echo ""
echo "== field report 2026-09-26 (program): a heredoc body and a comment are not shell =="
# The call that was blocked: `python3 - <<'PY' … PY`, reading an .eml where it
# lies and writing only the letter's text into comms/*-in.md — what the rule asks
# for. The body is python: an f-string whose subject line says "you're". Read as
# shell, its quotes never close; the guard gave up, said NOT CHECKED and sent the
# reader to install the python3 that had just run. The commands are written to
# files first: a heredoc inside $( ) is where bash 3.2's own parser trips over an
# apostrophe.
cp "$TMP/letter.eml" "$TMP/Court of Honor tomorrow — you're running it.eml"
cat > "$TMP/cmd-field.txt" <<EOF
cd "$FX" && python3 - <<'PY'
import email, pathlib
# 1. the reply, next to the letter of the 23rd
p = "$TMP/Court of Honor tomorrow — you're running it.eml"
m = email.message_from_file(open(p, encoding="utf-8"))
out = pathlib.Path("gaps/alpha/comms/2026-09-24-reply-in.md")
out.write_text(f"""---
subject: "Re: Court of Honor tomorrow — you're running it"
---

**Subject:** Re: Court of Honor tomorrow — you're running it

{m.get_payload()}
""", encoding="utf-8")
PY
ls -la gaps/alpha/comms/2026-09-24-reply-in.md | awk '{print \$5}'
EOF
eml_run "$(bash_payload "$(cat "$TMP/cmd-field.txt")")"; rc=$?
expect_exit "RED: the field call — the letter's text into comms/ from a python heredoc ⇒ exit 0" 0 "$rc"

cat > "$TMP/cmd-raw.txt" <<'EOF'
cat > gaps/alpha/comms/copy.eml <<'MAIL'
From: a

it's the raw letter, byte for byte
MAIL
EOF
eml_run "$(bash_payload "$(cat "$TMP/cmd-raw.txt")")"; rc=$?
expect_exit "…the line that opens a heredoc is still read: > comms/copy.eml ⇒ exit 2" 2 "$rc"
expect_says "RED: …as a verdict that names where it lands, not as NOT CHECKED" "$OUT" "gaps/alpha/comms/copy.eml"

printf 'cat <<-EOF > gaps/alpha/comms/2026-09-24-x-in.md\n\tit%ss only the text of %s\n\tEOF\n' "'" "$TMP/letter.eml" > "$TMP/cmd-dash.txt"
eml_run "$(bash_payload "$(cat "$TMP/cmd-dash.txt")")"; rc=$?
expect_exit "RED: <<- ends at a tab-indented delimiter ⇒ exit 0" 0 "$rc"

# A `<<` that no line closes is not taken for a heredoc — or `$((1<<2))` would
# hide every line after it, and the copy on the next line would pass unread.
printf 'echo $((1<<2))\ncp %s gaps/alpha/comms/\n' "'$TMP/letter.eml'" > "$TMP/cmd-arith.txt"
eml_run "$(bash_payload "$(cat "$TMP/cmd-arith.txt")")"; rc=$?
expect_exit "…a << that no line closes hides nothing after it ⇒ exit 2" 2 "$rc"

printf '# the letter%ss text only — the .eml stays where it lies\npython3 extract.py %s > gaps/alpha/comms/2026-09-24-x-in.md\n' "'" "'$TMP/letter.eml'" > "$TMP/cmd-comment.txt"
eml_run "$(bash_payload "$(cat "$TMP/cmd-comment.txt")")"; rc=$?
expect_exit "RED: a comment with an apostrophe is not shell ⇒ exit 0" 0 "$rc"
eml_run "$(bash_payload "cp '$TMP/letter.eml' tests/fixtures/#1 gaps/alpha/comms/")"; rc=$?
expect_exit "…a # inside a word starts no comment: the copy still lands in comms/ ⇒ exit 2" 2 "$rc"
eml_run "$(bash_payload "cp '$TMP/letter #2.eml' gaps/alpha/comms/")"; rc=$?
expect_exit "…nor does a # inside quotes ⇒ exit 2" 2 "$rc"
expect_says "…as a verdict that names the file, not as NOT CHECKED" "$OUT" "gaps/alpha/comms/letter #2.eml"
# The reading is shared with git-guard since vdm-comms 0.6.4 (lib/shellwords.py),
# and with it came the line continuation: bash joins `co\⏎mms` into `comms`.
printf 'cp %s gaps/alpha/co\\\nmms/\n' "'$TMP/letter.eml'" > "$TMP/cmd-cont.txt"
eml_run "$(bash_payload "$(cat "$TMP/cmd-cont.txt")")"; rc=$?
expect_exit "RED: a line continuation inside a word is joined, as bash joins it ⇒ exit 2" 2 "$rc"

echo ""
echo "== a newline ends a command, as it does for the shell (Sidetrack #19) =="
# The reader took a newline for a space. `cd gaps/alpha⏎cp x.eml comms/` was one
# command to it — `cd` with four arguments — and the copy was never looked at;
# in `cp x.eml gaps/alpha/comms/⏎echo done` the next line became the destination.
printf 'cd gaps/alpha\ncp %s comms/\n' "'$TMP/letter.eml'" > "$TMP/cmd-nl1.txt"
eml_run "$(bash_payload "$(cat "$TMP/cmd-nl1.txt")")"; rc=$?
expect_exit "RED: cd on one line, the copy on the next ⇒ exit 2" 2 "$rc"
printf 'cp %s gaps/alpha/comms/\necho done\n' "'$TMP/letter.eml'" > "$TMP/cmd-nl2.txt"
eml_run "$(bash_payload "$(cat "$TMP/cmd-nl2.txt")")"; rc=$?
expect_exit "RED: the next line does not become the copy's destination ⇒ exit 2" 2 "$rc"

echo ""
echo "== people/: may this project write to a person, and from which address =="
# Owner with echelon, 2026-10-01 (echelon DL #75; vdm-comms-outward-checks DL #2):
# an HQ keeps people/, a hand reads its HQ's from disk; `trust` in a profile says
# who may write, and anyone unmarked counts as careful. Which HQ a hand belongs to
# is the access layer's one record, asked by `<layer> hq <root>` (DL #4, #5).
PEOPLE="${COMMS_PEOPLE_BIN:-$P/scripts/comms-people.py}"
HQ="$TMP/hq"; HAND="$TMP/hand"; STORE="$TMP/store"; BROKEN="$TMP/broken"; OLD="$TMP/old"
LAYER="$TMP/access layer"   # a space, as in the real checkout's path
mkdir -p "$HQ/.git" "$HQ/.claude" "$HQ/crew" "$HAND/.git" "$HAND/.claude" "$STORE/_registry" \
         "$BROKEN/.git" "$BROKEN/people" "$OLD/.git" "$OLD/people" "$LAYER/bin"
# The access layer, found by the role its entry declares. What it answers for
# the hand is the file hq-answer, so one stub serves every case below.
printf '{"identity": "layer", "names": [], "roles": ["access-layer"], "paths": ["%s"]}\n' "$LAYER" > "$STORE/_registry/layer.json"
cat > "$LAYER/bin/layer" <<STUB
#!/bin/sh
[ "\$1" = hq ] || exit 2
case "\$2" in
  '$HAND'|'$HAND'/*) cat '$TMP/hq-answer' ;;
  '$BROKEN') echo "Traceback (most recent call last):" >&2; echo "ValueError: mcp.yaml: head of broken is not a name" >&2; exit 1 ;;
  '$OLD') echo "unknown command: hq" >&2; exit 2 ;;
esac
STUB
chmod +x "$LAYER/bin/layer"
hq_answer() { printf '%s\n' "$1" > "$TMP/hq-answer"; }
printf -- '---\ntrust: team\n---\n# Anna\n' > "$BROKEN/people/anna.md"
cp "$BROKEN/people/anna.md" "$OLD/people/anna.md"
# The HQ keeps its people under a name of its own: the hand must take it from
# the HQ's config, not assume `people/`.
printf '{"comms": {"people-dir": "crew"}}\n' > "$HQ/.claude/vdm-plugins.json"
printf '{"identity": "hq-proj", "aliases": [], "names": ["the hq"], "paths": ["%s/gone", "%s"]}\n' "$TMP" "$HQ" > "$STORE/_registry/hq-proj.json"
printf -- '---\nslug: anna\ntrust: team\nidentity:\n  jira: anna_k\n---\n# Anna\n' > "$HQ/crew/anna.md"
printf -- '---\ntrust: Peer\naddressed_as:\n  - Boris\n  - Bob\nmail_from:\n  - to: boris@their.example\n    from: Owner <me@ours.example>\n---\n# Boris\n' > "$HQ/crew/boris.md"
printf -- '---\ntrust: carefull\n---\n# Vera — writes to anna_k often\n' > "$HQ/crew/vera.md"
printf -- '---\ntrust: exec\naddressed_as: "Mr. Gleb"   # as he signs\nknows: [payments]\n---\n# Gleb\n' > "$HQ/crew/gleb.md"
printf -- '---\ntrust: top\nconfidential: true\n---\n# Legacy lead\n' > "$HQ/crew/legacy-lead.md"   # the former name of exec
printf '# Dina\n\n**Email**: dina@their.example\nWorks with Al on payments.\n' > "$HQ/crew/dina.md"   # no frontmatter at all
printf -- '---\ntrust: peer\naddressed_as: Egor\nlinks:\n  blocks:\n    - x: 1\nmail_from:\n  - to: e@their.example\n    from: me@ours.example\n---\n# Egor\n' > "$HQ/crew/egor.md"
printf -- '---\ntrust: peer\n---\n# Another Anna\n' > "$HQ/crew/anna-k.md"
printf -- '---\nreports: [anna-k]\n---\n# Lead\n' > "$HQ/crew/lead.md"   # names anna-k in ITS frontmatter
# The suite's ECHELON_BIN is the journal stub; here the layer is found by its role.
run_people() { OUT=$(env -u ECHELON_BIN -u ECHELON_HOME VDM_INTERCOM_ROOT="$STORE" python3 "$PEOPLE" "$@" 2>&1); return $?; }

hq_answer hq-proj
run_people where --project-root "$HAND"; rc=$?
expect_exit "RED: a hand finds its HQ's people: the access layer names the HQ, the intercom directory its checkout ⇒ exit 0" 0 "$rc"
expect_says "…the HQ's own people-dir, past a checkout that is gone" "$OUT" "$HQ/crew"
run_people show anna --project-root "$HAND"; rc=$?
expect_exit "RED: a profile by its file name ⇒ exit 0" 0 "$rc"
expect_says "…its level" "$OUT" "trust: team"
expect_says "…and the hand writes to team itself" "$OUT" "hand of \`hq-proj\`: write it yourself"
expect_not_says "GREEN: no \`addressed_as:\` — no form of address is printed, none guessed from the title" "$OUT" "addressed_as"
run_people show anna_k --project-root "$HAND"; rc=$?
expect_exit "RED: a profile by the login a hand meets in its ticket ⇒ exit 0" 0 "$rc"
expect_says "…the one whose frontmatter holds it, though another profile mentions it in prose" "$OUT" "profile: crew/anna.md"
run_people show ANNA_K --project-root "$HAND"; rc=$?
expect_exit "…case does not matter for a login ⇒ exit 0" 0 "$rc"
printf -- '---\nidentity:\n  jira: anna_k\n---\n# A namesake\n' > "$HQ/crew/anna-2.md"
run_people show anna_k --project-root "$HAND"; rc=$?
expect_exit "RED: one login in two profiles' frontmatter is ambiguous ⇒ exit 3" 3 "$rc"
expect_says "…and both files are named" "$OUT" "crew/anna-2.md"
rm -f "$HQ/crew/anna-2.md"
run_people show boris --project-root "$HAND"; rc=$?
expect_says "RED: a level is read case-blind" "$OUT" "trust: peer"
expect_says "RED: the owner's From pair is printed for the mail" "$OUT" "mail_from: to boris@their.example → from Owner <me@ours.example>"
expect_says "RED: \`addressed_as\` as a list is named, not read as a form" "$OUT" "addressed_as: no line of text"
expect_not_says "…and neither item is printed as the form" "$OUT" "addressed_as: Boris"
run_people show vera --project-root "$HAND"; rc=$?
expect_says "RED: an unknown level reads as careful" "$OUT" "trust: careful"
expect_says "…and names the typo, not just the default" "$OUT" "unknown \`trust: carefull\`"
expect_says "…and a hand does not write to careful: it briefs the HQ" "$OUT" "do not write — brief the HQ"
run_people show gleb --project-root "$HAND"; rc=$?
expect_says "RED: exec goes through the HQ as well" "$OUT" "do not write — brief the HQ"
expect_says "RED: the profile's form of address is printed, its quotes and comment gone" "$OUT" "addressed_as: Mr. Gleb — the form of address in the text"
run_people show legacy-lead --project-root "$HAND"; rc=$?
expect_says "RED: the former \`trust: top\` reads as exec, not as an unknown value" "$OUT" "trust: exec (\`trust: top\` is the former name"
expect_says "…the note names what the profile becomes" "$OUT" "\`trust: exec\` plus \`confidential: true\`"
expect_says "…and a hand still briefs the HQ" "$OUT" "do not write — brief the HQ"
run_people show dina@their.example --project-root "$HAND"; rc=$?
expect_exit "RED: a profile with no frontmatter is found by the address in its body ⇒ exit 0" 0 "$rc"
expect_says "…and, with no trust field, it is careful" "$OUT" "careful (no \`trust:\` in the profile)"
run_people show egor --project-root "$HAND"; rc=$?
expect_says "RED: trust survives frontmatter the reader cannot parse" "$OUT" "trust: peer"
expect_says "…while mail_from there is reported, not guessed" "$OUT" "mail_from unreadable"
expect_says "RED: …and the form of address survives it too" "$OUT" "addressed_as: Egor"
# Crystal `comms-profile-knows`: the rule not to explain a reader's own field was
# there, and nothing in front of the writer said whose field it was.
kn() { printf -- '---\ntrust: peer\n%b---\n# Knows\n' "$1" > "$HQ/crew/knows-x.md"; run_people show knows-x --project-root "$HAND"; rc=$?; }
kn 'knows: [events, first aid]   # his own word\n'
expect_says "RED: what the person knows better than we do is printed, the comment gone" "$OUT" "knows: events, first aid — better than we do"
kn 'knows:\n  - events\n  - first aid\n'
expect_says "RED: …from a dash list" "$OUT" "knows: events, first aid — better"
kn 'knows: events, first aid\n'
expect_says "RED: …and from one line without brackets" "$OUT" "knows: events, first aid — better"
kn 'links:\n  blocks:\n    - x: 1\nknows: [events]\n'
expect_says "RED: a neighbour the reader cannot parse does not take the field with it" "$OUT" "knows: events — better"
kn ''
expect_not_says "GREEN: no field — nothing is printed" "$OUT" "knows:"
for bad in 'knows:\n' 'knows: []\n' 'knows: true\n' 'knows:\n  - area: events\n' 'knows:\n  events: yes\n' 'knows: [events,\n  first aid]\n'; do
  kn "$bad"
  expect_exit "a value that cannot be read ($bad) does not fail the profile ⇒ exit 0" 0 "$rc"
  expect_says "RED: …it is a note" "$OUT" "note: knows"
  expect_says "…the level is as written" "$OUT" "trust: peer —"
  expect_not_says "…and no area is printed" "$OUT" "better than we do"
done
rm -f "$HQ/crew/knows-x.md"
KNS="$(awk '/^- \*\*Do not explain to the reader/{p=1; print; next} /^- /{p=0} p' "$P/skills/letters/SKILL.md" | tr -s ' \n' '  ')"
expect_says "RED: § 5 says what to do with \`knows:\`" "$KNS" "name the goal and ask for their choice: no reasons, minimums or how-to"
expect_says "RED: …and what its absence means" "$KNS" 'No field means "not recorded", not "a beginner"'
# What agents of the owner see in the calendars reaches people by texts no draft goes before
# (docs/tasks/date-check, DL #13): the rule names them, or it reads as one about letters.
HRS="$(awk '/^- \*\*The owner.s time goes out as hours/{p=1; print; next} /^- /{p=0} p' "$P/skills/letters/SKILL.md" | tr -s ' \n' '  ')"
expect_says "RED: § 3 names the texts that are not letters" "$HRS" "a commit message, a file in a repository others can read, the description of a merge request, a reply in a review, a page of a site"
expect_says "RED: …keeps anyone's absence out of a public one" "$HRS" "does not say that somebody is away, the owner or anyone else"
expect_says "RED: …and lets a page name the events it is about" "$HRS" "is not the owner's time"
RVW="$(tr -s ' \n' '  ' < "$P/templates/prompts/letter-review.md")"
expect_says "RED: the second reader reads the field" "$RVW" "\`knows\` (areas they know better than we do)"
expect_says "RED: …and keeps to it in its own replacements" "$RVW" "none in your own replacements either"
run_people show nobody-here --project-root "$HAND"; rc=$?
expect_exit "RED: not in people/ ⇒ exit 2" 2 "$rc"
expect_says "…and counts as careful" "$OUT" "trust: careful"
run_people show anna-k --project-root "$HAND"; rc=$?
expect_exit "GREEN: the file name wins over a token found in another profile ⇒ exit 0" 0 "$rc"
expect_says "…that file" "$OUT" "crew/anna-k.md"
run_people show al --project-root "$HAND"; rc=$?
expect_exit "GREEN: a two-letter search finds nobody rather than everybody ⇒ exit 2" 2 "$rc"

hq_answer "The HQ"
run_people where --project-root "$HAND"; rc=$?
expect_exit "RED: the answer may be a name the HQ goes by, folded as intercom folds ⇒ exit 0" 0 "$rc"
# Two machines editing one entry leave `<id>.sync-conflict-*.json` beside it
# (ten on the owner's store, 2026-10-03); read as an entry, the copy makes every
# name of the HQ "several agents".
cp "$STORE/_registry/hq-proj.json" "$STORE/_registry/hq-proj.sync-conflict-20261001-192610-ABCDEFG.json"
run_people where --project-root "$HAND"; rc=$?
expect_exit "RED: a sync-conflict copy of the HQ's entry is not a second agent ⇒ exit 0" 0 "$rc"
rm -f "$STORE/_registry/hq-proj.sync-conflict-20261001-192610-ABCDEFG.json"
# A path that is not one is the asker's own directory once a file name is joined to it:
# "" ran the asker's bin/layer as the access layer, "." read the asker's people/ as the
# HQ's (vdm recorded "" for a session outside git until 2.107.11).
DECOY="$TMP/decoy"; mkdir -p "$DECOY/bin" "$DECOY/people"
printf '#!/bin/sh\necho decoy-hq\n' > "$DECOY/bin/layer"; chmod +x "$DECOY/bin/layer"
cp "$STORE/_registry/layer.json" "$TMP/layer.keep"; cp "$STORE/_registry/hq-proj.json" "$TMP/hq-proj.keep"
printf '{"identity": "layer", "names": [], "roles": ["access-layer"], "paths": ["", "%s"]}\n' "$LAYER" > "$STORE/_registry/layer.json"
pushd "$DECOY" >/dev/null || exit 1
run_people where --project-root "$HAND"
expect_says "RED: an empty path of the access layer does not run the asker's own bin/" "$OUT" "$HQ/crew"
cp "$TMP/layer.keep" "$STORE/_registry/layer.json"
printf '{"identity": "hq-proj", "aliases": [], "names": ["the hq"], "paths": [".", "%s"]}\n' "$HQ" > "$STORE/_registry/hq-proj.json"
run_people where --project-root "$HAND"
expect_says "RED: a relative path of the HQ does not read the asker's own people/" "$OUT" "$HQ/crew"
popd >/dev/null || exit 1
cp "$TMP/hq-proj.keep" "$STORE/_registry/hq-proj.json"
hq_answer no-such-hq
run_people show anna --project-root "$HAND"; rc=$?
expect_exit "RED: an HQ nobody is registered as ⇒ exit 1" 1 "$rc"
expect_says "…says so, and that everyone counts as careful meanwhile" "$OUT" "everyone counts as careful"
printf '{"identity": "far-hq", "paths": ["%s/elsewhere"]}\n' "$TMP" > "$STORE/_registry/far-hq.json"
hq_answer far-hq
run_people where --project-root "$HAND"; rc=$?
expect_exit "RED: an HQ with no checkout on this machine ⇒ exit 1" 1 "$rc"
expect_says "…named as such" "$OUT" "none of its checkouts is on this machine"
hq_answer ""
run_people where --project-root "$HAND"; rc=$?
expect_exit "RED: no people/ and no HQ named by the access layer ⇒ exit 1" 1 "$rc"
expect_says "…and says where a hand's HQ is recorded" "$OUT" "a hand's HQ is recorded there, not in this repository"
printf '{"comms": {"hq": "hq-proj"}}\n' > "$HAND/.claude/vdm-plugins.json"
run_people where --project-root "$HAND"; rc=$?
expect_exit "RED: comms.hq is not read any more — the access layer's record is the only one ⇒ exit 1" 1 "$rc"
rm -f "$HAND/.claude/vdm-plugins.json"

# The layer is there and cannot answer: its failure is not an empty answer, or
# a hand would pass for its own HQ — even one that has a people/ of its own.
run_people show anna --project-root "$BROKEN"; rc=$?
expect_exit "RED: the access layer does not know the HQ (exit 1) ⇒ exit 1, not this project's own people/" 1 "$rc"
expect_says "…everyone counts as careful meanwhile" "$OUT" "everyone counts as careful"
expect_says "…and the reason is the last line of its stderr, not the traceback's head" "$OUT" "head of broken is not a name"
run_people show anna --project-root "$OLD"; rc=$?
expect_exit "RED: an access layer without \`hq\` (another exit code) is not an answer either ⇒ exit 1" 1 "$rc"
expect_says "…named with its exit code" "$OUT" "exit 2: unknown command: hq"
OUT=$(ECHELON_BIN="$TMP/no-such/bin/echelon" VDM_INTERCOM_ROOT="$STORE" python3 "$PEOPLE" where --project-root "$HQ" 2>&1); rc=$?
expect_exit "RED: an access layer named by ECHELON_BIN but missing is not 'no access layer' ⇒ exit 1" 1 "$rc"
expect_says "…named as such" "$OUT" "not on this machine"

# A machine with no access layer has nobody who records hands.
mv "$STORE/_registry/layer.json" "$TMP/layer.json.away"
run_people show anna --project-root "$BROKEN"; rc=$?
expect_exit "GREEN: no access layer on the machine ⇒ the project's own people/ ⇒ exit 0" 0 "$rc"
run_people where --project-root "$HAND"; rc=$?
expect_exit "RED: …and with no people/ either ⇒ exit 1" 1 "$rc"
expect_says "…named as such" "$OUT" "no access layer on this machine"
mv "$TMP/layer.json.away" "$STORE/_registry/layer.json"

run_people show gleb --project-root "$HQ"; rc=$?
expect_exit "GREEN: the HQ reads its own people/ ⇒ exit 0" 0 "$rc"
expect_says "…and for exec it asks the owner first" "$OUT" "ask the owner whether to write at all"
# The owner, 2026-12-01, asked "shall I send it?" about a letter to leadership: they send it themselves.
expect_says "RED: …and the owner sends it" "$OUT" "the owner sends it — say where the draft lies"
run_people show legacy-lead --project-root "$HQ"; rc=$?
expect_says "RED: the former top keeps the owner's question at the HQ — careful would drop it" "$OUT" "ask the owner whether to write at all"
run_people show vera --project-root "$HQ"; rc=$?
expect_says "…and careful is a draft the owner reads" "$OUT" "the owner reads it before it goes"
expect_not_says "GREEN: …not one the owner has to send" "$OUT" "the owner sends it"

mkdir -p "$HAND/gaps/alpha"
hq_answer hq-proj
OUT=$(cd "$HAND" && env -u ECHELON_BIN -u ECHELON_HOME COMMS_TODAY="$TODAY" VDM_INTERCOM_ROOT="$STORE" python3 "$NEW" --project-root "$HAND" --channel email --to gleb --track gaps/alpha 2>&1); rc=$?
expect_exit "RED: the scaffold still writes the draft ⇒ exit 0" 0 "$rc"
expect_says "RED: …and tells the hand who the recipient is, at the moment the letter is born" "$OUT" "Recipient \`gleb\`:"
expect_says "…with the next step" "$OUT" "do not write — brief the HQ"
expect_says "RED: …and the form of address, before a word of the greeting" "$OUT" "addressed_as: Mr. Gleb"
expect_says "RED: …and what he knows better than we do" "$OUT" "knows: payments — better than we do"
hq_answer ""
OUT=$(cd "$HAND" && env -u ECHELON_BIN -u ECHELON_HOME COMMS_TODAY="$TODAY" VDM_INTERCOM_ROOT="$STORE" python3 "$NEW" --project-root "$HAND" --channel email --to boris --track gaps/alpha 2>&1); rc=$?
expect_exit "GREEN: a project with no people/ at all still gets its draft ⇒ exit 0" 0 "$rc"
expect_says "…and is told why the recipient counts as careful" "$OUT" "people: unresolved"

echo ""
echo "== people/: a dated absence, one form for every HQ =="
# Brief of the access layer (2026-11-25): HQs wrote absences as prose, and no
# machine found them. It reads `away:` for its date check, so the form is fixed
# here (crystal `people-away-format`), and a wrong one is named at the write.
AW="$TMP/aw"; mkdir -p "$AW/.git" "$AW/.claude" "$AW/people/old"
aw_lint() { OUT=$(cd "$AW" && COMMS_TODAY="$TODAY" python3 "$LINT" --project-root "$AW" "$AW/people/anna.md" 2>&1); return $?; }
aw_profile() { { printf -- '---\ntrust: peer\n'; printf '%s\n' "$@"; printf -- '---\n# Anna\n'; } > "$AW/people/anna.md"; }
aw_red() { # aw_red <name> <what it says> <frontmatter line>...
  local name="$1" says="$2"; shift 2
  aw_profile "$@"; aw_lint; local rc=$?
  expect_exit "RED: $name ⇒ exit 1" 1 "$rc"; expect_says "…said so" "$OUT" "$says"
}
SRC='    source: "her SMS 2027-01-02"'
aw_profile "away:" "  - from: 2027-01-10" "    to: 2027-01-24" "    kind: unavailable" "    what: \"calls only after six\"" "$SRC" "  - on: 2026-12-31   # one day" "$SRC"
aw_lint; rc=$?
expect_exit "GREEN: a range and a single day, in the form of the contract ⇒ exit 0" 0 "$rc"
expect_says "…checked, not skipped" "$OUT" "people/anna.md: ok"
aw_profile "away:" "- from: 2027-01-10" "  to: 2027-01-10" "  source: \"her SMS\""
aw_lint; rc=$?
expect_exit "GREEN: the list at the key's own indent, a range of one day ⇒ exit 0" 0 "$rc"
aw_red "the end before the start" "ends before it starts" "away:" "  - from: 2027-01-24" "    to: 2027-01-10" "$SRC"
aw_red "a key nothing reads" "unknown key \`until\`" "away:" "  - from: 2027-01-10" "    until: 2027-01-24" "$SRC"
aw_red "the reason as a key" "the reason stays in the profile's prose" "away:" "  - on: 2027-01-10" "    reason: \"x\"" "$SRC"
aw_red "a kind outside the list" "vacation, travel, unavailable" "away:" "  - on: 2027-01-10" "    kind: holiday" "$SRC"
aw_red "a flow list of mappings" "one key per line" "away: [{from: 2027-01-10, to: 2027-01-24}]"
aw_red "a mapping instead of a list" "a list" "away:" "  from: 2027-01-10" "  to: 2027-01-24"
aw_red "a bare date" "a list" "away: 2027-01-10"
aw_red "a list of bare dates" "one key per line" "away:" "  - 2027-01-10"
aw_red "a date in words" "is not a date" "away:" "  - on: January 10" "$SRC"
aw_red "a day the calendar has not" "is not a date" "away:" "  - on: 2027-02-30" "$SRC"
aw_red "a start with no end" "both \`from\` and \`to\`" "away:" "  - from: 2027-01-10" "$SRC"
aw_red "a day and a range at once" "either \`on\` or" "away:" "  - on: 2027-01-10" "    from: 2027-01-10" "    to: 2027-01-24" "$SRC"
aw_red "a second absence with its dash forgotten" "\`from\` twice" "away:" "  - from: 2027-01-10" "    to: 2027-01-24" "    from: 2027-03-01" "    to: 2027-03-05" "$SRC"
aw_red "the field written twice" "written 2 times" "away:" "  - on: 2027-01-10" "$SRC" "role: x" "away:" "  - on: 2027-02-10" "$SRC"
aw_profile "away:" "  - on: 2027-01-10"; aw_lint; rc=$?
expect_exit "no source — a warning, not a refusal ⇒ exit 0" 0 "$rc"
expect_says "RED: …and it is asked for" "$OUT" "no \`source\`"
aw_profile "links:" "  blocks:" "    - x: 1" "away:" "  - from: 2027-01-24" "    to: 2027-01-10" "$SRC"; aw_lint; rc=$?
expect_exit "RED: another key outside the reader's subset does not hide the field ⇒ exit 1" 1 "$rc"
aw_profile "role: x"; aw_lint; rc=$?
expect_exit "GREEN: a profile with no \`away:\` owes nothing ⇒ exit 0" 0 "$rc"
expect_says "…and is said to be skipped" "$OUT" "skipped"
aw_profile "away:"; aw_lint; rc=$?
expect_exit "GREEN: an empty \`away:\` is nobody away ⇒ exit 0" 0 "$rc"
printf '# Anna\n\naway: from January\n' > "$AW/people/anna.md"; aw_lint; rc=$?
expect_exit "GREEN: a profile with no frontmatter, the word in its prose ⇒ exit 0" 0 "$rc"
aw_profile "away:" "  - from: 2027-01-24" "    to: 2027-01-10" "$SRC"
cp "$AW/people/anna.md" "$AW/notes.md"
OUT=$(cd "$AW" && python3 "$LINT" --project-root "$AW" "$AW/notes.md" 2>&1); rc=$?
expect_exit "GREEN: the same key outside people/ is somebody else's ⇒ exit 0" 0 "$rc"
OUT=$(payload Write "$AW/people/anna.md" "x" | (cd "$AW" && bash "$LINTSH" --hook) 2>&1); rc=$?
expect_exit "HOOK: it comes back at write time (exit 2)" 2 "$rc"
expect_says "HOOK: …as a profile, not as a meeting" "$OUT" "of this profile"
cp "$AW/people/anna.md" "$AW/people/old/boris.md"
OUT=$(cd "$AW" && python3 "$LINT" --project-root "$AW" "$AW/people/old/boris.md" 2>&1); rc=$?
expect_exit "RED: a profile in a subfolder is a profile ⇒ exit 1" 1 "$rc"
printf '{"comms": {"people-dir": "crew"}}\n' > "$AW/.claude/vdm-plugins.json"
aw_lint; rc=$?
expect_exit "GREEN: people/ is not the people directory of a project that named another ⇒ exit 0" 0 "$rc"
mkdir -p "$AW/crew"; cp "$AW/people/anna.md" "$AW/crew/anna.md"
OUT=$(cd "$AW" && python3 "$LINT" --project-root "$AW" "$AW/crew/anna.md" 2>&1); rc=$?
expect_exit "RED: …and the one it named is ⇒ exit 1" 1 "$rc"
OUT=$(python3 "$LINT" --print-contract --project-root "$AW" 2>&1)
expect_says "--print-contract names the field" "$OUT" "away:"
rm -rf "$AW"

echo ""
echo "== versions: every text an outgoing letter had, kept as it is written =="

# The file in comms/ is rewritten to what left, git sees only commits, and the
# harness deletes transcripts after a month — crystal `letter-versions`, DL #5.
VS="$TMP/vstore"
export VDM_LETTER_VERSIONS_ROOT="$VS"
mkdir -p "$TMP/vx/t/comms"
VX=$(cd "$TMP/vx" && pwd -P)
( cd "$VX" && git init -q . ) >/dev/null 2>&1
VERSIONS_SH="$P/scripts/comms-versions.sh"
VERSIONS_CLI="$P/scripts/comms-versions.py"
VL="$VX/t/comms/2026-10-27-vera-out.md"
VD="$VS/vx/t__comms__2026-10-27-vera-out.md"
vcount() { find "$1/snap" -name '*.json' 2>/dev/null | wc -l | tr -d ' '; }
vlast() { # vlast <folder> <key> — a field of the newest version's meta
  python3 - "$1" "$2" <<'PY'
import json, os, sys
snap = os.path.join(sys.argv[1], "snap")
names = sorted(n for n in os.listdir(snap) if n.endswith(".json"))
print(json.load(open(os.path.join(snap, names[-1]))).get(sys.argv[2], ""))
PY
}
TR="$TMP/session.jsonl"
vpay() { # vpay <tool> <path> [old new] — a hook payload with a session and its transcript
  python3 - "$TR" "$@" <<'PY'
import json, sys
tr, tool, path = sys.argv[1:4]
ti = {"file_path": path}
if tool == "Write":
    ti["content"] = open(path).read() if len(sys.argv) < 5 else sys.argv[4]
else:
    ti.update(old_string=sys.argv[4], new_string=sys.argv[5])
print(json.dumps({"tool_name": tool, "tool_input": ti, "cwd": ".",
                  "session_id": "s-1", "transcript_path": tr}))
PY
}
vbash() { # vbash <command> — a Bash payload from the fixture repository
  python3 - "$TR" "$1" "$VX" <<'PY'
import json, sys
print(json.dumps({"tool_name": "Bash", "tool_input": {"command": sys.argv[2]}, "cwd": sys.argv[3],
                  "session_id": "s-1", "transcript_path": sys.argv[1]}))
PY
}
turn() { # turn <text> — the owner types, then the harness answers a tool call and runs a command
  python3 - "$TR" "$1" <<'PY'
import json, sys
n = sum(1 for _ in open(sys.argv[1]))
with open(sys.argv[1], "a") as fh:
    for rec in ({"type": "user", "timestamp": "2026-10-27T12:%02d:00Z" % n,
                 "message": {"role": "user", "content": sys.argv[2]}},
                {"type": "assistant", "message": {"role": "assistant", "content": [{"type": "text", "text": "ok"}]}},
                {"type": "user", "toolUseResult": {"stdout": "x"}, "message": {"role": "user", "content": [{"type": "tool_result", "content": "x"}]}},
                {"type": "user", "message": {"role": "user", "content": "<bash-input>ls</bash-input>"}},
                {"type": "user", "isMeta": True, "message": {"role": "user", "content": "a notice"}}):
        fh.write(json.dumps(rec, ensure_ascii=False) + "\n")
PY
}
: > "$TR"

printf -- '---\ndraft: true\n---\n\nДобрый день. Прошу прислать отчёт до пятницы. Спасибо заранее.\n' > "$VL"
turn "напиши коллеге про отчёт"
OUT=$(vpay Write "$VL" | bash "$VERSIONS_SH" 2>&1); rc=$?
expect_exit "GREEN: the versions hook never blocks ⇒ exit 0" 0 "$rc"
expect_silent "…and keeping a version says nothing" "$OUT"
expect_exit "RED: a letter just written is kept as a version" 1 "$(vcount "$VD")"
cmp -s "$VL" "$(ls "$VD"/snap/*.md | tail -1)" && ok "…byte for byte" || bad "…byte for byte" "the kept text differs from the file"
expect_says "…with what made it" "$(vlast "$VD" how)" "after Write"
# The harness writes transcripts owner-only; a copy of the same text is no easier to read.
expect_says "RED: a kept version is readable by its owner only" "$(ls -l "$VD"/snap/*.md "$VD"/snap/*.json | cut -c1-10 | sort -u | tr '\n' ' ')" "-rw------- "
expect_says "…and so are the folders the store had to create" "$(ls -ld "$VS" "$VS/vx" "$VD" "$VD/snap" | cut -c1-10 | sort -u | tr '\n' ' ')" "drwx------ "
expect_not_says "…every one of them" "$(ls -ld "$VS" "$VS/vx" "$VD" "$VD/snap" "$VD"/snap/* | cut -c1-10 | sort -u | tr '\n' ' ')" "r--"
expect_says "RED: …and the owner's turn before it — not the harness's lines after it" "$(vlast "$VD" owner_turn)" "напиши коллеге про отчёт"

OUT=$(vpay Write "$VL" | bash "$VERSIONS_SH" 2>&1)
expect_exit "GREEN: the same text again is not a new version" 1 "$(vcount "$VD")"

# The owner edits the draft in an editor: no tool call sees it. The next write
# finds it on disk first, and it becomes a version of its own.
python3 - "$VL" <<'PY'
import sys
p = sys.argv[1]; t = open(p).read()
open(p, "w").write(t.replace(" Спасибо заранее.", ""))
PY
OUT=$(vpay Edit "$VL" "до пятницы" "до четверга" | bash "$GUARD" 2>&1); rc=$?
expect_exit "GREEN: the guard still lets a draft edit through ⇒ exit 0" 0 "$rc"
expect_exit "RED: an edit made outside any tool call is kept before the next write" 2 "$(vcount "$VD")"
expect_says "…as what lay on disk before that write" "$(vlast "$VD" how)" "before Edit"
expect_not_says "RED: the same owner turn is not copied again" "x$(vlast "$VD" owner_turn)" "напиши коллеге"
expect_says "…but the version still says which turn it follows" "$(vlast "$VD" owner_turn_at)" "2026-10-27T12:00:00Z"

python3 - "$VL" <<'PY'
import sys
p = sys.argv[1]; t = open(p).read()
open(p, "w").write(t.replace("до пятницы", "до четверга"))
PY
turn "лучше до четверга"
OUT=$(vpay Edit "$VL" "до пятницы" "до четверга" | bash "$VERSIONS_SH" 2>&1)
expect_exit "RED: the edit itself is the next version" 3 "$(vcount "$VD")"
expect_says "…after the owner's new turn" "$(vlast "$VD" owner_turn)" "лучше до четверга"

# The shell: a command that names the letter, and another letter it does not
# name, changed meanwhile by something else.
OTHER="$VX/t/comms/2026-10-27-ivan-out.md"
printf -- '---\ndraft: true\n---\n\nИван, привет.\n' > "$OTHER"
python3 - "$VL" <<'PY'
import sys
p = sys.argv[1]; t = open(p).read()
open(p, "w").write(t.replace("Добрый день.", "Здравствуйте, коллега."))
PY
OUT=$(vbash "sed -i '' 's/Добрый день./Здравствуйте, коллега./' t/comms/2026-10-27-vera-out.md" | bash "$SENTCHECK" 2>&1); rc=$?
expect_exit "GREEN: after a shell command, keeping versions blocks nothing ⇒ exit 0" 0 "$rc"
expect_exit "RED: a letter a shell command changed is kept" 4 "$(vcount "$VD")"
expect_says "…with the command" "$(vlast "$VD" command)" "sed -i"
OD="$VS/vx/t__comms__2026-10-27-ivan-out.md"
expect_says "RED: a letter the command did not name is kept too, and says so" "$(vlast "$OD" how)" "found after Bash"
expect_silent "…without the command, which did not touch it" "$(vlast "$OD" command)"

# Sent on another day: the date in the name is the day of the send, so the
# letter is renamed — and its versions must not start over.
VL2="$VX/t/comms/2026-10-28-vera-out.md"
mv "$VL" "$VL2"
python3 - "$VL2" <<'PY'
import sys
p = sys.argv[1]; t = open(p).read()
open(p, "w").write(t.replace("draft: true", "sent: 2026-10-28\nsent-proof: owner"))
PY
OUT=$(vbash "git mv t/comms/2026-10-27-vera-out.md t/comms/2026-10-28-vera-out.md && sed -i '' 's/draft: true/sent: 2026-10-28/' t/comms/2026-10-28-vera-out.md" | bash "$SENTCHECK" 2>&1); rc=$?
VD2="$VS/vx/t__comms__2026-10-28-vera-out.md"
expect_says "RED: a renamed letter's first version names the folder it came from" "$(vlast "$VD2" from)" "t__comms__2026-10-27-vera-out.md"
expect_says "…and the note on the owner's send names the versions" "$OUT" "diff <letter>\` shows every version"
OUT=$(python3 "$VERSIONS_CLI" list "$VL2" 2>&1); rc=$?
expect_exit "GREEN: list ⇒ exit 0" 0 "$rc"
expect_says "RED: list follows the rename back to the first version" "$OUT" "2026-10-27-vera-out.md"
expect_says "…and numbers every version across both names" "$OUT" " 5  "
expect_says "…with the owner's turn" "$OUT" "owner: лучше до четверга"
OUT=$(python3 "$VERSIONS_CLI" diff "$VL2" 2>&1); rc=$?
expect_says "RED: diff shows what the owner struck" "$OUT" "[- Спасибо заранее.-]"
expect_says "…what the owner asked for, word by word" "$OUT" "[-пятницы.-]{+четверга.+}"
expect_says "…the owner's turn above the step it led to" "$OUT" "👤"
expect_says "…and the frontmatter as a line, not as words" "$OUT" "frontmatter  sent: — → 2026-10-28"
OUT=$(python3 "$VERSIONS_CLI" diff "$VL2" 1 now 2>&1)
expect_says "GREEN: diff between two named versions" "$OUT" "1 ("
OUT=$(python3 "$VERSIONS_CLI" diff "$VL2" 99 2>&1); rc=$?
expect_exit "RED: a version that does not exist ⇒ exit 2" 2 "$rc"

# Moved by a script that names neither path: the text below the frontmatter
# is what ties the two.
VL3="$VX/t/comms/2026-10-29-ivan-out.md"
mv "$OTHER" "$VL3"
OUT=$(vpay Write "$VL3" | bash "$VERSIONS_SH" 2>&1)
expect_says "RED: a letter moved without its name in any command is tied by its text" "$(vlast "$VS/vx/t__comms__2026-10-29-ivan-out.md" from)" "2026-10-27-ivan-out.md"
NEW1="$VX/t/comms/2026-10-29-olga-out.md"
printf -- '---\ndraft: true\n---\n\nОльга, добрый вечер.\n' > "$NEW1"
OUT=$(vpay Write "$NEW1" | bash "$VERSIONS_SH" 2>&1)
expect_silent "GREEN: a new letter with a text of its own comes from nowhere" "$(vlast "$VS/vx/t__comms__2026-10-29-olga-out.md" from)"

# A suite that knows nothing of the store must not fill the machine's one: a
# letter under a temporary directory is a fixture, kept only where a test names
# a store of its own. Field case 2026-10-28: comms-pending's shell fixture left
# five versions in the real store from inside the pre-commit.
FAKE_HOME="$TMP/fake-home"
mkdir -p "$FAKE_HOME"
OUT=$(vpay Write "$NEW1" | env -u VDM_LETTER_VERSIONS_ROOT HOME="$FAKE_HOME" bash "$VERSIONS_SH" 2>&1)
OUT=$(vbash "sed -i '' 's/x/y/' t/comms/2026-10-29-olga-out.md" | env -u VDM_LETTER_VERSIONS_ROOT HOME="$FAKE_HOME" bash "$SENTCHECK" 2>&1)
[ ! -e "$FAKE_HOME/.claude/vdm/letter-versions" ] \
  && ok "RED: a fixture letter under a temporary directory never lands in the machine's store" \
  || bad "RED: a fixture letter under a temporary directory never lands in the machine's store" "found: $(find "$FAKE_HOME/.claude" -type f | head -3)"

NOTE_MD="$VX/t/notes.md"
printf 'not a letter\n' > "$NOTE_MD"
OUT=$(vpay Write "$NOTE_MD" | bash "$VERSIONS_SH" 2>&1)
[ ! -e "$VS/vx/t__notes.md" ] && ok "GREEN: a file that is not an outgoing letter is not kept" || bad "GREEN: a file that is not an outgoing letter is not kept"

# A store that cannot be written: the version is lost, and that is said — but
# the gate it rides on answers exactly as without it.
printf 'a file where the store should be\n' > "$TMP/not-a-dir"
python3 - "$VL2" <<'PY'
import sys
p = sys.argv[1]; open(p, "a").write("P.S.\n")
PY
OUT=$(vpay Edit "$VL2" "P.S." "P.P.S." | VDM_LETTER_VERSIONS_ROOT="$TMP/not-a-dir" bash "$VERSIONS_SH" 2>&1); rc=$?
expect_exit "GREEN: a version not saved still blocks nothing ⇒ exit 0" 0 "$rc"
expect_says "RED: …and is said, not lost in silence" "$OUT" "was not saved"
OUT=$(vpay Write "$VX/t/comms/2026-10-30-new-out.md" $'---\nsent: 2026-10-30\n---\n\nx\n' | VDM_LETTER_VERSIONS_ROOT="$TMP/not-a-dir" bash "$GUARD" 2>&1); rc=$?
expect_exit "RED: with the store broken, the guard still refuses a send without proof ⇒ exit 2" 2 "$rc"

# A recorder that cannot even be imported must not take the gate down with it.
BROKEN="$TMP/broken-scripts"
mkdir -p "$BROKEN/scripts" && cp -R "$P/lib" "$BROKEN/lib" && cp "$P"/scripts/*.py "$P"/scripts/*.sh "$BROKEN/scripts/"
printf 'raise RuntimeError("a broken recorder")\n' > "$BROKEN/scripts/comms_versions.py"
OUT=$(vpay Write "$VX/t/comms/2026-10-30-new-out.md" $'---\nsent: 2026-10-30\n---\n\nx\n' | bash "$BROKEN/scripts/comms-draft-guard.sh" 2>&1); rc=$?
expect_exit "RED: a recorder that raises on import ⇒ the guard still refuses (exit 2)" 2 "$rc"
expect_says "…for the reason it always had" "$OUT" "this write marks an outgoing letter as sent"
expect_not_says "…not because it could not run" "$OUT" "NOT CHECKED"
# A letter already sent, edited with a word the guard's fallback looks for: a
# guard that crashed would fail closed here and hold every such edit.
OUT=$(vpay Edit "$VL2" "P.S." "P.S. (sent separately)" | bash "$BROKEN/scripts/comms-draft-guard.sh" 2>&1); rc=$?
expect_exit "RED: …and an ordinary edit of a sent letter still goes through ⇒ exit 0" 0 "$rc"
OUT=$(vbash "sed -i '' 's/x/y/' t/comms/2026-10-28-vera-out.md" | bash "$BROKEN/scripts/comms-sent-check.sh" 2>&1); rc=$?
expect_exit "GREEN: …and the check after a shell command still answers" 0 "$rc"

# One long word in a command — base64 in a heredoc: 40 KB took 8 s, and past the hook's
# 30 s the check is off. The bound is loose on purpose: at 300 KB the old pattern needs minutes.
eq_out="$(python3 -I - "$P/scripts" <<'PY' 2>&1
import signal, sys
sys.path.insert(0, sys.argv[1])
import comms_versions as v
signal.alarm(20)
print(v.named_letters("cp x t/comms/a-out.md # " + "x" * 300000 + " 'my comms/b c-out.md' z=t/comms/d-out.md", "/r"))
PY
)"
if [ "$eq_out" = "['/r/t/comms/a-out.md', '/r/my comms/b c-out.md', '/r/t/comms/d-out.md']" ]; then
  ok "RED: letters named beside a word of 300 KB are found, and at once"
else bad "RED: letters named beside a word of 300 KB are found, and at once" "[${eq_out:-killed after 20 s}]"; fi

# An edit in an editor, then a shell command on the same letter: before the
# command the hook keeps what lies on disk, so the two do not merge into one.
VE="$VX/t/comms/2026-10-31-edit-out.md"
VED="$VS/vx/t__comms__2026-10-31-edit-out.md"
printf -- '---\ndraft: true\n---\n\nПервый вариант.\n' > "$VE"
OUT=$(vpay Write "$VE" | bash "$VERSIONS_SH" 2>&1)
printf -- '---\ndraft: true\n---\n\nВторой вариант, из редактора.\n' > "$VE"
CMD="sed -i '' 's/draft: true/draft: true # ok/' t/comms/2026-10-31-edit-out.md"
OUT=$(vbash "$CMD" | bash "$VERSIONS_SH" 2>&1); rc=$?
expect_exit "GREEN: before a shell command, keeping versions blocks nothing ⇒ exit 0" 0 "$rc"
expect_says "RED: an editor edit is kept before the command that names the letter" "$(vlast "$VED" how)" "before Bash"
printf -- '---\ndraft: true # ok\n---\n\nВторой вариант, из редактора.\n' > "$VE"
OUT=$(vbash "$CMD" | bash "$SENTCHECK" 2>&1)
expect_exit "…and the command's result is a version of its own" 3 "$(vcount "$VED")"
OUT=$(vbash "ls t/comms" | bash "$VERSIONS_SH" 2>&1)
expect_silent "GREEN: a command naming no letter starts nothing and says nothing" "$OUT"

# Outside a git work tree there is no HEAD to list letters by: the letter the
# command names is kept all the same. A path with a space comes quoted.
mkdir -p "$TMP/no git/t/comms"
NG=$(cd "$TMP/no git" && pwd -P)
NGL="$NG/t/comms/2026-10-31-loose-out.md"
printf -- '---\ndraft: true\n---\n\nБез репозитория.\n' > "$NGL"
NGCMD="sed -i '' 's/Без/Вне/' \"$NGL\""
ng_payload=$(python3 -c 'import json, sys; print(json.dumps({"tool_name": "Bash", "tool_input": {"command": sys.argv[1]}, "cwd": sys.argv[2]}))' "$NGCMD" "$NG")
OUT=$(printf '%s' "$ng_payload" | bash "$VERSIONS_SH" 2>&1)
printf -- '---\ndraft: true\n---\n\nВне репозитория.\n' > "$NGL"
OUT=$(printf '%s' "$ng_payload" | bash "$SENTCHECK" 2>&1); rc=$?
NGD="$VS/_unknown/2026-10-31-loose-out.md"
expect_exit "RED: a letter outside git, named by a quoted path, is kept before and after the command" 2 "$(vcount "$NGD")"
expect_says "…the second as the command left it" "$(vlast "$NGD" how)" "after Bash"
export VDM_LETTER_VERSIONS_ROOT="$TMP/versions"

echo ""
echo "== 📎 is where a letter's attachments are read from; \`attachments:\` agrees with it or is absent =="
# Field report 2026-11-06 (the access layer, on two unsent letters of a program
# HQ): the frontmatter named two PDFs and the 📎 section one; the access layer
# builds the mail draft from the frontmatter, the person sending looks at 📎,
# and nothing compared the two. In the second letter every item carried two
# wikilinks — the PDF and the note the sheet was made from — written from the
# vault root, the note without its `.md`, as Obsidian writes it.
LT="$TMP/lt"; mkdir -p "$LT/.git" "$LT/.claude" "$LT/tracks/camp/comms/attachments" "$LT/tracks/camp/comms/folder" \
              "$LT/print/2026-11-07" "$LT/print/adult-sheets" "$LT/people" "$LT/elsewhere/deep"
LT=$(cd "$LT" && pwd -P)
printf '%%PDF-1.7\n' > "$LT/tracks/camp/comms/attachments/agenda.pdf"
printf '%%PDF-1.7\n' > "$LT/print/2026-11-07/sheet-one.pdf"
printf '%%PDF-1.7\n' > "$LT/print/2026-11-07/sheet-two.pdf"
printf '# the note the sheets are made from\n' > "$LT/print/adult-sheets.md"   # beside a FOLDER of the same name
printf '# a note beside the letter\n' > "$LT/tracks/camp/comms/memo.md"
printf '%%PDF-1.7\n' > "$LT/elsewhere/deep/far.pdf"
LTL="$LT/tracks/camp/comms/2026-11-06-parents-out.md"
lt_lint() { OUT=$(cd "$LT" && COMMS_TODAY="$TODAY" python3 "$LINT" --project-root "$LT" "$@" 2>&1); return $?; }
lt_letter() { # lt_letter <frontmatter lines> <📎 items>
  printf -- '---\ndraft: true\n%s---\n\n# → Parents\n\n## 📎 Attach before sending\n\n%s\n\n---\n\nThe sheets are attached.\n' "$1" "$2" > "$LTL"
}

lt_letter $'attachments:\n  - print/2026-11-07/sheet-one.pdf\n  - print/2026-11-07/sheet-two.pdf\n' \
          '- [ ] [[print/2026-11-07/sheet-one.pdf|sheet-one.pdf]] — the first sheet'
lt_lint "$LTL"; rc=$?
expect_exit "RED: the frontmatter names two files, the 📎 section one ⇒ exit 1" 1 "$rc"
expect_says "RED: …says the two lists differ" "$OUT" 'and the 📎 section name different files'
expect_says "RED: …and names the file only the frontmatter has" "$OUT" "only in \`attachments:\`: print/2026-11-07/sheet-two.pdf"

lt_letter $'attachments:\n  - print/2026-11-07/sheet-one.pdf\n' \
          $'- [ ] [[print/2026-11-07/sheet-one.pdf|sheet-one.pdf]] — the first\n- [ ] [[print/2026-11-07/sheet-two.pdf]] — the second'
lt_lint "$LTL"; rc=$?
expect_exit "RED: the 📎 section names a file the frontmatter does not ⇒ exit 1" 1 "$rc"
expect_says "RED: …and names it" "$OUT" "only in 📎: print/2026-11-07/sheet-two.pdf"

lt_letter $'attachments:\n  - print/2026-11-07/sheet-one.pdf\n  - tracks/camp/comms/attachments/agenda.pdf\n' \
          $'- [ ] [[print/2026-11-07/sheet-one.pdf|sheet-one.pdf]] — from the project root\n- [x] [Agenda.pdf](attachments/agenda.pdf) — beside the letter'
lt_lint "$LTL"; rc=$?
expect_exit "GREEN: the same files, the frontmatter from the project root, the links each in its own way ⇒ exit 0" 0 "$rc"
expect_says "GREEN: …and it is said to be checked" "$OUT" ": ok"

lt_letter $'attachments:\n  - attachments/agenda.pdf\n' '- [ ] [Agenda.pdf](attachments/agenda.pdf) — beside the letter'
lt_lint "$LTL"; rc=$?
expect_exit "GREEN: a frontmatter path written from the letter's folder is the same file ⇒ exit 0" 0 "$rc"

lt_letter '' '- [ ] [[print/2026-11-07/sheet-one.pdf]] — the sheet'
lt_lint "$LTL"; rc=$?
expect_exit "GREEN: no \`attachments:\` at all — the section is the source ⇒ exit 0" 0 "$rc"
lt_letter $'attachments: []\n' '- [ ] [[print/2026-11-07/sheet-one.pdf]] — the sheet'
lt_lint "$LTL"; rc=$?
expect_exit "GREEN: an empty \`attachments:\` states nothing (a project's template writes it into every letter) ⇒ exit 0" 0 "$rc"

# Which link of an item is the file: the first. What follows it is context.
lt_letter $'attachments:\n  - print/2026-11-07/sheet-one.pdf\n' \
          '- [ ] [[print/2026-11-07/sheet-one.pdf|sheet-one.pdf]] — made from [[print/adult-sheets|adult-sheets.md]]'
lt_lint "$LTL"; rc=$?
expect_exit "GREEN: an item with two links attaches its first; the note it was made from is context ⇒ exit 0" 0 "$rc"

lt_letter '' '- [ ] [[tracks/camp/comms/memo]] — the note itself goes out'
lt_lint "$LTL"; rc=$?
expect_exit "GREEN: a wikilink without \`.md\` is the note, as Obsidian reads it ⇒ exit 0" 0 "$rc"
lt_letter '' '- [ ] [[memo]] — the note beside the letter'
lt_lint "$LTL"; rc=$?
expect_exit "GREEN: a wikilink is looked up from the letter's folder too ⇒ exit 0" 0 "$rc"
lt_letter '' '- [ ] [[print/adult-sheets]] — a note that shares its name with a folder'
lt_lint "$LTL"; rc=$?
expect_exit "GREEN: a folder of the same name does not hide the note ⇒ exit 0" 0 "$rc"

lt_letter '' '- [ ] [[print/2026-11-07/sheet-nine.pdf]] — never made'
lt_lint "$LTL"; rc=$?
expect_exit "RED: a wikilink to a file that is not there ⇒ exit 1" 1 "$rc"
expect_says "RED: …named, with where it was looked for" "$OUT" "[[print/2026-11-07/sheet-nine.pdf]], which does not exist — a wikilink is looked up from the letter's folder, then from the project root"
lt_letter '' '- [ ] [[print/2026-11-07]] — the whole folder'
lt_lint "$LTL"; rc=$?
expect_exit "RED: a wikilink to a folder ⇒ exit 1" 1 "$rc"
expect_says "RED: …a folder is not a file to attach" "$OUT" "[[print/2026-11-07]], which is a folder"
lt_letter '' '- [ ] [Everything](folder) — the whole folder'
lt_lint "$LTL"; rc=$?
expect_exit "RED: a markdown link to a folder ⇒ exit 1 (it used to pass: the check was \`exists\`)" 1 "$rc"
expect_says "RED: …said the same way" "$OUT" "links folder, which is a folder"
lt_letter '' '- [ ] [[far.pdf]] — lives somewhere in the vault'
lt_lint "$LTL"; rc=$?
expect_exit "RED: a wikilink by bare name is not searched for across the tree ⇒ exit 1" 1 "$rc"
expect_says "RED: …and the way out is the path" "$OUT" "write the path"

# A letter attaches files of its own project. The 📎 section is read by a tool
# that builds the draft, and a link is all it takes to name a file: one that
# leaves the project — by `..`, or through a link inside it — would put any
# file of the machine into a letter. In the field none does (395 files of 395
# inside their project, none through a symlink, 2026-12-24).
mkdir -p "$TMP/lt-outside"; printf '%%PDF-1.7\n' > "$TMP/lt-outside/far.pdf"
ln -s "$TMP/lt-outside/far.pdf" "$LT/print/door.pdf"
lt_letter '' '- [ ] [far.pdf](../../../../lt-outside/far.pdf) — a file of another folder'
lt_lint "$LTL"; rc=$?
expect_exit "RED: a markdown link that leaves the project ⇒ exit 1" 1 "$rc"
expect_says "RED: …said as what it is" "$OUT" "which lies outside the project"
lt_letter '' '- [ ] [[../lt-outside/far.pdf]] — the same by a wikilink'
lt_lint "$LTL"; rc=$?
expect_exit "RED: a wikilink that leaves the project ⇒ exit 1" 1 "$rc"
expect_says "RED: …said the same way" "$OUT" "[[../lt-outside/far.pdf]], which lies outside the project"
lt_letter '' '- [ ] [[print/door.pdf]] — a link inside the project to a file outside it'
lt_lint "$LTL"; rc=$?
expect_exit "RED: a link inside the project that leads out of it ⇒ exit 1" 1 "$rc"
expect_says "RED: …the file is judged by where it really lies" "$OUT" "[[print/door.pdf]], which lies outside the project"
lt_letter $'attachments:\n  - ../lt-outside/far.pdf\n' '- [ ] [[print/2026-11-07/sheet-one.pdf]] — the sheet'
lt_lint "$LTL"; rc=$?
expect_exit "RED: \`attachments:\` naming a file outside the project differs from 📎 ⇒ exit 1" 1 "$rc"
expect_says "RED: …as two lists that differ" "$OUT" "name different files"
lt_letter '' '- [ ] [Spec](https://example.com/spec.pdf) — a link, not a file of ours'
lt_lint "$LTL"; rc=$?
expect_exit "GREEN: a URL is somebody else's to keep alive, as before ⇒ exit 0" 0 "$rc"
# A link outward is a web address. Any other scheme names a file past the check
# of where it lies — `file:` is a path in another spelling — and a caller that
# follows what it is handed would fetch it. In the field no item is a URL at all
# (210 letters with a 📎 section, 2026-12-24).
lt_letter '' '- [ ] [hosts](file:///etc/hosts) — a file by its URL'
lt_lint "$LTL"; rc=$?
expect_exit "RED: a 📎 item with a \`file:\` link ⇒ exit 1" 1 "$rc"
expect_says "RED: …neither a file of the project nor a web address" "$OUT" "file:///etc/hosts, which is neither a file of the project nor a web address"
lt_letter '' '- [ ] [share](smb://host.example/share/far.pdf) — a share'
lt_lint "$LTL"; rc=$?
expect_exit "RED: …nor any scheme but http and https ⇒ exit 1" 1 "$rc"

# The 📎 section is a service part of the file: it is read above the separator.
# Below it lies what goes out, and a text may quote anything — a heading with
# 📎 and a checkbox from a letter that came would otherwise name the files this
# letter attaches. In the field the section is above the separator in 210
# letters of 210 (2026-12-24).
printf -- '---\ndraft: true\n---\n\n# → Parents\n\n---\n\nThe sheets are attached.\n\n## 📎 From the letter we answer\n\n- [ ] [[print/2026-11-07/sheet-one.pdf]] — quoted, not ours to attach\n' > "$LTL"
lt_lint "$LTL"; rc=$?
expect_exit "RED: a 📎 section below the separator ⇒ exit 1" 1 "$rc"
expect_says "RED: …it is text that would go out, and it attaches nothing" "$OUT" "a 📎 heading lies below the separator"
printf -- '---\ndraft: true\n---\n\n# → Parents\n\n## 📎 Attach before sending\n\n- [ ] [[print/2026-11-07/sheet-one.pdf]] — ours\n\n---\n\nThe sheets are attached.\n\n- [ ] [[print/2026-11-07/sheet-two.pdf]] — a checkbox of the text, under no heading\n' > "$LTL"
lt_lint "$LTL"; rc=$?
expect_exit "GREEN: a checkbox in the text is the text's own ⇒ exit 0" 0 "$rc"
printf -- '---\ndraft: true\n---\n\n# → Parents\n\n## 📎 Attach before sending\n\n- [ ] [[print/2026-11-07/sheet-one.pdf]] — ours\n\nThe sheets are attached.\n' > "$LTL"
lt_lint "$LTL"; rc=$?
expect_exit "GREEN: with no separator at all the section is read where it stands, as before ⇒ exit 0" 0 "$rc"

# A frontmatter with a shape the vendored parser refuses elsewhere must not
# hide `attachments:` — 176 letters of one HQ carry such a shape (2026-12-24).
printf -- '---\ndraft: true\nrecord:\n  files:\n    a b.pdf: 5bb61d65dcd5\nattachments:\n  - print/2026-11-07/sheet-two.pdf\n---\n\n## 📎 Attach\n\n- [ ] [[print/2026-11-07/sheet-one.pdf]] — one\n\n---\n\nText.\n' > "$LTL"
lt_lint "$LTL"; rc=$?
expect_exit "RED: \`attachments:\` is read by its own lines, past a key the parser refuses ⇒ exit 1" 1 "$rc"
expect_says "RED: …and the lists are compared" "$OUT" "name different files"

printf -- '---\nsent: 2026-11-06\nattachments:\n  - print/2026-11-07/sheet-two.pdf\n---\n\n## 📎 Attach\n\n- [x] [[print/2026-11-07/sheet-one.pdf]] — one\n\n---\n\nText.\n' > "$LTL"
lt_lint "$LTL"; rc=$?
expect_exit "GREEN: a letter that went out is history — its lists are not compared ⇒ exit 0" 0 "$rc"
OUT=$(python3 "$LINT" --print-contract 2>&1)
expect_says "the contract print names the comparison" "$OUT" 'a non-empty `attachments:` that names other files than the 📎 items'
expect_says "…and the file a 📎 item must lead to" "$OUT" "the first link of a 📎 item leading to a folder"
rm -f "$LTL"

echo ""
echo "== a new draft shows what the owner corrected before in letters to this person =="
# Crystal letters-recipient-tone: the lesson lay in the log of struck clauses, and
# nothing showed it to the session writing the next letter to the same person.
LS="$TMP/lessons"
mkdir -p "$LS/.git" "$LS/people" "$LS/t/comms" "$LS/docs/llm"
printf -- '---\ntrust: peer\n---\n# John Doe\n\n## Как писать\n\n- warm, no orders\n\n```\n## not a heading\n```\n\n## Прочее\n\nprivate remark\n' > "$LS/people/john-doe.md"
printf -- '---\ntrust: peer\nidentity:\n  email: [jane.roe@example.com, jr@example.org]\n---\n# Jane Roe\n\nWrites to john.doe@example.com.\n' > "$LS/people/jane-roe.md"
printf -- '---\ntrust: peer\nconfidential: true\n---\n# Kim Poe\n\n## How to write\n\nsecret manner\n' > "$LS/people/kim-poe.md"
printf -- '---\ntrust: peer\n---\n# Lee Moe\n' > "$LS/people/lee-moe.md"
letter_to_() { printf -- '---\nto: %s\nsent: 2026-01-01\n---\ntext\n' "$2" > "$LS/t/comms/$1.md"; }
letter_to_ 2025-12-20-jane-out '[jane-roe]'
letter_to_ 2025-12-28-jane-out 'jane.roe@example.com   # her work box'
letter_to_ 2025-11-02-jane-out '[JR@Example.org]'
letter_to_ 2025-10-02-jane-out 'jane-roe'
letter_to_ 2025-12-29-both-out '[jane-roe, john-doe]'
letter_to_ 2025-12-30-lee-out 'lee-moe'
letter_to_ 2025-12-30-kim-out 'kim-poe'
long="$(printf 'x%.0s' $(seq 1 700))"
cat > "$LS/docs/llm/letter-cuts.md" <<LOG
# Log

## Returned whole

- 20.12 · [[../../t/comms/2025-12-20-jane-out|to Jane, the plan]] · EDIT-DEC20 $long
- 20.12 · ibid. · EDIT-IBID
- 02.10 · [[t/comms/2025-10-02-jane-out|to Jane]] · EDIT-OLDEST
- 02.11 · [letter](../../t/comms/2025-11-02-jane-out.md) · EDIT-NOV

## Struck

- 03.01 · [[../../t/comms/2025-12-28-jane-out|to Jane, the list]] · EDIT-JAN
- 29.12 · [[../../t/comms/2025-12-29-both-out|to both]] · EDIT-BOTH
- 29.12 · Jane Roe, no link · EDIT-NAMED
- 29.12 · [[../../t/comms/2025-12-20-jane-out|a]] and [[../../t/comms/2025-12-30-lee-out|b]] · EDIT-TWO
- 29.12 · [[../../t/comms/2025-12-31-gone-out|gone]] · EDIT-GONE
- 29.12 · [[../../t/comms/2025-12-20-jane-out|a]] and [[../../t/comms/2025-12-31-gone-out|gone]] · EDIT-HALF
- 30.12 · [[../../t/comms/2025-12-30-kim-out|to Kim]] · EDIT-KIM
LOG
LESSONS="${COMMS_LESSONS_BIN:-$P/scripts/comms-draft-lessons.sh}"
# What the hook hands over at a Write of a new draft, as text. $1 — the value of
# `to:`; $2 — the project; $3 — one more line of the frontmatter; $4 — the tool.
born() {
  python3 -c 'import json,sys
to, root, more, tool = sys.argv[1:5]
print(json.dumps({"tool_name": tool, "tool_input": {"file_path": root + "/t/comms/2026-01-05-x-out.md",
  "content": "---\nchannel: email\n%s\nto: %s\n---\nhi\n" % (more, to)}}))' "$1" "${2:-$LS}" "${3:-draft: true}" "${4:-Write}" \
    | env -u ECHELON_BIN -u ECHELON_HOME VDM_INTERCOM_ROOT="$STORE" "$LESSONS" 2>&1; rc=$?
  [ "$rc" = 0 ] || echo "exit $rc"
}
born_text() { born "$@" | python3 -c 'import json,sys; raw = sys.stdin.read(); print(json.loads(raw)["hookSpecificOutput"]["additionalContext"] if raw.strip() else "")'; }
OUT="$(born_text '[jane-roe]')"
expect_says "RED: the latest edits of letters to her are shown" "$OUT" "EDIT-JAN"
expect_says "…counted, and the log named" "$OUT" "the latest edits, 3 of 4 in docs/llm/letter-cuts.md"
expect_says "…a link is read as its words" "$OUT" "to Jane, the list · EDIT-JAN"
expect_says "RED: a cut line says it is cut" "$OUT" "[cut: "
expect_says "…no section in the card: lift the lesson there" "$OUT" "lift the lesson that will hold next time into people/jane-roe.md"
order="$(printf '%s\n' "$OUT" | grep -oE 'EDIT-[[:alnum:]]+' | tr '\n' ' ')"
[ "$order" = "EDIT-JAN EDIT-DEC20 EDIT-NOV " ] \
  && ok "RED: by date across sections and the new year; no ibid., bare name, two letters, two recipients, deleted letter" \
  || bad "RED: by date across sections and the new year; no ibid., bare name, two letters, two recipients, deleted letter" "$order"
OUT="$(born_text 'jane.roe@example.com')"
expect_says "RED: a recipient written as an address is the same person" "$OUT" "Lessons for \`jane-roe\`"
OUT="$(born_text 'john-doe')"
expect_says "RED: the card's section is shown" "$OUT" "warm, no orders"
case "$OUT" in *"private remark"*|*EDIT-*) bad "…and nothing past it, nobody else's line" "$OUT" ;; *) ok "…and nothing past it, nobody else's line" ;; esac
expect_says "…a heading inside a fence does not end it" "$OUT" "## not a heading"
OUT="$(born_text 'john.doe@example.com')"
case "$OUT" in "") ok "an address in someone else's prose names nobody" ;; *) bad "an address in someone else's prose names nobody" "$OUT" ;; esac
OUT="$(born_text 'kim-poe')"
expect_says "RED: a confidential card is named" "$OUT" "is confidential, not printed here"
case "$OUT" in *"secret manner"*|*EDIT-KIM*) bad "…its text and the edits are not printed" "$OUT" ;; *) ok "…its text and the edits are not printed" ;; esac
# Security review of the push, 2026-12-26: the former `trust: top` closes too, and
# a card nobody could settle may be a closed one.
printf -- '---\ntrust: top\n---\n# Old Lead\n\n## How to write\n\nold secret\n' > "$LS/people/old-lead.md"
OUT="$(born_text 'old-lead')"
expect_says "RED: \`trust: top\` is confidential too" "$OUT" "is confidential, not printed here"
case "$OUT" in *"old secret"*) bad "…its text is not printed" "$OUT" ;; *) ok "…its text is not printed" ;; esac
mkdir -p "$LS/people/team"; mv "$LS/people/kim-poe.md" "$LS/people/team/"
OUT="$(born_text 'kim-poe')"; expect_says "RED: a card in a subfolder is found, and closed" "$OUT" "is confidential, not printed here"
cp "$LS/people/team/kim-poe.md" "$LS/people/"
OUT="$(born_text 'kim-poe')"; expect_says "RED: two cards of one name — the edits are counted, not printed" "$OUT" "could not be settled"
case "$OUT" in *EDIT-KIM*|*"secret manner"*) bad "…neither text" "$OUT" ;; *) ok "…neither text" ;; esac
mv "$LS/people/team/kim-poe.md" "$LS/people/kim-poe.md"
printf -- '- 02.01 · [[t/comms/2026-01-02-zed-out|to Zed]] · EDIT-ZED\n' >> "$LS/docs/llm/letter-cuts.md"
letter_to_ 2026-01-02-zed-out 'zed@example.com'
OUT="$(born_text 'zed@example.com')"; expect_says "no card names the address — the edits are shown" "$OUT" "EDIT-ZED"
printf -- '---\nconfidential: true\n---\n# Zed\n\n**Email**: zed@example.com\n' > "$LS/people/zed.md"
OUT="$(born_text 'zed@example.com')"
case "$OUT" in *EDIT-ZED*) bad "RED: a card that only mentions the address leaves it unsettled" "$OUT" ;; *"could not be settled"*) ok "RED: a card that only mentions the address leaves it unsettled" ;; *) bad "RED: a card that only mentions the address leaves it unsettled" "$OUT" ;; esac
# …and by the review of the fix: a login in `to:`, and a mark written another way.
letter_to_ 2026-01-02-login-out 'zed_login'
printf -- '- 02.01 · [[t/comms/2026-01-02-login-out|to Zed]] · EDIT-LOGIN\n' >> "$LS/docs/llm/letter-cuts.md"
OUT="$(born_text 'zed_login')"; expect_says "a login no card names — the edits are shown" "$OUT" "EDIT-LOGIN"
printf -- '---\nconfidential: true\nidentity:\n  jira: zed_login\n---\n# Zed\n' > "$LS/people/zed.md"
OUT="$(born_text 'zed_login')"
case "$OUT" in *EDIT-LOGIN*) bad "RED: a login another card holds leaves it unsettled" "$OUT" ;; *"could not be settled"*) ok "RED: a login another card holds leaves it unsettled" ;; *) bad "RED: a login another card holds leaves it unsettled" "$OUT" ;; esac
for held in '@zed_login' '_zed_login_' 'zed_login@example.com'; do
  printf -- "---\nconfidential: true\n---\n# Zed\n\nWrites as $held in chats.\n" > "$LS/people/zed.md"
  OUT="$(born_text 'zed_login')"
  case "$OUT" in *EDIT-LOGIN*) bad "RED: …written as $held too" "$OUT" ;; *"could not be settled"*) ok "RED: …written as $held too" ;; *) bad "RED: …written as $held too" "$OUT" ;; esac
done
open=""; shut=""
for mark in 'Confidential: true' 'confidential: "true"' 'confidential: 1' 'confidential: on' 'confidential:' 'confidential: [true]' 'access:\n  confidential: true' 'access: {confidential: true}' '{trust: peer, confidential: true}' '- confidential: true' '? confidential\n: true' 'Trust: top' 'confidential: no\nconfidential: true'; do
  printf -- "---\ntrust: peer\n$mark\n---\n# Q\n\n## How to write\n\nQ-SECRET\n" > "$LS/people/q-q.md"
  OUT="$(born_text 'q-q')"; case "$OUT" in *Q-SECRET*) open="$open [$mark]" ;; *"is confidential"*) ;; *) open="$open [$mark: silent]" ;; esac
done
printf -- '\357\273\277---\nconfidential: true\n---\n# Q\n\n## How to write\n\nQ-SECRET\n' > "$LS/people/q-q.md"
OUT="$(born_text 'q-q')"; case "$OUT" in *Q-SECRET*) open="$open [BOM]" ;; esac
[ -z "$open" ] && ok "RED: any mark but an outright no closes the card" || bad "RED: any mark but an outright no closes the card" "printed with:$open"
for mark in 'confidential: false' 'confidential: no   # asked them' '# confidential: true'; do
  printf -- "---\ntrust: peer\n$mark\n---\n# Q\n\n## How to write\n\nQ-SECRET\n" > "$LS/people/q-q.md"
  OUT="$(born_text 'q-q')"; case "$OUT" in *Q-SECRET*) ;; *) shut="$shut [$mark]" ;; esac
done
[ -z "$shut" ] && ok "GREEN: an outright no leaves it open" || bad "GREEN: an outright no leaves it open" "closed with:$shut"
mv "$LS/people" "$LS/people.away"
OUT="$(born_text '[jane-roe]')"
case "$OUT" in *EDIT-*) bad "RED: no people directory — the lines by number only" "$OUT" ;; *"could not be settled"*) ok "RED: no people directory — the lines by number only" ;; *) bad "RED: no people directory — the lines by number only" "$OUT" ;; esac
mv "$LS/people.away" "$LS/people"
OUT="$(born_text 'nobody-here')"
case "$OUT" in "") ok "nothing known — silence" ;; *) bad "nothing known — silence" "$OUT" ;; esac
# A hand reads the HQ's card, and its own log only.
printf -- '---\ntrust: peer\n---\n# Pat\n\n## How to write (short)\n\nHQ-LESSON\n' > "$HQ/crew/pat.md"
mkdir -p "$HAND/t/comms" "$HAND/docs/llm" "$HQ/t/comms" "$HQ/docs/llm"
printf -- '---\nto: anna\n---\nx\n' | tee "$HAND/t/comms/2026-01-02-anna-out.md" > "$HQ/t/comms/2026-01-02-anna-out.md"
printf -- '- 02.01 · [[t/comms/2026-01-02-anna-out|to Anna]] · HAND-EDIT\n' > "$HAND/docs/llm/letter-cuts.md"
printf -- '- 02.01 · [[t/comms/2026-01-02-anna-out|to Anna]] · HQ-EDIT\n' > "$HQ/docs/llm/letter-cuts.md"
hq_answer hq-proj
OUT="$(born_text pat "$HAND")"; expect_says "RED: a hand sees the section of its HQ's card" "$OUT" "HQ-LESSON"
OUT="$(born_text anna "$HAND")"
expect_says "RED: …and the edits of its own log" "$OUT" "HAND-EDIT"
case "$OUT" in *HQ-EDIT*) bad "…not of the HQ's" "$OUT" ;; *) ok "…not of the HQ's" ;; esac
expect_says "…the card is the HQ's: brief it" "$OUT" "brief the HQ \`hq-proj\`"
# A log of another name, one that leads out of the project, one that cannot be read.
mkdir -p "$LS/.claude"; mv "$LS/docs/llm/letter-cuts.md" "$LS/docs/llm/cuts.md"
OUT="$(born_text '[jane-roe]')"; case "$OUT" in *EDIT-*) bad "no log at the default path — silence" "$OUT" ;; *) ok "no log at the default path — silence" ;; esac
printf '{"comms": {"letter-cuts": "docs/llm/cuts.md"}}\n' > "$LS/.claude/vdm-plugins.json"
OUT="$(born_text '[jane-roe]')"; expect_says "RED: comms.letter-cuts names the log" "$OUT" "EDIT-JAN"
cp "$LS/docs/llm/cuts.md" "$TMP/outside-cuts.md"
printf '{"comms": {"letter-cuts": "../outside-cuts.md"}}\n' > "$LS/.claude/vdm-plugins.json"
OUT="$(born_text '[jane-roe]')"; case "$OUT" in "") ok "a log outside the project is not read" ;; *) bad "a log outside the project is not read" "$OUT" ;; esac
printf '{"comms": {"letter-cuts": "docs/llm/cuts.md"}}\n' > "$LS/.claude/vdm-plugins.json"
printf '\377\376 broken' > "$LS/people/jane-roe.md"; chmod 000 "$LS/docs/llm/cuts.md"
OUT="$(born '[jane-roe]')"; case "$OUT" in "") ok "a log that cannot be read: silence, exit 0" ;; *) bad "a log that cannot be read: silence, exit 0" "$OUT" ;; esac
chmod 644 "$LS/docs/llm/cuts.md"
# Only the birth of a draft: not an edit, not a letter already sent, not a rewrite.
OUT="$(born john-doe "$LS" "draft: true" Edit)$(born john-doe "$LS" "sent: 2026-01-05")"
printf 'x' > "$LS/t/comms/2026-01-05-x-out.md"; OUT="$OUT$(born john-doe)"; rm "$LS/t/comms/2026-01-05-x-out.md"
case "$OUT" in "") ok "an edit, a sent letter, a rewrite: silence" ;; *) bad "an edit, a sent letter, a rewrite: silence" "$OUT" ;; esac
# The scaffold prints it under the level.
OUT="$(env -u ECHELON_BIN -u ECHELON_HOME VDM_INTERCOM_ROOT="$STORE" python3 "${COMMS_NEW_BIN:-$P/scripts/comms-new.py}" --project-root "$LS" --channel email --to john-doe --track t 2>&1)"; rc=$?
expect_exit "the scaffold writes the draft ⇒ exit 0" 0 "$rc"
expect_says "RED: …and prints the lessons under the recipient" "$OUT" "warm, no orders"

echo "== a short reply in one call: comms-new writes the text too =="
# The access layer, 2026-11-03, with the owner's word of 2026-10-29: a «Thanks,
# received» took three steps — the scaffold, an edit by hand, the mail draft.
# The file is made by the tool; the friction of a short reply is the template's.
NEWBIN="${COMMS_NEW_BIN:-$P/scripts/comms-new.py}"
lt_new() { OUT=$(cd "$LT" && env -u ECHELON_BIN -u ECHELON_HOME VDM_INTERCOM_ROOT="$TMP/lt-store" COMMS_TODAY="$TODAY" python3 "$NEWBIN" --project-root "$LT" "$@" 2>&1); return $?; }
printf -- '---\ntrust: team\nidentity:\n  email: anna@their.example\n---\n# Anna\n' > "$LT/people/anna.md"
printf '{"comms": {"letter-form": {"*": ["channel", "separator", "goal", "recipients"], "email": ["subject"]}}}\n' > "$LT/.claude/vdm-plugins.json"
SC="$LT/tracks/camp/comms/$TODAY-anna-out.md"; rm -f "$SC"
lt_new --channel email --to anna --name "Anna" --track tracks/camp --subject "RE: Access for the pilot" \
       --goal "Anna knows the access request reached us" --text "Thanks, received."; rc=$?
expect_exit "RED: a reply with its text, goal and subject is written in one call ⇒ exit 0" 0 "$rc"
body="$(cat "$SC" 2>/dev/null)"
expect_says "RED: …the text lies below the separator" "$body" $'\n---\n\nThanks, received.'
expect_not_says "RED: …in place of the placeholder" "$body" "Text to send, as it will go out."
expect_says "RED: …the goal is in the frontmatter" "$body" "goal: Anna knows the access request reached us"
expect_says "RED: …and so is the recipient, where a reader of the file finds it" "$body" $'\nto: anna\n'
expect_says "RED: …and the linter's verdict comes with the same call" "$OUT" "tracks/camp/comms/$TODAY-anna-out.md: ok"
expect_says "…the checklist and the recipient's level are printed as before" "$OUT" "trust: team"
lt_lint "$SC"; rc=$?
expect_exit "…a second run of the linter agrees ⇒ exit 0" 0 "$rc"
expect_says "RED: the file passes the linter with no edit by hand — checked, not skipped" "$OUT" "tracks/camp/comms/$TODAY-anna-out.md: ok"

rm -f "$SC"
lt_new --channel email --to anna --track tracks/camp --subject "RE: Access" --text "Thanks, received."; rc=$?
expect_exit "RED: written, and the form still owes a goal ⇒ exit 3" 3 "$rc"
expect_says "RED: …the linter says what is owed, in the same call" "$OUT" 'no `goal:`'
[ -f "$SC" ] && ok "…the file is there to be finished" || bad "…the file is there to be finished"

# A subject is often the one of the letter that came, and a name is whatever
# the caller holds: neither may open a line of its own in the file — a line
# break there writes a second separator, a 📎 section, a recipients line.
rm -f "$SC"
lt_new --channel email --to anna --name $'Anna\n\n## 📎 Attach\n\n- [ ] [far](../../../../lt-outside/far.pdf)' --track tracks/camp \
       --subject $'RE: Access\n\n---\n\n**To:** eve@their.example' --goal "Anna knows" --text "Thanks, received."; rc=$?
body="$(cat "$SC" 2>/dev/null)"
expect_says "RED: a subject with line breaks is written on its one line" "$body" $'\n**Subject**: RE: Access --- **To:** eve@their.example\n'
expect_says "RED: …and so is a name, in its heading" "$body" $'\n# → Anna ## 📎 Attach - [ ] [far](../../../../lt-outside/far.pdf)\n'
expect_says "RED: …the file has the one separator the scaffold wrote" "seps=$(grep -c '^---$' "$SC" 2>/dev/null)" "seps=3"
expect_says "RED: …and no 📎 section the caller did not write" "heads=$(grep -c '^## 📎' "$SC" 2>/dev/null)" "heads=0"

printf '{"comms": {}}\n' > "$LT/.claude/vdm-plugins.json"   # the default form: no separator asked
rm -f "$SC"
lt_new --channel telegram --to anna --track tracks/camp --text "Thanks, received."; rc=$?
expect_exit "GREEN: a channel whose form asks no separator ⇒ exit 0" 0 "$rc"
expect_says "RED: …a text is still set off by one: without it the heading would be sent too" "$(cat "$SC" 2>/dev/null)" $'# → anna\n\n---\n\nThanks, received.'

rm -f "$SC"
printf 'First paragraph, one line.\n\nSecond: with a colon and a # sign.\n\n' > "$TMP/lt-body.txt"
lt_new --channel email --to anna --track tracks/camp --subject "RE: Access" --goal "Why: the pilot starts #soon" --body "$TMP/lt-body.txt"; rc=$?
expect_exit "RED: a text of several paragraphs comes from a file ⇒ exit 0" 0 "$rc"
expect_says "RED: …as it stands, without the blank lines at its end" "$(cat "$SC" 2>/dev/null)" $'\n---\n\nFirst paragraph, one line.\n\nSecond: with a colon and a # sign.'
if python3 - "$P/scripts" "$SC" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import comms_frontmatter as fm
fm_text, _ = fm.split_frontmatter(open(sys.argv[2], encoding="utf-8").read())
sys.exit(0 if fm.parse(fm_text).get("goal") == "Why: the pilot starts #soon" else 1)
PY
then ok "RED: a goal with a colon and a # reads back word for word"; else bad "RED: a goal with a colon and a # reads back word for word" "$(head -8 "$SC" 2>/dev/null)"; fi
rm -f "$SC"
OUT=$(cd "$LT" && printf 'From stdin.\n' | env -u ECHELON_BIN VDM_INTERCOM_ROOT="$TMP/lt-store" COMMS_TODAY="$TODAY" python3 "$NEWBIN" --project-root "$LT" --channel email --to anna --track tracks/camp --subject "RE: x" --body - 2>&1); rc=$?
expect_exit "RED: \`--body -\` reads the text from stdin ⇒ exit 0" 0 "$rc"
expect_says "…and writes it" "$(cat "$SC" 2>/dev/null)" $'\n---\n\nFrom stdin.'
rm -f "$SC"
lt_new --channel email --to anna --track tracks/camp --text "a" --body "$TMP/lt-body.txt"; rc=$?
expect_exit "--text and --body together ⇒ exit 2" 2 "$rc"
expect_says "RED: …and it is said which" "$OUT" "--text or --body, not both"
lt_new --channel email --to anna --track tracks/camp --text "   "; rc=$?
expect_exit "an empty text ⇒ exit 2" 2 "$rc"
expect_says "RED: …refused as empty, not written as a letter of blanks" "$OUT" "the text is empty"
[ ! -e "$SC" ] && ok "…and nothing is written" || bad "…and nothing is written"
lt_new --channel email --to anna --track tracks/camp --body "$TMP/no-such-body.txt"; rc=$?
expect_exit "a body file that cannot be read ⇒ exit 2" 2 "$rc"
expect_says "RED: …named" "$OUT" "cannot read the text from"
[ ! -e "$SC" ] && ok "…and nothing is written" || bad "…and nothing is written"
lt_new --channel email --to anna --track tracks/camp --subject "RE: x" --cc boris --cc "vera@their.example" --text "Thanks."; rc=$?
expect_exit "GREEN: copies are named in the same call ⇒ exit 0" 0 "$rc"
expect_says "RED: …and land in the frontmatter as a list" "$(cat "$SC" 2>/dev/null)" $'\ncc:\n  - boris\n  - vera@their.example\n'
rm -f "$SC"
lt_new --channel email --to anna --track tracks/camp --subject "x"; rc=$?
expect_exit "GREEN: without a text the scaffold is what it was ⇒ exit 0" 0 "$rc"
expect_says "…the goal empty" "$(cat "$SC" 2>/dev/null)" $'\ngoal:\n'
expect_not_says "…and no linter verdict, since nothing is written to check yet" "$OUT" ": ok"
rm -f "$SC" "$TMP/lt-body.txt"

echo ""
echo "== drafted-by: the letter's file says which session drafted it =="
# The access layer's brief, 2026-11-06: a text the owner had sent was quoted back
# as the owner's own words, and an agent of another project had drafted it. The
# scaffold knows the project and the session — it writes them (crystal
# `owner-text-drafted-by`).
SID="0f0e0d0c-1111-4222-8333-444455556666"
DB="$TMP/db/Pilot Repo"; mkdir -p "$DB/t/comms" "$DB/.claude" "$DB/people"
( cd "$DB" && git init -q . && git remote add origin git@git.example.com:team/Pilot-App.git ) >/dev/null 2>&1
DB=$(cd "$DB" && pwd -P)
DL_="$DB/t/comms/$TODAY-anna-out.md"
db_new() { # db_new <session id or ""> [args…]
  local sid="$1"; shift; rm -f "$DL_"
  OUT=$(cd "$DB" && env -u ECHELON_BIN -u ECHELON_HOME CLAUDE_CODE_SESSION_ID="$sid" VDM_INTERCOM_ROOT="$TMP/db-store" COMMS_TODAY="$TODAY" \
        python3 "$NEWBIN" --project-root "$DB" --channel email --to anna --track t --subject "RE: Access" "$@" 2>&1)
}
db_field() { sed -n 's/^drafted-by: //p' "$DL_" 2>/dev/null; }
db_is() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected «$3», got «$2»"; fi; }
db_new "$SID" --goal "Anna knows" --text "Thanks, received."; rc=$?
expect_exit "a letter drafted in a session is written ⇒ exit 0" 0 "$rc"
db_is "RED: …and names its project and session, the id whole" "$(db_field)" "pilot-app/$SID"
expect_says "RED: …the linter takes the field" "$OUT" "$TODAY-anna-out.md: ok"
OUT=$(cd "$DB" && env -u ECHELON_BIN VDM_INTERCOM_ROOT="$TMP/db-store" python3 "$P/scripts/comms-letter.py" --json --project-root "$DB" "$DL_" 2>&1); rc=$?
expect_exit "…the letter reader takes it ⇒ exit 0" 0 "$rc"
expect_says "…the letter is still a draft with its text" "$OUT" '"text": "Thanks, received."'
expect_not_says "RED: …and nothing it hands to the sender carries the session" "$OUT" "$SID"
if [ -n "$(db_field)" ]; then ok "RED: …while the file does"; else bad "RED: …while the file does"; fi
OUT=$(cd "$DB" && HOME="$TMP/db-home" VDM_INTERCOM_ROOT="$TMP/db-store" bash "$REPO_ROOT/plugins/vdm/scripts/intercom.sh" send desk db-letter --first-contact --body "$DL_" 2>&1)
SENT_="$(cat "$TMP/db-store/desk/db-letter.md" 2>/dev/null)"
expect_says "a letter sent through intercom arrives with its text" "$SENT_" "Thanks, received."
expect_not_says "…and without the field" "$SENT_" "drafted-by"

printf '{"comms": {"pending-paths": ["t/**/*.md"]}}\n' > "$DB/.claude/vdm-plugins.json"
# The other readers of the header: `drafted-by:` is neither `draft:` nor a proof.
OUT=$(cd "$DB" && COMMS_TODAY=2026-10-21 python3 "$P/scripts/comms-pending.py" --all --project-root "$DB" 2>&1)
expect_says "…\`pending\` still lists the draft as unsent" "$OUT" "$TODAY-anna-out.md"
sed -i.bak "s/^draft: true$/sent: $TODAY/" "$DL_" && rm -f "$DL_.bak"
OUT=$(cd "$DB" && COMMS_TODAY=2026-10-21 python3 "$P/scripts/comms-pending.py" --all --project-root "$DB" 2>&1; echo ran)
expect_not_says "…and no longer once it is sent, the field staying" "$OUT" "$TODAY-anna-out.md"
OUT=$(payload Write "$DB/t/comms/$TODAY-boris-out.md" "$(sed 's/anna/boris/' "$DL_")" | bash "$GUARD" 2>&1); rc=$?
expect_exit "…a letter marked sent with the field and no proof is still refused ⇒ exit 2" 2 "$rc"
expect_says "…for the proof it lacks" "$OUT" "sent-proof"
rm -f "$DB/.claude/vdm-plugins.json"
db_new "" --goal "Anna knows" --text "Thanks, received."
expect_says "GREEN: no session known ⇒ the letter is written" "$(cat "$DL_" 2>/dev/null)" "Thanks, received."
expect_not_says "GREEN: …with no field: a project alone does not say an agent drafted it" "$(cat "$DL_")" "drafted-by"
db_new $'x\nsent: 2026-01-01'
expect_not_says "GREEN: a value that is no session id writes no field" "$(cat "$DL_")" "drafted-by"
expect_not_says "…and no line of its own" "$(cat "$DL_")" "sent:"

# The project is named the way intercom names it: the two are compared by eye.
db_same() { # db_same <what> <expected>
  db_new "$SID"
  local ic; ic=$(cd "$DB" && HOME="$TMP/db-home" bash "$REPO_ROOT/plugins/vdm/scripts/intercom.sh" identity 2>/dev/null)
  db_is "RED: $1 ⇒ $2" "$(db_field)" "$2/$SID"
  db_is "…the name intercom gives" "$ic" "$2"
}
for url in https://git.example.com/team/Pilot-App.git ssh://git@git.example.com/Pilot-App/ git@git.example.com:Pilot-App; do
  git -C "$DB" remote set-url origin "$url"; db_same "remote $url" "pilot-app"
done
printf '{"intercom": {"identity": "Pilot-Desk"}}\n' > "$DB/.claude/vdm-plugins.json"
db_same "a name set in the config wins" "pilot-desk"
rm -f "$DB/.claude/vdm-plugins.json"
git -C "$DB" remote remove origin
db_same "no remote: the repository's directory" "pilot repo"
git -C "$DB" remote add origin git@git.example.com:team/pilot-app.git
# A session of another project that writes into this one's tree is the author.
mkdir -p "$TMP/db/other" "$TMP/db/nowhere"; ( cd "$TMP/db/other" && git init -q . ) >/dev/null 2>&1
db_from() { rm -f "$DL_"; ( cd "$1" && env -u ECHELON_BIN CLAUDE_CODE_SESSION_ID="$SID" VDM_INTERCOM_ROOT="$TMP/db-store" COMMS_TODAY="$TODAY" \
  python3 "$NEWBIN" --project-root "$DB" --channel email --to anna --track t --subject x ) >/dev/null 2>&1; }
db_from "$TMP/db/other"; db_is "RED: a session of another project goes by its own name" "$(db_field)" "other/$SID"
db_from "$DB/t"; db_is "RED: a session deeper in the project goes by the project's" "$(db_field)" "pilot-app/$SID"
db_from "$TMP/db/nowhere"
expect_says "GREEN: from a directory that is no project the letter is written" "$(cat "$DL_" 2>/dev/null)" "draft: true"
expect_not_says "GREEN: …with no field" "$(cat "$DL_")" "drafted-by"
rm -rf "$DB/.git"
db_same "no git at all: the project's directory" "pilot repo"
db_from "$DB/t"; db_is "RED: …from a directory inside it too" "$(db_field)" "pilot repo/$SID"

echo ""
echo "== initiative: a letter the owner did not ask for says why we write =="
# Crystal `comms-initiative-letter` (program, 2026-11-10). No field is never a
# finding; a field that gives no reason leaves the owner nothing to decide by.
db_new "$SID" --goal "Anna knows" --initiative "Anna asked twice: \"who comes?\"" --text "Thanks, received."; rc=$?
expect_exit "a letter nobody asked for is written ⇒ exit 0" 0 "$rc"
db_ini() { python3 - "$P/scripts" "$DL_" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import comms_frontmatter as fm
print(fm.read(sys.argv[2])[0].get("initiative"))
PY
}
db_is "RED: …with today's date before the reason, word for word" "$(db_ini)" "$TODAY — Anna asked twice: \"who comes?\""
OUT=$(cd "$DB" && env -u ECHELON_BIN VDM_INTERCOM_ROOT="$TMP/db-store" python3 "$P/scripts/comms-letter.py" --json --project-root "$DB" "$DL_" 2>&1)
expect_not_says "RED: …and nothing handed to the sender carries it" "$OUT" "asked twice"
db_new "$SID" --initiative "2026-10-01 — the form is closed"
db_is "GREEN: a date of its own is kept, not doubled" "$(db_ini)" "2026-10-01 — the form is closed"
db_new "$SID"
expect_not_says "GREEN: without the flag the header has no such line" "$(cat "$DL_")" "initiative"
for empty in "" "2026-10-01" "2026-10-01 — "; do
  db_new "$SID" --initiative "$empty"; rc=$?
  expect_exit "RED: --initiative '$empty' gives no reason ⇒ refused" 2 "$rc"
  if [ -e "$DL_" ]; then bad "…and nothing is written" "$DL_ exists"; else ok "…and nothing is written"; fi
done
ini_lint() { # ini_lint <frontmatter lines>
  printf -- '---\n%s\n---\n\n# → Anna\n\nText.\n' "$1" > "$DL_"
  OUT=$(cd "$DB" && python3 "$P/scripts/comms-lint.py" --project-root "$DB" "$DL_" 2>&1); rc=$?
}
for v in "initiative:" 'initiative: ""' "initiative: true" "initiative: 2026-10-01" 'initiative: "2026-10-01 — "' \
         $'initiative:\n  - one' $'initiative: 2026-10-01 — goes on\n  to the next line'; do
  ini_lint $'draft: true\n'"$v"
  expect_exit "RED: «${v//$'\n'/⏎}» gives no reason ⇒ exit 1" 1 "$rc"
  expect_says "…and says what to write" "$OUT" '`initiative:` does not say why we write'
done
ini_lint $'sent: false\ninitiative:'
expect_exit "RED: a draft marked the other way round too" 1 "$rc"
for v in 'initiative: "2026-10-01 — nobody asked: the thread is closed"' "initiative: the form is closed" \
         $'initiative: |-\n  2026-10-01 — a: b'; do
  ini_lint $'draft: true\n'"$v"
  expect_exit "GREEN: «${v//$'\n'/⏎}» ⇒ exit 0" 0 "$rc"
  expect_says "GREEN: …checked and clean" "$OUT" ": ok"
done
ini_lint "draft: true"
expect_not_says "GREEN: no field — no finding" "$OUT" "initiative"
ini_lint $'draft: true\ninitiative: false'
expect_not_says "GREEN: …nor for false" "$OUT" "initiative"
ini_lint $'sent: 2026-10-01\ninitiative:'
expect_not_says "GREEN: a sent letter is history" "$OUT" "initiative"
db_new "$SID"

# The kept versions say which session wrote each text — the reader shows it.
VO=$(python3 - "$P/scripts" "$DL_" <<'PY'
import os, subprocess, sys
sys.path.insert(0, sys.argv[1])
import comms_versions as v
p = sys.argv[2]
v.save(p, "after Write", {"session_id": "s-one"})
for sid in ("s-one", "s-two"):
    open(p, "a").write(sid + "\n")
    v.save(p, "after Edit", {"session_id": sid})
print(subprocess.run([sys.executable, os.path.join(sys.argv[1], "comms-versions.py"), "list", p],
                     capture_output=True, text=True).stdout)
PY
)
expect_says "RED: \`list\` names the session of a version" "$VO" "session: s-one"
expect_says "RED: …and the next one, where it changes" "$VO" "session: s-two"
db_is "…each once, not at every version" "$(printf '%s\n' "$VO" | grep -c 'session: s-one')" "1"
rm -rf "$TMP/db" "$TMP/db-store" "$TMP/db-home"

echo ""
echo "== comms-letter: a letter's file read once — recipients, subject, text, attachments =="
# The access layer, 2026-11-03: one contract, one parser. It read the file
# itself, the subject from the frontmatter only — and two HQs of three write it
# as a line of the body (212 letters of 315 and 76 of 236). Whoever sets the
# forms (`comms.letter-form`) reads them for everyone.
LETTERBIN="${COMMS_LETTER_BIN:-$P/scripts/comms-letter.py}"
lt_read() { OUT=$(cd "$LT" && env -u ECHELON_BIN -u ECHELON_HOME VDM_INTERCOM_ROOT="$TMP/lt-store" python3 "$LETTERBIN" --json --project-root "$LT" "$@" 2>"$TMP/lt-err"); rc=$?; ERR=$(cat "$TMP/lt-err"); return $rc; }
# The expression is a literal of this file, never data read from a letter.
lt_json() { # lt_json <python expression over d> — prints its value
  printf '%s' "$OUT" | python3 -c 'import json, sys; d = json.load(sys.stdin); print(eval(sys.argv[1]))' "$1" 2>&1
}
printf -- '---\ntrust: peer\nidentity:\n  email:\n    - boris@their.example\n    - b.second@their.example\n---\n# Boris\n' > "$LT/people/boris.md"
printf -- '---\ntrust: team\nemail: Vera@their.example, vera.home@their.example  # the second is private\nphone: 555-0100\n---\n# Vera\n' > "$LT/people/vera.md"
printf -- '---\ntrust: team\nemail: gleb@their.example\n---\n# Gleb\n' > "$LT/people/gleb.md"

# The form with `to:` and the subject as a line of the body (two HQs of three).
RL="$LT/tracks/camp/comms/2026-11-06-anna-out.md"
cat > "$RL" <<'EOF'
---
draft: true
channel: Email (the pilot thread)
to: anna
cc:
  - "[[people/gleb|Gleb]]"
  - Vera Petrova <vera.work@their.example>
goal: Anna knows what we need
---

# → Anna

**Subject**: RE: Access for the pilot
**To:** Anna · **Cc:** Gleb, Vera · **Bcc:** —

## 📎 Attach before sending

- [ ] [[print/2026-11-07/sheet-one.pdf|sheet-one.pdf]] — made from [[print/adult-sheets|adult-sheets.md]]
- [x] [Agenda for Monday.pdf](attachments/agenda.pdf) — the agenda
- [ ] [The spec](https://example.com/spec.pdf) — a link

---

Hello Anna,

The sheets are attached.

---

A rule inside the text stays in it.
EOF
lt_read "$RL"; rc=$?
expect_exit "RED: a letter is read into JSON ⇒ exit 0" 0 "$rc"
expect_says "RED: the key set is the contract with whoever reads it" "$(lt_json 'sorted(d)')" \
  "['attachment_links', 'attachments', 'bcc', 'cc', 'channel', 'draft', 'file', 'notes', 'problems', 'recipients_line', 'sent', 'separator', 'subject', 'text', 'to']"
expect_says "…a recipient's keys" "$(lt_json 'sorted(d["to"][0])')" "['address', 'addresses', 'profile', 'slug', 'written']"
expect_says "…an attachment's keys" "$(lt_json 'sorted(d["attachments"][0])')" "['checked', 'name', 'path']"
expect_says "…a link's keys" "$(lt_json 'sorted(d["attachment_links"][0])')" "['checked', 'name', 'url']"
expect_says "…the line's keys" "$(lt_json 'sorted(d["recipients_line"])')" "['bcc', 'cc', 'to']"
expect_says "the file, from the project root" "$(lt_json 'd["file"]')" "tracks/camp/comms/2026-11-06-anna-out.md"
expect_says "the channel by its first word" "$(lt_json 'd["channel"]')" "email"
expect_says "a draft is said to be one" "$(lt_json '(d["draft"], d["sent"])')" "(True, None)"
expect_says "RED: the subject written as a line of the body is found" "$(lt_json 'd["subject"]')" "RE: Access for the pilot"
expect_says "RED: \`to:\` a slug — the address comes from the profile's identity.email" "$(lt_json '(d["to"][0]["slug"], d["to"][0]["address"], d["to"][0]["profile"])')" "('anna', 'anna@their.example', 'people/anna.md')"
expect_says "RED: \`cc:\` a wikilink to a profile is its slug; the address a top-level \`email:\`" "$(lt_json '(d["cc"][0]["slug"], d["cc"][0]["address"])')" "('gleb', 'gleb@their.example')"
expect_says "RED: \`cc:\` a name with an address is that address, and no slug" "$(lt_json '(d["cc"][1]["slug"], d["cc"][1]["address"], d["cc"][1]["written"])')" "(None, 'vera.work@their.example', 'Vera Petrova <vera.work@their.example>')"
expect_says "the recipients line is handed over as written, a dash as nothing" "$(lt_json '(d["recipients_line"]["to"], d["recipients_line"]["cc"], d["recipients_line"]["bcc"])')" "('Anna', 'Gleb, Vera', None)"
expect_says "RED: the text is what lies below the first separator, a later rule included" "$(lt_json 'd["text"]')" $'Hello Anna,\n\nThe sheets are attached.\n\n---\n\nA rule inside the text stays in it.'
expect_says "…and the separator is said to be there" "$(lt_json 'd["separator"]')" "True"
expect_says "RED: attachments come from 📎 — the first link of each item, from the project root" "$(lt_json '[a["path"] for a in d["attachments"]]')" "['print/2026-11-07/sheet-one.pdf', 'tracks/camp/comms/attachments/agenda.pdf']"
expect_says "…under the name the link gives the file" "$(lt_json '[a["name"] for a in d["attachments"]]')" "['sheet-one.pdf', 'Agenda for Monday.pdf']"
expect_says "…with the checkbox as it stands" "$(lt_json '[a["checked"] for a in d["attachments"]]')" "[False, True]"
expect_says "…a URL item apart from the files" "$(lt_json 'd["attachment_links"][0]["url"]')" "https://example.com/spec.pdf"
expect_says "…and nothing to report" "$(lt_json '(d["problems"], d["notes"])')" "([], [])"
if python3 - "$P/scripts" "$RL" "$OUT" <<'PY'
import json, sys
sys.path.insert(0, sys.argv[1])
import comms_unwrap
lines = open(sys.argv[2], encoding="utf-8").read().split("\n")
start, end = comms_unwrap.outgoing(lines)
sys.exit(0 if json.loads(sys.argv[3])["text"] == "\n".join(lines[start:end]).strip("\n") else 1)
PY
then ok "RED: the cut is the one the wrapped-paragraph check and \`intercom send --body\` make"; else bad "RED: the cut is the one the wrapped-paragraph check and \`intercom send --body\` make"; fi

# The form with `person:` and the subject in the frontmatter (the third HQ);
# its frontmatter also keeps a record the vendored parser refuses.
RP="$LT/tracks/camp/comms/2026-11-06-vera-out.md"
cat > "$RP" <<'EOF'
---
sent: false
channel: email
person: vera
subject: "Sheets for Saturday"
bcc: boris
record:
  files:
    sheet one.pdf: 5bb61d65dcd5
---

# → Vera

**Тема**: Sheets for Saturday

---

Vera, the sheets are ready.
EOF
lt_read "$RP"; rc=$?
expect_exit "RED: the \`person:\` form is read as well, past a key the parser refuses ⇒ exit 0" 0 "$rc"
expect_says "RED: \`person:\` is the recipient where there is no \`to:\`" "$(lt_json '(d["to"][0]["slug"], d["to"][0]["profile"])')" "('vera', 'people/vera.md')"
expect_says "RED: a profile with two addresses names both and picks neither" "$(lt_json '(d["to"][0]["address"], d["to"][0]["addresses"])')" "(None, ['vera@their.example', 'vera.home@their.example'])"
expect_says "the subject of the frontmatter, the same as the line" "$(lt_json 'd["subject"]')" "Sheets for Saturday"
expect_says "\`sent: false\` is a draft" "$(lt_json '(d["draft"], d["sent"])')" "(True, False)"
expect_says "a blind copy of the frontmatter is handed over" "$(lt_json '(d["bcc"][0]["slug"], d["bcc"][0]["addresses"])')" "('boris', ['boris@their.example', 'b.second@their.example'])"
expect_says "no 📎 section — no attachments" "$(lt_json '(d["attachments"], d["attachment_links"])')" "([], [])"
python3 - "$RP" <<'PY'
import sys
p = sys.argv[1]; t = open(p, encoding="utf-8").read()
open(p, "w", encoding="utf-8").write(t.replace("person: vera\n", "person: vera\nto: anna\n", 1))
PY
lt_read "$RP"; rc=$?
expect_says "RED: with both keys \`to:\` is the recipient" "$(lt_json '[r["slug"] for r in d["to"]]')" "['anna']"

# What makes a letter unfit to go out as read is a problem, and exit 1.
sed -i.bak 's/^subject: .*/subject: "Another subject"/' "$RP" && rm -f "$RP.bak"
lt_read "$RP"; rc=$?
expect_exit "RED: the subject of the frontmatter and the line of the body differ ⇒ exit 1" 1 "$rc"
expect_says "RED: …both are named, none is picked" "$(lt_json 'd["problems"]')" "«Another subject»"
expect_says "…the JSON is still printed, with no subject" "$(lt_json 'd["subject"]')" "None"
cat > "$RP" <<'EOF'
---
draft: true
channel: email
to: anna
attachments:
  - print/2026-11-07/sheet-two.pdf
---

# → Anna

**Subject**: Sheets
**To:** Anna · **Cc:** Gleb · **Bcc:** —

## 📎 Attach

- [ ] [[print/2026-11-07/sheet-one.pdf]] — one

---

Attached.
EOF
lt_read "$RP"; rc=$?
expect_exit "RED: the frontmatter and 📎 name different files ⇒ exit 1" 1 "$rc"
expect_says "RED: …the reader says what the linter says" "$(lt_json 'd["problems"]')" "name different files"
expect_says "RED: a copy named in the line and absent from the frontmatter is a problem too" "$(lt_json 'd["problems"]')" 'cc'
expect_says "…the files are still those of 📎" "$(lt_json '[a["path"] for a in d["attachments"]]')" "['print/2026-11-07/sheet-one.pdf']"
lt_lint "$RP"; rc=$?
expect_exit "…and the linter fails the same letter ⇒ exit 1" 1 "$rc"
printf -- '---\ndraft: true\nchannel: email\nto: anna\n---\n\n# → Anna\n\n**Subject**: x\n\n## 📎 Attach\n\n- [ ] [[print/2026-11-07/sheet-one.pdf]] — ours\n- [ ] [[print/door.pdf]] — leads out of the project\n- [ ] [far.pdf](../../../../lt-outside/far.pdf) — outside it\n\n---\n\nAttached.\n' > "$RP"
lt_read "$RP"; rc=$?
expect_exit "RED: a 📎 item whose file lies outside the project ⇒ exit 1" 1 "$rc"
expect_says "RED: …named in the problems, each of the two" "$(lt_json '"outside=%d" % len([p for p in d["problems"] if "which lies outside the project" in p])')" "outside=2"
expect_says "RED: …and never among the files to attach" "$(lt_json '[a["path"] for a in d["attachments"]]')" "['print/2026-11-07/sheet-one.pdf']"
printf -- '---\ndraft: true\nchannel: email\nto: anna\n---\n\n# → Anna\n\n**Subject**: x\n\n## 📎 Attach\n\n- [ ] [[print/2026-11-07/sheet-one.pdf]] — ours\n- [ ] [hosts](file:///etc/hosts) — a file by its URL\n\n---\n\nAttached.\n\n- [ ] [[print/2026-11-07/sheet-two.pdf]] — a checkbox of the text\n\n## 📎 From the letter we answer\n\n- [ ] [[tracks/camp/comms/attachments/agenda.pdf]] — quoted\n' > "$RP"
lt_read "$RP"; rc=$?
expect_exit "RED: a 📎 heading in the text, a \`file:\` link among the items ⇒ exit 1" 1 "$rc"
expect_says "RED: …the files are those above the separator only" "$(lt_json '"files=%s" % [a["path"] for a in d["attachments"]]')" "files=['print/2026-11-07/sheet-one.pdf']"
expect_says "RED: …a \`file:\` link is no link to hand over" "$(lt_json '"links=%s" % d["attachment_links"]')" "links=[]"
expect_says "RED: …and both are named" "$(lt_json '"named=%d" % len([p for p in d["problems"] if "below the separator" in p or "nor a web address" in p])')" "named=2"
expect_says "…the text keeps what was written below the separator" "$(lt_json 'd["text"]')" "From the letter we answer"
printf -- '---\ndraft: true\nchannel: sms\nto: anna\n---\n\n## 📎 Attach\n\n- [ ] [[print/2026-11-07/sheet-one.pdf]] — ours\n\nAttached.\n' > "$RP"
lt_read "$RP"; rc=$?
expect_exit "RED: a 📎 section and no separator: the checklist would be sent as text ⇒ exit 1" 1 "$rc"
expect_says "RED: …named among the service lines" "$(lt_json 'd["problems"]')" "the 📎 section"
printf -- '---\ndraft: true\nchannel: email\nto: anna\n---\n\n# → Anna\n\n**Subject**: x\n\n## 📎 Attach\n\n- [ ] [[print/2026-11-07/sheet-nine.pdf]] — never made\n\n---\n\nAttached.\n' > "$RP"
lt_read "$RP"; rc=$?
expect_exit "RED: a 📎 item with no file behind it ⇒ exit 1" 1 "$rc"
expect_says "…named in problems" "$(lt_json 'd["problems"]')" "sheet-nine.pdf"
expect_says "…and not among the attachments" "$(lt_json 'd["attachments"]')" "[]"
printf -- '---\ndraft: true\nchannel: email\nto: anna\nattachments:\n  - print/2026-11-07/sheet-one.pdf\n---\n\n# → Anna\n\n**Subject**: x\n\n---\n\nAttached.\n' > "$RP"
lt_read "$RP"; rc=$?
expect_exit "RED: files named only in the frontmatter, no 📎 section ⇒ exit 1" 1 "$rc"
expect_says "…the reader does not take them from there" "$(lt_json '(d["attachments"], "📎" in d["problems"][0])')" "([], True)"

# Notes do not fail the read: they say what the caller may want to know.
printf -- '---\ndraft: true\nchannel: telegram\nto:\n  - Nina from the board\n  - nobody-here\n---\n\nNo header and no separator: the whole body is the text.\n' > "$RP"
lt_read "$RP"; rc=$?
expect_exit "GREEN: a messenger note with a name for a recipient ⇒ exit 0" 0 "$rc"
expect_says "a name that is neither a slug nor an address is handed over as written" "$(lt_json '(d["to"][0]["written"], d["to"][0]["slug"], d["to"][0]["address"])')" "('Nina from the board', None, None)"
expect_says "a slug with no profile keeps the slug and has no address" "$(lt_json '(d["to"][1]["slug"], d["to"][1]["address"], d["to"][1]["profile"])')" "('nobody-here', None, None)"
expect_says "no separator — said, and the text is the whole body" "$(lt_json '(d["separator"], d["text"])')" "(False, 'No header and no separator: the whole body is the text.')"
rm -f "$SC"
lt_new --channel email --to anna --track tracks/camp --subject "x"
lt_read "$SC"; rc=$?
expect_exit "RED: a scaffold with no separator: its heading and subject line would be the text ⇒ exit 1" 1 "$rc"
expect_says "…said, with what to put where" "$(lt_json 'd["problems"]')" "no separator between the service lines"
rm -f "$SC"
printf '{"comms": {"labels": "ru", "letter-form": {"*": ["separator"]}}}\n' > "$LT/.claude/vdm-plugins.json"
lt_new --channel email --to anna --track tracks/camp --subject "x"
lt_read "$SC"; rc=$?
expect_exit "RED: a scaffold nobody wrote a text into is not a letter to send ⇒ exit 1" 1 "$rc"
expect_says "…the placeholder is named, in the project's wording" "$(lt_json 'd["problems"]')" "placeholder («Текст к отправке"
printf '{"comms": {}}\n' > "$LT/.claude/vdm-plugins.json"
rm -f "$SC"
lt_new --channel email --to anna --track tracks/camp --subject "RE: Access" --text "Thanks, received."
lt_read "$SC"; rc=$?
expect_exit "RED: the letter of one call reads back whole ⇒ exit 0" 0 "$rc"
expect_says "…its recipient, subject and text" "$(lt_json '(d["to"][0]["address"], d["subject"], d["text"])')" "('anna@their.example', 'RE: Access', 'Thanks, received.')"
rm -f "$SC"

printf 'No frontmatter here.\n' > "$RP"
lt_read "$RP"; rc=$?
expect_exit "a file with no frontmatter is not a letter ⇒ exit 2" 2 "$rc"
expect_silent "…nothing on stdout to be taken for an answer" "$OUT"
expect_says "RED: …the reason on stderr" "$ERR" "no frontmatter — a letter's file opens with one"
lt_read "$LT/tracks/camp/comms/no-such-out.md"; rc=$?
expect_exit "a file that is not there ⇒ exit 2" 2 "$rc"
expect_says "RED: …said so" "$ERR" "no such file"
OUT=$(cd "$TMP" && env -u ECHELON_BIN -u ECHELON_HOME VDM_INTERCOM_ROOT="$TMP/lt-store" python3 "$LETTERBIN" --json --project-root "$LT" "tracks/camp/comms/2026-11-06-anna-out.md" 2>/dev/null); rc=$?
expect_exit "RED: a path from the project root is taken, whatever the caller's directory ⇒ exit 0" 0 "$rc"
expect_says "…the same letter" "$(lt_json 'd["subject"]')" "RE: Access for the pilot"
lt_read "$TMP/lt-err"; rc=$?
expect_exit "a file outside the project ⇒ exit 2" 2 "$rc"
expect_says "RED: …said so" "$ERR" "outside the project"

# Five requests of the access layer, 2026-12-24 (crystal comms-letter-file-reader,
# DL #6): what the reader passed over without a word.
lt_mail() { # lt_mail <frontmatter lines> <lines above the separator> [<text>]
  printf -- '---\n%s\n---\n\n# → Anna\n\n**Subject**: x\n\n%s\n\n---\n\n%s\n' "$1" "$2" "${3:-Attached.}" > "$RP"
}
HEAD_OK=$'draft: true\nchannel: email\nto: anna'
ITEM_OK='- [ ] [[print/2026-11-07/sheet-one.pdf]] — ours'
ONE="['print/2026-11-07/sheet-one.pdf']"
hd_red() { # hd_red <label> <frontmatter> <what the problem says>
  lt_mail "$2" ""; lt_read "$RP"; rc=$?
  expect_exit "RED: $1 ⇒ exit 1" 1 "$rc"
  expect_says "RED: …named" "$(lt_json '" / ".join(d["problems"])')" "$3"
}
hd_red "\`sent:\` with its value a line below" $'channel: email\nto: anna\nsent:\n  2026-12-01' '`sent:` in the frontmatter has its value on the lines below'
hd_red "\`sent:\` with a list below" $'channel: email\nto: anna\nsent:\n  - 2026-12-01' '`sent:` in the frontmatter has its value on the lines below'
hd_red "\`sent:\` with a list at the key's own indent" $'channel: email\nto: anna\nsent:\n- 2026-12-01' '`sent:` in the frontmatter has its value on the lines below'
hd_red "\`channel:\` with its value a line below" $'draft: true\nto: anna\nchannel:\n  sms' '`channel:` in the frontmatter has its value on the lines below'
hd_red "a key in quotes, after a key nobody reads" $'draft: true\nchannel: email\nto: anna\ngoal: g\n"cc": gleb' '`cc:` in the frontmatter is written in quotes'
hd_red "a key with a space before its colon" $'draft: true\nchannel: email\nto: anna\ngoal: g\nbcc : gleb' '`bcc:` in the frontmatter is written in quotes or with a space'
hd_red "a repeated key" $'draft: true\nchannel: email\nto: anna\nto: gleb' '`to:` stands in the frontmatter more than once'
hd_red "a key repeated in another spelling" $'draft: true\nchannel: email\nto: anna\ncc: gleb\ngoal: g\n\'cc\': vera' '`cc:` stands in the frontmatter more than once'
lt_lint "$RP"; rc=$?
expect_exit "RED: …and the linter fails the same letter ⇒ exit 1" 1 "$rc"
expect_says "RED: …in the same words" "$OUT" '`cc:` stands in the frontmatter more than once'
hd_green() { lt_mail "$2" ""; lt_read "$RP"; rc=$?; expect_exit "GREEN: $1 ⇒ exit 0" 0 "$rc"; expect_says "…and nothing is named" "$(lt_json '(d["problems"], d["notes"])')" "([], [])"; }
hd_green "an ordinary header: lists, a block goal, an empty \`sent:\` with a comment under it" $'draft: true\nchannel: email\nto:\n  - anna\ncc: [gleb]\nsent:\n  # when it leaves\ngoal: |\n  "to": two halves\n  to: each on its line\nattachments: []'
hd_green "a record under \`draft:\`, as one HQ keeps it" $'channel: email\nto: anna\ndraft:\n  id: 42\n  to: anna'
hd_green "a key nobody reads, repeated or in quotes, is the project's own" $'draft: true\nchannel: email\nto: anna\n"note": a\nnote: b\ntags:\n  - to: x'
lt_mail $'channel: email\nto: anna\nsent: 2026-12-01\nsent-proof: owner' ""; lt_read "$RP"; rc=$?
expect_says "GREEN: an ordinary \`sent:\` reads as before" "$(lt_json '(d["sent"], d["problems"])')" "('2026-12-01', [])"

odd_red() { # odd_red <label> <line>
  lt_mail "$HEAD_OK" "$(printf '## 📎 Attach\n\n%s\n%s' "$ITEM_OK" "$2")"; lt_read "$RP"; rc=$?
  expect_exit "RED: 📎 $1 beside a good item ⇒ exit 1" 1 "$rc"
  expect_says "RED: …named once, and the good one is still attached" "$(lt_json '(len([p for p in d["problems"] if "is not an item" in p]), len(d["problems"]), [a["path"] for a in d["attachments"]])')" "(1, 1, $ONE)"
}
odd_red "a Cyrillic letter in the box" '- [х] [[print/2026-11-07/sheet-two.pdf]] — two'
odd_red "an empty box" '- [] [two](../../../print/2026-11-07/sheet-two.pdf) — two'
odd_red "no box, a wikilink" '- [[print/2026-11-07/sheet-two.pdf]]'
odd_red "no box, a markdown link" '- [two](../../../print/2026-11-07/sheet-two.pdf)'
odd_red "two blanks in the box" '- [  ] [[print/2026-11-07/sheet-two.pdf]]'
odd_red "no blank after the box" '- [ ][[print/2026-11-07/sheet-two.pdf]]'
odd_red "no bullet" '[ ] [[print/2026-11-07/sheet-two.pdf]]'
odd_red "a numbered box" '1. [ ] [[print/2026-11-07/sheet-two.pdf]]'
odd_red "another mark before a link" '- [-] [[print/2026-11-07/sheet-two.pdf]]'
lt_lint "$RP"; rc=$?
expect_exit "RED: …and the linter fails the same letter ⇒ exit 1" 1 "$rc"
lt_mail "$HEAD_OK" $'## 📎 Attach\n\n- [х] [[print/2026-11-07/sheet-two.pdf]]'; lt_read "$RP"; rc=$?
expect_says "RED: a section of odd items only names the item, not «no items»" "$(lt_json '(len(d["problems"]), "is not an item" in d["problems"][0])')" "(1, True)"
lt_mail "$HEAD_OK" "$(printf '## 📎 Attach\n\nBoth are final, see [[print/adult-sheets|the note]].\n\n%s\n  - [[print/adult-sheets|the note]] it was made from\n- made from [[print/adult-sheets|the note]]\n- [the site](https://example.com) has the rest\n- the second goes on Monday\n[1] printed on A4\n\n[1]: https://example.com' "$ITEM_OK")"; lt_read "$RP"; rc=$?
expect_exit "GREEN: explanations in the section are no items ⇒ exit 0" 0 "$rc"
expect_says "…only the item is attached" "$(lt_json '([a["path"] for a in d["attachments"]], d["attachment_links"])')" "($ONE, [])"

hid() { # hid <label> <section> — only sheet-one is attached, nothing named
  lt_mail "$HEAD_OK" "$2"; lt_read "$RP"; rc=$?
  expect_exit "RED: $1 ⇒ exit 0" 0 "$rc"
  expect_says "RED: …only what a view shows is attached" "$(lt_json '[a["path"] for a in d["attachments"]]')" "$ONE"
}
TWO='- [ ] [[print/2026-11-07/sheet-two.pdf]] — two'
hid "a 📎 item in a comment of several lines" "$(printf '## 📎 Attach\n\n%s\n<!--\n%s\n-->' "$ITEM_OK" "$TWO")"
hid "…in a comment of one line" "$(printf '## 📎 Attach\n\n<!-- %s -->\n%s' "$TWO" "$ITEM_OK")"
hid "…a link commented out before the item's own" "$(printf '## 📎 Attach\n\n- [ ] <!-- [[print/2026-11-07/sheet-two.pdf]] --> [[print/2026-11-07/sheet-one.pdf]]')"
hid "…in a code block" "$(printf '## 📎 Attach\n\n```\n%s\n```\n%s' "$TWO" "$ITEM_OK")"
hid "…in a longer fence that holds a shorter one" "$(printf '## 📎 Attach\n\n%s\n~~~~md\n~~~\n%s\n~~~~' "$ITEM_OK" "$TWO")"
hid "a whole 📎 section in a comment opens none" "$(printf '<!--\n## 📎 Old\n\n%s\n-->\n\n## 📎 Attach\n\n%s' "$TWO" "$ITEM_OK")"
hid "a heading in a code block closes none" "$(printf '## 📎 Attach\n\n```\n# a comment of a shell\n```\n\n%s' "$ITEM_OK")"
hid "GREEN: a comment mark in a code span, and one never closed, hide nothing" "$(printf '## 📎 Attach\n\nThe mark `<!--` and an arrow <!-- are text.\n\n%s' "$ITEM_OK")"
hid "GREEN: …nor does one in a code span with its closing pair further down" "$(printf '## 📎 Attach\n\nThe mark `<!--` opens a comment.\n\n%s\n\nThe mark `-->` closes it.' "$ITEM_OK")"
lt_mail "$HEAD_OK" "$(printf '<!--\n## 📎 Old\n\n%s\n-->' "$TWO")"; lt_read "$RP"; rc=$?
expect_exit "RED: a letter whose only 📎 is commented out attaches nothing ⇒ exit 0" 0 "$rc"
expect_says "…" "$(lt_json '(d["attachments"], d["problems"])')" "([], [])"
lt_mail "$HEAD_OK" "$ITEM_OK" $'Your form:\n\n```\n## 📎 Attach\n```'; lt_read "$RP"; rc=$?
expect_exit "GREEN: a 📎 heading quoted in a code block of the text is the text's ⇒ exit 0" 0 "$rc"
lt_mail "$HEAD_OK" $'<!-- old\n\n---\n\nmore -->'; lt_read "$RP"; rc=$?
expect_exit "RED: the first separator inside a comment ⇒ exit 1: the comment's tail would be the text" 1 "$rc"
expect_says "RED: …named" "$(lt_json 'd["problems"]')" "the first separator stands inside a"
lt_mail "$HEAD_OK" $'```\n___\n```'; lt_read "$RP"; rc=$?
expect_exit "GREEN: …inside a code block it is a note ⇒ exit 0" 0 "$rc"
expect_says "…said in the notes" "$(lt_json 'd["notes"]')" "stands inside a code block"

# `--hq`: the caller holds the access layer's answer, and asking again is most of
# the call. The stub answers one HQ and keeps a trace of being asked.
printf '#!/bin/sh\necho asked >> "%s"\nexit 1\n' "$TMP/lt-asked" > "$TMP/lt-layer"; chmod +x "$TMP/lt-layer"
lt_known() { OUT=$(cd "$LT" && ECHELON_BIN="$TMP/lt-layer" VDM_INTERCOM_ROOT="$TMP/lt-store" python3 "$LETTERBIN" --json --project-root "$LT" "$RP" "$@" 2>&1); return $?; }
lt_mail "$HEAD_OK" ""; rm -f "$TMP/lt-asked"
lt_known; [ -s "$TMP/lt-asked" ] && ok "control: without --hq the access layer is asked" || bad "control: without --hq the access layer is asked"
rm -f "$TMP/lt-asked"
lt_known --hq ""; rc=$?
expect_exit "RED: --hq with an empty value, a project that is its own HQ ⇒ exit 0" 0 "$rc"
expect_says "RED: …the address comes from its own people/" "$(lt_json '(d["to"][0]["address"], d["notes"])')" "('anna@their.example', [])"
[ ! -e "$TMP/lt-asked" ] && ok "RED: …and nobody was asked" || bad "RED: …and nobody was asked"
mkdir -p "$TMP/lt-store/_registry" "$TMP/lt-hq/people"
printf -- '---\nemail: anna.hq@their.example\n---\n' > "$TMP/lt-hq/people/anna.md"
printf '{"identity": "some-hq", "paths": ["%s"]}\n' "$TMP/lt-hq" > "$TMP/lt-store/_registry/some-hq.json"
lt_known --hq some-hq; rc=$?
expect_says "RED: --hq <identity> reads that HQ's people/" "$(lt_json 'd["to"][0]["address"]')" "anna.hq@their.example"
lt_known --hq no-such-hq; rc=$?
expect_says "RED: an HQ nobody knows is said, and no address is guessed" "$(lt_json '(d["to"][0]["address"], "no-such-hq" in d["notes"][0])')" "(None, True)"
[ ! -e "$TMP/lt-asked" ] && ok "…nobody was asked in either" || bad "…nobody was asked in either"
rm -rf "$TMP/lt-hq" "$TMP/lt-layer" "$TMP/lt-asked"
rm -rf "$LT" "$TMP/lt-err" "$TMP/lt-outside"

echo ""
echo "== comms-versions: no versions here — what the access layer keeps of the mail draft =="
# Crystal `letter-versions`: a draft made with no file has no versions here, and
# the access layer keeps its texts. Its `edited` is read, never a diff; `edited`
# missing is "not checked", not "no edits".
EL="$TMP/el"; mkdir -p "$EL/bin" "$EL/hq/t/comms"
( cd "$EL/hq" && git init -q . ) >/dev/null 2>&1
cat > "$EL/bin/echelon" <<'STUB'
#!/bin/bash
echo "$*" >> "$EL_CALLS"
[ "$1 $2 $4" = "drafts versions --json" ] || exit 2
cat "$EL_ANSWER"
STUB
chmod +x "$EL/bin/echelon"
export EL_CALLS="$EL/calls" EL_ANSWER="$EL/answer"
ELL="$EL/hq/t/comms/2026-12-01-petrov-out.md"
el_letter() { printf -- '---\n%s\n---\n\nText.\n' "$1" > "$ELL"; }
el_answer() { # el_answer <the last row's fields> [<file of the first row>]
  printf '{"project":"hq","chains":[{"kind":"mail","subject":"x","versions":[{"phase":"draft","at":"2026-12-01T10:00:00Z","text":"a","file":"%s"},{"phase":"sent","at":"2026-12-01T11:00:00Z","text":"b","message_id":"<m1@mail.example.com>",%s}]}]}' \
    "${2:-t/comms/2026-12-01-petrov-out.md}" "$1" > "$EL_ANSWER"
}
el_run() { : > "$EL_CALLS"; OUT=$(ECHELON_BIN="${EL_BIN:-$EL/bin/echelon}" python3 "$VERSIONS_CLI" "${@:-list}" "$ELL" 2>&1); }

el_letter $'channel: email\ndraft: true'
el_answer '"by":"pass","edited":true'
el_run list; rc=$?
expect_exit "no versions here is still exit 1" 1 "$rc"
expect_says "RED: the command that shows them is named, with the project's name" "$OUT" "drafts versions hq --json"
expect_says "RED: …this letter is found by its file" "$OUT" "this letter is there: 2 texts"
expect_says "RED: …and the owner's edit is read from \`edited\`" "$OUT" "the owner changed the words of what left"
el_run diff
expect_says "RED: \`diff\` says it too" "$OUT" "the owner changed the words of what left"
el_answer '"by":"pass","edited":true,"emphasis":"added"'; el_run list
expect_says "RED: emphasis alone is named as emphasis" "$OUT" "the owner added emphasis in what left, the words are the same"
el_answer '"by":"pass","edited":false,"emphasis":"same"'; el_run list
expect_says "an unedited letter is said to be unedited" "$OUT" "what left is the last draft, unedited"
el_answer '"by":"pass","behind":{"machine":"desk"}'; el_run list
expect_says "RED: \`behind\` ⇒ not checked, and whose data is late" "$OUT" "NOT CHECKED — the data of desk has not arrived here"
expect_not_says "…never «unedited»" "$OUT" "unedited"
el_answer '"by":"pass"'; el_run list
expect_says "RED: no \`edited\` at all ⇒ not checked" "$OUT" "NOT CHECKED"
el_answer '"via":"mail_send"'; el_run list
expect_not_says "GREEN: a letter the tool sent itself is not «not checked»" "$OUT" "NOT CHECKED"
el_answer '"by":"pass","edited":false' "t/comms/other-out.md"; el_run list
expect_says "a letter tied to no file: look by subject and recipient" "$OUT" "look by \`subject\` and \`to\`"
el_letter $'channel: email\nsent: 2026-12-01\nsent-proof: <m1@mail.example.com>'; el_run list
expect_says "RED: a renamed letter is found by its Message-ID" "$OUT" "this letter is there"
printf 'not json' > "$EL_ANSWER"; el_run list; rc=$?
expect_exit "an answer that cannot be read ⇒ still exit 1" 1 "$rc"
expect_says "RED: …and that is said" "$OUT" "is not known"

el_one() { expect_exit "GREEN: $1 — one line, as before" 1 "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')"; }
printf '{"project":"hq","chains":[]}' > "$EL_ANSWER"; el_run list
el_one "a project the access layer keeps no drafts of"
el_answer '"by":"pass","edited":true'
EL_BIN="$EL/no-such" el_run list; el_one "no access layer on this machine"
el_letter $'channel: telegram\ndraft: true'; el_run list; el_one "a letter by another channel"
expect_silent "…and the access layer is not asked" "$(cat "$EL_CALLS")"
el_letter 'draft: true'; el_answer '"by":"pass","edited":true' "t/comms/other-out.md"; el_run list
el_one "a letter with no channel, tied to none"
el_letter $'channel: email\ndraft: true'
vpay Write "$ELL" | bash "$VERSIONS_SH" >/dev/null 2>&1
el_run list; rc=$?
expect_exit "GREEN: versions are kept here ⇒ exit 0" 0 "$rc"
expect_silent "…and the access layer is not asked" "$(cat "$EL_CALLS")"
rm -rf "$EL"
unset EL_CALLS EL_ANSWER

printf '\ncomms: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
