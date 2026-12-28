#!/bin/bash
# owner-remarks.test.sh — the owner's sentences with no trace in the project's files
# (crystal owner-side-remarks-trace).
#
# The list lies in two ways: a sentence that was never written down is missing from it,
# or "nothing found" is printed where nothing was looked at. The fixtures are invented
# remarks in the record shapes a transcript holds: a compaction's retelling, a session an
# agent started, another session of the same project beside it, a remark typed mid-turn.
#
# Run: bash tests/owner-remarks.test.sh   (exit 0 = all pass)
#
# @see plugins/vdm/scripts/owner-remarks.py, plugins/vdm/lib/owner_turns.py

set -u

# Scrub git's per-invocation environment (see gates-harness-isolation.test.sh):
# run from inside a pre-commit gate, a harness inherits the commit's index.
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true
unset CLAUDE_CONFIG_DIR VDM_INTERCOM_ROOT 2>/dev/null || true

# Nor the machine's git config: git 2.54 runs a hook declared there
# (`hook.<name>.command`) on every commit, a fixture's included — the case is
# in tests/gates.test.sh.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Overridable so the suite can be pointed at a copy of the plugin and watched go red.
PLUGIN="${OWNER_REMARKS_PLUGIN:-$REPO_ROOT/plugins/vdm}"
BIN="$PLUGIN/scripts/owner-remarks.py"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
expect_exit() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected exit $2, got $3"; fi; }
expect_says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3" ;; esac; }
expect_not_says() { [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there"; return; }; case "$2" in *"$3"*) bad "$1" "output should NOT mention: $3" ;; *) ok "$1" ;; esac; }

# Every path below hangs on this directory: without it the suite does not start.
TMP=$(mktemp -d 2>/dev/null || mktemp -d -t ownerremarks) || exit 1
[ -n "$TMP" ] && [ -d "$TMP" ] || exit 1
trap 'rm -rf "${TMP:?}"' EXIT
export HOME="$TMP/home" TZ=America/New_York
ROOT="$TMP/work/alpha"
T="$HOME/.claude/projects/-work-alpha"
STORE="$HOME/.claude/vdm/intercom"
mkdir -p "$ROOT/.git" "$ROOT/docs/sub" "$ROOT/node_modules/x" "$T/memory" "$STORE/beta/_done"

python3 - "$T" "$ROOT" <<'PY'
import json, os, sys
d, root = sys.argv[1:3]
def w(sid, recs, cwd=root):
    with open(os.path.join(d, sid + ".jsonl"), "w", encoding="utf-8") as fh:
        for r in recs:
            fh.write(json.dumps(dict({"sessionId": sid, "cwd": cwd}, **r), ensure_ascii=False) + "\n")
def h(text, ts="2026-12-20T15:00:00Z", **kw):
    return dict({"type": "user", "timestamp": ts, "turnOrigin": "human", "message": {"content": text}}, **kw)
def queued(text, kind="human", ts="2026-12-20T15:05:00Z", **kw):
    return {"type": "attachment", "timestamp": ts, "attachment": dict(
        {"type": "queued_command", "commandMode": "prompt", "origin": {"kind": kind}, "prompt": text}, **kw)}
def start(by=""):
    return {"type": "attachment", "attachment": {"type": "hook_success", "hookEvent": "SessionStart",
            "stdout": "[intercom] 🪪 You are `alpha` on `m-one`%s — aka: alpha." % by}}
BY = ", started by an agent (`@vdx_by` agent)"
w("aaaa-1", [
    start(),
    h("The monthly garden committee meeting we simply ignore. Fine by me.\nThe blue fence is painted before the first frost."),
    {"type": "assistant", "message": {"content": [{"type": "text", "text": "Assistant prose of many plain words here."}]}},
    queued("by the way the orange ladder goes back to Petrov"),
    queued([{"type": "text", "text": "and the copper kettle stays with John Doe"}], ts="2026-12-20T15:06:00Z"),
    queued("a peer session wrote these seven words", kind="peer"),
    queued("a finished task wrote these seven words", commandMode="task-notification"),
    h("RETOLD the owner wanted a purple gate painted", isCompactSummary=True),
    h("a subagent was told these seven words", isSidechain=True),
    h("<command-name>/vdm:learn</command-name>\n<command-args>never water the cactus on Sundays please</command-args>",
      ts="2026-12-22T03:30:00Z"),
    h("Look at this\n<pasted_content id=\"1\">\nsomebody else wrote this pasted line entirely\n</pasted_content>\n"
      "```\nfenced output of some command is not speech\n```\n<system-reminder>a hook added these several plain words</system-reminder>",
      ts="2026-12-22T15:00:00Z"),
    {"type": "user", "timestamp": "2026-12-22T15:01:00Z", "message": {"content": [{"type": "tool_result", "content": "x"}]},
     "toolUseResult": {"answers": {"Which one?": "the second one with a long comment"}}},
])
w("bbbb-2", [start(), h("the neighbour session wants a marble staircase instead", ts="2026-12-23T15:00:00Z")])
w("cccc-3", [start(BY), h("read the brief and do the step it names")])
w("dddd-4", [start(BY), h("read the brief and do the step it names"), h("the owner joined and wants wider margins")])
w("eeee-5", [h("Ok. Go on.")])
w("ffff-6", [h("the session ran in a home and not in a project")], cwd=os.path.expanduser("~"))
w("gggg-7", [h("this project was moved away some time ago")], cwd="/nonexistent/project")
w("hhhh-8", [h("the only sentence here is written down already")])
PY

run() { OUT=$(cd "$TMP" && CLAUDE_CODE_SESSION_ID="$SID" python3 "$BIN" "$@" 2>&1); rc=$?; }
SID=aaaa-1

echo "== a sentence with no trace is printed, and only the owner's =="
run; expect_exit "a list is not a refusal" 0 "$rc"
expect_says "RED: the count: found, of how many, whose" "$OUT" "owner-remarks: 5 of 5 sentence(s) without a trace — session aaaa-1, 5 turn(s) of the owner since 2026-12-20"
expect_says "RED: a sentence is printed" "$OUT" "· The monthly garden committee meeting we simply ignore."
expect_says "RED: …under its local time" "$OUT" "--- 2026-12-20 10:00 EST"
expect_says "RED: a remark typed mid-turn is the owner's" "$OUT" "· by the way the orange ladder goes back to Petrov"
expect_says "RED: …in parts as well" "$OUT" "· and the copper kettle stays with John Doe"
expect_says "RED: a slash command's arguments are, without its name" "$OUT" "· never water the cactus on Sundays please"
for w in "Assistant prose" "a peer session" "a finished task" "RETOLD" "a subagent" "somebody else wrote" "fenced output" "a hook added" "marble staircase"; do
  expect_not_says "RED: not the owner's words here: $w" "$OUT" "$w"
done
expect_says "RED: what was not judged is named" "$OUT" "not judged: 2 of fewer than 5 words, 2 pasted block(s), 1 answer(s) in question dialogs"
expect_says "RED: each line wants a home" "$OUT" "Give each line the file that holds it"
expect_says "…the project it looked in is named" "$OUT" "$ROOT"

echo "== what is a trace =="
gone() { run; expect_not_says "$1" "$OUT" "$2"; }
kept() { run; expect_says "$1" "$OUT" "$2"; }
FENCE="The blue fence is painted"
printf 'Решение: «The **blue** fence\n> is painted» — в четверг\n' > "$ROOT/docs/plan.md"
gone "RED: four words in a row, across markup and a line break, uncommitted" "$FENCE"
expect_says "RED: …and the count drops" "$OUT" "4 of 5 sentence(s)"
printf 'the blue, then a fence; painted\n' > "$ROOT/docs/plan.md"
kept "RED: the same words not in a row are no trace" "$FENCE"
printf 'the blue fence is painted\n' > "$ROOT/docs/plan.md"; touch -t 202612010000 "$ROOT/docs/plan.md"
kept "RED: a file older than the session is no trace" "$FENCE"
for f in docs/a.sync-conflict-20261220-100000-ABC.md docs/session.jsonl docs/dump.json docs/run.log node_modules/x/readme.md; do
  printf 'the blue fence is painted\n' > "$ROOT/$f"; kept "RED: no trace: $f" "$FENCE"; rm "${ROOT:?}/${f:?}"
done
printf 'the blue fence is painted\0' > "$ROOT/docs/blob.bin"; kept "a binary file is no trace" "$FENCE"
run; printf '%s\n' "$OUT" > "$ROOT/docs/list.txt"
kept "RED: the command's own saved output is no trace" "$FENCE"
printf '# the blue fence is painted\n' > "$ROOT/docs/sub/x.sh"; gone "a comment in code is" "$FENCE"; : > "$ROOT/docs/sub/x.sh"

echo "== the homes outside the project =="
printf 'the blue fence is painted\n' > "$T/memory/fence.md"; gone "RED: the project's memory" "$FENCE"; : > "$T/memory/fence.md"
printf 'the blue fence is painted\n' > "$HOME/.claude/vdm/rules.md"; gone "RED: the shared rules" "$FENCE"; : > "$HOME/.claude/vdm/rules.md"
letter() { printf -- '---\nfrom: alpha\nfrom-session: %s\n---\n\nthe blue fence is painted\n' "$1"; }
L="$STORE/beta/_done/fence.md"
letter aaaa-1 > "$L"; gone "RED: a letter this session sent" "$FENCE"
letter bbbb-2 > "$L"; kept "RED: …another session's is not" "$FENCE"
mkdir -p "$HOME/moved/beta"; letter aaaa-1 > "$HOME/moved/beta/fence.md"
kept "a store nobody named is not read" "$FENCE"
printf '{"intercom": {"root": "~/moved"}}\n' > "$HOME/.claude/vdm-plugins.json"
gone "RED: a store the config moved" "$FENCE"; printf '{}\n' > "$HOME/.claude/vdm-plugins.json"
export VDM_INTERCOM_ROOT="$HOME/moved"; gone "RED: …or the environment" "$FENCE"; unset VDM_INTERCOM_ROOT

echo "== whose session =="
SID=bbbb-2; run
expect_says "RED: a session beside it gets its own words" "$OUT" "marble staircase"
expect_not_says "RED: …and none of this one's" "$OUT" "garden committee"
SID=dddd-4; run
expect_says "RED: an agent's session the owner joined: their turn" "$OUT" "1 of 1 sentence(s)"
expect_not_says "RED: …and not its launch" "$OUT" "read the brief"
SID=aaaa-1; run --since 2026-12-21
expect_says "RED: --since is a local day" "$OUT" "1 of 1 sentence(s) without a trace — session aaaa-1, 2 turn(s) of the owner since 2026-12-21"
run --transcript "$T/bbbb-2.jsonl"; expect_says "a transcript by name" "$OUT" "marble staircase"
mkdir -p "$TMP/other"; printf 'the blue fence is painted\n' > "$TMP/other/x.md"
run --root "$ROOT" --root "$TMP/other"; expect_not_says "RED: work recorded in a second repository" "$OUT" "$FENCE"

echo "== nothing found is not everything recorded =="
SID=hhhh-8; printf 'The only sentence here is written down already.\n' > "$ROOT/docs/x.md"; run
expect_says "RED: none lost says how many it looked at" "$OUT" "0 of 1 sentence(s) without a trace"
expect_says "RED: …and that a trace proves little" "$OUT" "does not say the record is right"
expect_not_says "…and asks for no home" "$OUT" "Give each line"
SID=eeee-5; run
expect_says "RED: only short words: nothing was judged, and it says so" "$OUT" "No sentence was long enough to judge"
expect_exit "…it did look" 0 "$rc"
refused() {
  expect_exit "RED: $1 ⇒ exit 2" 2 "$rc"
  expect_says "RED: …$1: said" "$OUT" "NOT CHECKED — $2"
  expect_says "…and the claim is refused" "$OUT" "Do not say that everything is recorded."
}
SID=cccc-3; run; refused "an agent's session, the owner silent" "no turn typed by the owner in session cccc-3 (the prompt it was started with is not theirs)"
SID=zzzz-0; run; refused "no transcript" "no transcript of session zzzz-0"
SID=; run; refused "no session id" "this session's id is not known"
SID='../aaaa-1'; run; refused "an id that is a path" "this session's id is not known"
SID=ffff-6; run; refused "a session outside any project" "the session did not start in a project"
SID=gggg-7; run; refused "a project that is not there" "no directory /nonexistent/project"
SID=aaaa-1; run --since 21.12; refused "a malformed --since" "--since wants YYYY-MM-DD"

echo "== it writes nothing =="
SID=aaaa-1
sums() { (cd "$TMP" && find . -type f -exec cksum {} + | sort); }
before=$(sums); run
if [ "$before" = "$(sums)" ]; then ok "RED: not a file changed or added"; else bad "RED: not a file changed or added"; fi
# On a copy: beside the plugin itself any other reader of the lib may have left bytecode
# (2026-12-27: it did, and the suite blamed this script).
mkdir "$TMP/clean"; cp -R "$PLUGIN/scripts" "$PLUGIN/lib" "$TMP/clean/"; rm -rf "$TMP/clean/scripts/__pycache__" "$TMP/clean/lib/__pycache__"
(cd "$TMP" && CLAUDE_CODE_SESSION_ID="$SID" python3 "$TMP/clean/scripts/owner-remarks.py" >/dev/null 2>&1); rc=$?
if [ "$rc" -le 1 ] && [ ! -e "$TMP/clean/lib/__pycache__" ]; then ok "RED: …nor bytecode beside the plugin"; else bad "RED: …nor bytecode beside the plugin" "rc $rc, $(ls "$TMP/clean/lib/__pycache__" 2>&1)"; fi

echo "== the skills call it =="
for s in wrap crystal-bud; do
  text=$(tr '\n' ' ' < "$PLUGIN/skills/$s/SKILL.md")
  expect_says "RED: $s runs it" "$text" '"${CLAUDE_PLUGIN_ROOT}/scripts/owner-remarks.py"'
  expect_says "RED: $s: a trace is not a right record" "$text" "A trace is not a right record"
done
expect_says "RED: crystal-bud: a remark goes where the next step looks" "$text" "where the next step will look for it"

printf '\nowner-remarks: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
