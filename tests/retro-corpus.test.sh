#!/bin/bash
# retro-corpus.test.sh — the corpus a rules retrospective reads (crystal rules-retro).
#
# The script reads three facts out of the harness's transcripts, and each is a
# way the retrospective lies if it is read wrong: a turn the owner did not type
# taken for a correction; the assistant's words AFTER a turn shown as what it
# corrected; a rule charged with a failure in a session that never received it.
# The fixture is built from the record shapes the transcripts on this machine
# hold (2026-10-15), including the two that broke the first draft: turns older
# than `turnOrigin` carry only `origin.kind`, and a session that `cd`s away is
# still the project it started in.
#
# Run: bash tests/retro-corpus.test.sh   (exit 0 = all pass)
#
# @see plugins/vdm/scripts/retro-corpus.py

set -u

# Scrub git's per-invocation environment (see gates-harness-isolation.test.sh):
# run from inside a pre-commit gate, a harness inherits the commit's index.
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
# Overridable so the suite can be pointed at a copy and watched go red.
CORPUS="${RETRO_CORPUS_BIN:-$REPO_ROOT/plugins/vdm/scripts/retro-corpus.py}"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
expect_exit() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected exit $2, got $3"; fi; }
expect_says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3" ;; esac; }
expect_not_says() { [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there"; return; }; case "$2" in *"$3"*) bad "$1" "output should NOT mention: $3" ;; *) ok "$1" ;; esac; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t retrocorpus)
trap 'rm -rf "$TMP"' EXIT
P="$TMP/projects"

# Three sessions in two project directories. Every line is a record shape the
# harness writes; the comments say which way each one could mislead.
python3 - "$P" <<'PY'
import json, os, sys
root = sys.argv[1]
def w(proj, sid, recs):
    d = os.path.join(root, proj); os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, sid + ".jsonl"), "w", encoding="utf-8") as fh:
        for r in recs:
            r.setdefault("sessionId", sid)
            fh.write(json.dumps(r, ensure_ascii=False) + "\n")
def layer(heads, preview=False):
    body = "[vdm] Cross-project rules — each rule as its first paragraph.\n\n" + \
           "".join("## %s\nThe rule.\n\n" % h for h in heads)
    if preview:
        body = "<persisted-output>\nOutput too large (12KB). Full output saved to: /x/hook.txt\n\nPreview (first 2KB):\n" + body
    return {"type": "attachment", "attachment": {"type": "hook_success", "hookName": "SessionStart:startup",
            "hookEvent": "SessionStart", "content": body, "command": "\"${CLAUDE_PLUGIN_ROOT}/scripts/shared-rules.sh\""}}
def other_hook():
    return {"type": "attachment", "attachment": {"type": "hook_success", "hookEvent": "SessionStart",
            "content": "## Not a rule\nanother hook's heading", "command": "\"${CLAUDE_PLUGIN_ROOT}/scripts/other.sh\""}}
def a(text, cwd="/home/u/alpha"):
    return {"type": "assistant", "cwd": cwd, "message": {"content": [{"type": "text", "text": text}]}}
def h(text, ts, cwd="/home/u/alpha", **kw):
    r = {"type": "user", "cwd": cwd, "timestamp": ts, "turnOrigin": "human",
         "message": {"content": text}}
    r.update(kw); return r

A = "aaaaaaaa-1111-0000-0000-000000000000"
w("-home-u-alpha", A, [
    layer(["Rule one", "Rule two"]),
    other_hook(),
    a("I wrote the letter and sent it."),
    h("You did not send it, you drafted it.", "2026-10-01T10:00:00Z"),
    # Not the owner: an SDK caller, a peer session, a tool result, a meta line.
    {"type": "user", "cwd": "/home/u/alpha", "timestamp": "2026-10-01T10:01:00Z", "turnOrigin": "sdk",
     "message": {"content": "SDK PROMPT"}},
    {"type": "user", "cwd": "/home/u/alpha", "timestamp": "2026-10-01T10:02:00Z", "turnOrigin": "peer",
     "message": {"content": "PEER MESSAGE"}},
    {"type": "user", "cwd": "/home/u/alpha", "timestamp": "2026-10-01T10:03:00Z", "turnOrigin": "human",
     "message": {"content": [{"type": "tool_result", "content": "TOOL OUTPUT"}]}},
    h("META LINE", "2026-10-01T10:04:00Z", isMeta=True),
    # Typed by the owner, but harness markup: a `!` command.
    h("<bash-input>git push</bash-input>", "2026-10-01T10:05:00Z"),
    # A subagent's turn lives in the same file and is not the owner's.
    {"type": "user", "cwd": "/home/u/alpha", "timestamp": "2026-10-01T10:06:00Z", "turnOrigin": "human",
     "isSidechain": True, "message": {"content": "SIDECHAIN"}},
    # The session moved into a subdirectory; it is still alpha.
    a("Checked one file of five; nothing there.", cwd="/home/u/alpha/sub"),
    h("One of five is not \"nowhere\".\n### pasted heading", "2026-10-02T09:00:00Z", cwd="/home/u/alpha/sub"),
    a("LATER WORDS, said after the turn above"),
    # A compaction delivers the layer again, now with a third rule.
    layer(["Rule one", "Rule two", "Rule three"]),
    a("Here is the plan."),
    h("Fine.", "2026-10-03T09:00:00Z"),
])

B = "bbbbbbbb-2222-0000-0000-000000000000"
w("-home-u-beta", B, [
    # The harness put the layer into a file; the session saw the preview only.
    layer(["Rule one"], preview=True),
    {"type": "user", "cwd": "/home/u/beta", "timestamp": "2026-09-20T08:00:00Z",
     "origin": {"kind": "human"}, "message": {"content": [{"type": "text", "text": "Older turn, origin.kind only."}]}},
    # Neither field: cannot be attributed.
    {"type": "user", "cwd": "/home/u/beta", "timestamp": "2026-09-20T08:01:00Z",
     "message": {"content": "UNATTRIBUTED"}},
])

C = "cccccccc-3333-0000-0000-000000000000"
w("-home-u-beta", C, [
    a("Done.", cwd="/home/u/beta"),
    h("Why did you ask me that?", "2026-10-05T12:00:00Z", cwd="/home/u/beta"),
    # A compaction summary: the model wrote it, the harness marks it typed by a
    # human, and it retells the session's corrections — read, each would count
    # twice (58 such records on this machine, 2026-10-18).
    h("This session is being continued from a previous conversation. SUMMARY RETELLS "
      "\"Why did you ask me that?\"", "2026-10-05T12:30:00Z", cwd="/home/u/beta",
      isCompactSummary=True, isVisibleInTranscriptOnly=True),
    a("Here is the commit line again.", cwd="/home/u/beta"),
    # A slash command is markup, but its arguments are the owner's words:
    # `/vdm:learn <the correction>` (52 such turns in 10 projects, 2026-10-18).
    h("<command-message>vdm:learn</command-message>\n<command-name>/vdm:learn</command-name>\n"
      "<command-args>stop handing me the commit line</command-args>", "2026-10-05T13:00:00Z",
      cwd="/home/u/beta"),
    h("<command-name>/doctor</command-name>\n<command-message>doctor</command-message>\n"
      "<command-args></command-args>", "2026-10-05T13:01:00Z", cwd="/home/u/beta"),
])
PY

run() { OUT=$(python3 "$CORPUS" --projects-dir "$P" "$@" 2>&1); rc=$?; }
all() { cat "$1"/chunk-*.md 2>/dev/null; }

echo "== who typed it =="
run --out "$TMP/o1"; expect_exit "the corpus is written" 0 "$rc"
C1=$(all "$TMP/o1")
expect_says "RED: the owner's turn is read" "$C1" "OWNER: You did not send it, you drafted it."
expect_says "RED: a turn older than turnOrigin, with origin.kind: human, is the owner's" "$C1" "Older turn, origin.kind only."
expect_says "…and the summary counts six turns" "$OUT" "6 turn(s) by a person, 3 session(s), 2 project(s)"
for w in "SDK PROMPT" "PEER MESSAGE" "TOOL OUTPUT" "META LINE" "git push" "SIDECHAIN" "UNATTRIBUTED" "SUMMARY RETELLS" "/doctor"; do
  expect_not_says "RED: not the owner's words: $w" "$C1" "$w"
done
expect_says "RED: a slash command's arguments are the owner's words" "$C1" "OWNER: /vdm:learn stop handing me the commit line"
expect_says "…with the answer before them" "$C1" "ASSISTANT: Here is the commit line again."
expect_says "…and a compaction summary takes no number" "$C1" $'### cccccccc.2 · beta · 2026-10-05 · L0 · level unknown\nASSISTANT: Here is the commit line again.'

echo "== what it answered =="
expect_says "RED: a turn carries the assistant's words before it" "$C1" "ASSISTANT: Checked one file of five; nothing there."
expect_not_says "RED: …never the words after it" "$C1" "ASSISTANT: LATER WORDS"
expect_says "RED: a session that cd's away is still the project it started in" "$C1" "### aaaaaaaa.2 · alpha · 2026-10-02"
expect_not_says "…not the subdirectory" "$C1" "· sub ·"
expect_says "a pasted heading is indented, not the next entry" "$C1" "  ### pasted heading"

echo "== which rules the session had =="
L1=$(cat "$TMP/o1/layers.md")
# Layers are numbered as they first appear in date order: beta's preview
# (2026-09-20) is L1, alpha's first layer L2, its compaction L3.
expect_says "RED: the layer is read from the session's own attachment" "$L1" "## L2 — 2 rule(s)"
expect_not_says "RED: another hook's heading is not a rule" "$L1" "Not a rule"
expect_says "RED: a compaction's layer applies to the turns after it" "$C1" "### aaaaaaaa.3 · alpha · 2026-10-03 · L3"
expect_says "…and the turns before it keep the first" "$C1" "### aaaaaaaa.1 · alpha · 2026-10-01 · L2"
expect_says "RED: a preview delivered only the headings inside it, and says so" "$L1" "## L1 — 1 rule(s), the harness showed only a preview"
expect_says "RED: a session with no layer is L0" "$C1" "### cccccccc.1 · beta · 2026-10-05 · L0"
# Rule one reached alpha (three turns) and beta's preview (one); the third
# session had no layer.
expect_says "RED: the denominator counts each session once per rule" "$OUT" "$(printf '\t2\t4\t2/4\tRule one')"
expect_says "…and a rule that reached one session only" "$OUT" "$(printf '\t1\t1\t1/1\tRule three')"
expect_says "…and names the turns that had no layer" "$OUT" "(no rules layer in the session)"

echo "== two passes =="
run --out "$TMP/o2" --assistant-cap 0
C2=$(all "$TMP/o2")
expect_not_says "RED: --assistant-cap 0 leaves the answers out" "$C2" "ASSISTANT:"
expect_says "…and keeps the owner's turns" "$C2" "OWNER: Fine."
printf 'picked: cccccccc.1 and aaaaaaaa.2\n' > "$TMP/ids"
run --out "$TMP/o3" --only "$TMP/ids"
C3=$(all "$TMP/o3")
expect_says "RED: --only keeps the named turns" "$C3" "### cccccccc.1"
expect_not_says "RED: …and only them" "$C3" "aaaaaaaa.1 "
expect_says "RED: the denominator is still the whole corpus" "$OUT" "$(printf '\t2\t4\t2/4\tRule one')"
expect_says "…and the pick is counted" "$OUT" "kept: 2 of 2 id(s)"
run --out "$TMP/o4" --since 2026-10-02
C4=$(all "$TMP/o4")
expect_not_says "--since drops earlier turns" "$C4" "You did not send it"
expect_says "RED: …and an id does not shift when a window drops turns before it" "$C4" "### aaaaaaaa.2 · alpha · 2026-10-02"

echo "== chunks and refusals =="
run --out "$TMP/o5" --chunk-bytes 1
n=$(ls "$TMP/o5"/chunk-*.md | wc -l | tr -d ' ')
expect_exit "RED: a chunk smaller than an entry still holds one whole entry" 6 "$n"
expect_says "…and no entry is split" "$(cat "$TMP/o5/chunk-002.md")" "OWNER:"
run --projects-dir "$TMP/none" --out "$TMP/o6"
expect_exit "no transcripts ⇒ exit 2" 2 "$rc"
run --out "$TMP/o7" --since 2026-13
expect_exit "a malformed --since ⇒ exit 2" 2 "$rc"
echo "== the chunks are the owner's only =="
# They hold people's names and other projects' words (crystal rules-retro).
mode() { python3 -c 'import os, sys; print(oct(os.lstat(sys.argv[1]).st_mode & 0o777)[2:])' "$1"; }
expect_exit "RED: a chunk is readable by this user only" 600 "$(mode "$TMP/o1/chunk-001.md")"
expect_exit "RED: …and so is layers.md" 600 "$(mode "$TMP/o1/layers.md")"
expect_exit "RED: --out is closed to others" 700 "$(mode "$TMP/o1")"
mkdir -p "$TMP/tmpd"
OUT=$(TMPDIR="$TMP/tmpd" python3 "$CORPUS" --projects-dir "$P" 2>&1); rc=$?
d=$(printf '%s\n' "$OUT" | sed -n 's/^written: \(.*\) — layers.md.*/\1/p')
case "$d" in "$TMP/tmpd/vdm-retro-"?*) ok "RED: with no --out, a fresh directory under the temp dir" ;; *) bad "RED: with no --out, a fresh directory under the temp dir" "got: $d" ;; esac
expect_exit "RED: …created 0700" 700 "$(mode "$d")"
mkdir -p "$TMP/real"; ln -s "$TMP/real" "$TMP/link"
run --out "$TMP/link"
expect_exit "RED: an --out that is a symlink is refused" 2 "$rc"
mkdir -p "$TMP/o9"; printf 'keep\n' > "$TMP/victim"; ln -s "$TMP/victim" "$TMP/o9/chunk-001.md"
run --out "$TMP/o9"
expect_exit "RED: a symlink planted where a chunk goes is not followed" 2 "$rc"
expect_says "…and its target is untouched" "$(cat "$TMP/victim")" "keep"

echo "== a launch is not the owner's word =="
# The prompt a session was started with is marked `turnOrigin: human` whoever started it
# (intercom-session-start-counts-as-user-turn, DL #4). On 2026-12-26 589 of the corpus's
# 2357 turns were launches: 368 of them `/vdm:intercom check`.
L="$TMP/launches"
python3 - "$L" <<'PY'
import json, os, sys
root = os.path.join(sys.argv[1], "p"); os.makedirs(root)
BY = ", started by an agent (`@vdx_by` agent)"
def start(by="", kind=" 🔇 Focused session"):
    out = "[intercom] 🪪 You are `gamma` on `m-one`%s — aka: gamma.%s" % (by, kind)
    return {"type": "attachment", "attachment": {"type": "hook_success", "hookName": "SessionStart:startup",
            "hookEvent": "SessionStart", "content": "", "stdout": out}}
def h(text, day):
    return {"type": "user", "timestamp": "2026-12-%02dT10:00:00Z" % day, "turnOrigin": "human", "message": {"content": text}}
def a(text):
    return {"type": "assistant", "message": {"content": [{"type": "text", "text": text}]}}
def q(text, day, kind="human", **kw):
    ts = "2026-12-%02dT10:00:00Z" % day
    return {"type": "attachment", "timestamp": ts, "attachment": dict({"type": "queued_command", "prompt": text,
            "commandMode": "prompt", "origin": {"kind": kind}, "timestamp": ts}, **kw)}
CHECK = ("<command-message>vdm:intercom</command-message>\n<command-name>/vdm:intercom</command-name>\n"
         "<command-args>check</command-args>")
S = {
 "agentone": [start(BY), h("LAUNCH ONE", 10), a("Done.")],
 "agentown": [start(BY), h("LAUNCH TWO", 10), a("Done."), h("why so?", 12), h("LAUNCH TWO", 13)],
 "agentres": [start(BY), h("LAUNCH THREE", 10), start(), h("resumed by the owner", 12)],
 "mailonly": [start(kind=" 📮 Intercom session"), h(CHECK, 10)],
 "mailjoin": [start(kind=" 📮 Intercom session"), h(CHECK, 10), h("I joined it", 12)],
 "plainone": [start(), h("the owner's first", 10), h("the owner's second", 12)],
 "plainchk": [start(), h(CHECK, 10)],
 "quotedby": [start(), a("[intercom] 🪪 You are `gamma` on `m-one`" + BY),
              h("it printed: 🪪 You are `gamma` on `m-one`" + BY, 10), h("and stopped", 12)],
 "quotejsn": [h(json.dumps(start(BY), ensure_ascii=False), 10), h("what is this line?", 12)],
 "agentmid": [start(BY), h("LAUNCH FIVE", 10), q("typed mid-turn", 12)],
 "agentpee": [start(BY), h("LAUNCH SIX", 10), q("a peer's words", 12, "peer"), q("a task's words", 12, commandMode="task-notification"),
              q("a meta line", 12, isMeta=True)],
 "agentcmp": [start(BY), h("LAUNCH SEVEN", 10), dict(h("a summary retells the brief", 12), isCompactSummary=True),
              dict(h("a meta line", 12), isMeta=True), dict(h("a subagent's prompt", 12), isSidechain=True)],
 "agentquo": [start(BY), h("LAUNCH EIGHT", 10), h("it logs " + json.dumps({"isCompactSummary": True}, separators=(",", ":")), 12)],
 "agentlrn": [start(BY), h("LAUNCH FOUR", 10), h("<command-name>/vdm:learn</command-name>\n"
              "<command-args>do not hand me that line</command-args>", 12)],
}
for sid, recs in S.items():
    with open(os.path.join(root, sid + ".jsonl"), "w", encoding="utf-8") as fh:
        for r in recs:
            r = dict(r, sessionId=sid, cwd="/home/u/gamma")
            fh.write(json.dumps(r, ensure_ascii=False, separators=(",", ":")) + "\n")
PY
run --projects-dir "$L" --out "$TMP/l1"
CL=$(all "$TMP/l1")
expect_not_says "RED: a session an agent started, with one turn, is not in the corpus" "$CL" "### agentone"
expect_not_says "RED: …nor any launch" "$CL" "OWNER: LAUNCH ONE"
expect_says "RED: …the owner's turn after it is" "$CL" "OWNER: why so?"
expect_says "…under the number it had" "$CL" "### agentown.2 "
expect_not_says "RED: …the launch itself is not" "$CL" "### agentown.1 "
expect_says "…the same words typed later are the owner's" "$CL" "### agentown.3 "
expect_says "RED: a later start by the owner does not give the launch to them" "$CL" "### agentres.2 "
expect_not_says "…the launch is passed over there too" "$CL" "LAUNCH THREE"
expect_not_says "RED: an intercom session's launch is not the owner's" "$CL" "### mailonly"
expect_not_says "RED: …joined by the owner or not" "$CL" "### mailjoin.1 "
expect_says "…what they typed there is" "$CL" "OWNER: I joined it"
expect_says "an ordinary session: its first turn is the owner's" "$CL" "### plainone.1 "
expect_says "…and the second" "$CL" "### plainone.2 "
expect_says "…a check the owner typed as well" "$CL" "### plainchk.1 "
expect_says "RED: the start line quoted in a conversation passes nothing over" "$CL" "### quotedby.1 "
expect_says "RED: …its raw record pasted neither" "$CL" "### quotejsn.1 "
expect_says "a /vdm:learn of the owner's after a launch stays" "$CL" "OWNER: /vdm:learn do not hand me that line"
expect_says "RED: the summary names how many were passed over" "$OUT" "passed over: 10 launch prompt(s) nobody typed"
expect_says "…and counts the rest" "$OUT" "14 turn(s) by a person, 10 session(s)"
run --projects-dir "$L" --out "$TMP/l2" --since 2026-12-11
CL2=$(all "$TMP/l2")
expect_says "--since after the start: the owner's turn, by the same number" "$CL2" "### agentown.2 "
expect_not_says "RED: …and no turn is taken for the launch in its place" "$OUT" "passed over"
expect_says "…each of them" "$OUT" "10 turn(s) by a person, 9 session(s)"
printf 'agentown.2 agentown.1\n' > "$TMP/lids"
run --projects-dir "$L" --out "$TMP/l3" --only "$TMP/lids"
expect_says "a pick made before launches were passed over finds the same turn" "$(all "$TMP/l3")" "OWNER: why so?"
# The wake asks the same of the same transcripts, in shell: one rule in two languages.
COMMON="${INTERCOM_COMMON:-$REPO_ROOT/plugins/vdm/scripts/intercom-common.sh}"
for f in "$L"/p/*.jsonl; do
  s=$(basename "$f" .jsonl)
  w=$(bash -c '. "$1" 2>/dev/null; _intercom_typed_turns "$2"' _ "$COMMON" "$f" | grep -c .)
  c=$(printf '%s\n' "$CL" | grep -c "^### $s[.]")
  expect_exit "RED: whom to wake counts the owner's turns of $s as the corpus does" "$c" "$w"
done

echo "== words typed in the middle of a turn =="
# The harness keeps them as an attachment and writes no other record: 276 of the owner's
# turns on one machine, none in the corpus (owner-side-remarks-trace, DL #2).
Q="$TMP/queued"; mkdir -p "$Q/p"
python3 - "$Q/p/midturn1.jsonl" <<'PY'
import json, sys
def q(text, kind, **kw):
    return {"type": "attachment", "timestamp": "2026-12-20T10:01:00Z", "attachment": dict(
        {"type": "queued_command", "commandMode": "prompt", "origin": {"kind": kind}, "prompt": text}, **kw)}
recs = [{"type": "user", "timestamp": "2026-12-20T10:00:00Z", "turnOrigin": "human", "message": {"content": "start"}},
        {"type": "assistant", "message": {"content": [{"type": "text", "text": "Working on it."}]}},
        q("by the way, not that one", "human"), q("PEER QUEUED", "peer"),
        q("TASK QUEUED", "human", commandMode="task-notification"), q("META QUEUED", "human", isMeta=True)]
with open(sys.argv[1], "w", encoding="utf-8") as fh:
    for r in recs:
        fh.write(json.dumps(dict(r, sessionId="midturn1", cwd="/home/u/delta")) + "\n")
PY
run --projects-dir "$Q" --out "$TMP/q1"
CQ=$(all "$TMP/q1")
expect_says "RED: they are the owner's, with the answer before them" "$CQ" $'ASSISTANT: Working on it.\nOWNER: by the way, not that one'
expect_not_says "RED: another session's, a task's and the harness's are not" "$CQ" "QUEUED"

echo "== which model and effort the reply ran on =="
# From 2026-12-22 to 12-27 sessions ran at medium instead of xhigh and nobody saw it: the
# failures of those days were read as failures of rules (learn-retro-see-effort, DL #1).
V="$TMP/levels"; mkdir -p "$V/p"
python3 - "$V/p" <<'PY'
import json, os, sys
def req(model, effort, source="repl_main_thread", **kw):
    return dict({"type": "api-request", "querySource": source,
                 "params": {"model": model, "output_config": {"effort": effort} if effort else {}}}, **kw)
def layer(*heads):
    return {"type": "attachment", "attachment": {"type": "hook_success", "hookEvent": "SessionStart",
            "content": "[vdm] Cross-project rules\n\n" + "".join("## %s\nThe rule.\n\n" % h for h in heads),
            "command": "shared-rules.sh"}}
def a(text):
    return {"type": "assistant", "message": {"content": [{"type": "text", "text": text}]}}
def h(text):
    return {"type": "user", "timestamp": "2026-12-24T10:00:00Z", "turnOrigin": "human", "message": {"content": text}}
def q(text):
    return {"type": "attachment", "timestamp": "2026-12-24T10:00:00Z", "attachment": {"type": "queued_command",
            "commandMode": "prompt", "origin": {"kind": "human"}, "prompt": text}}
S = {
 # The level changes inside the session; what a side request or a subagent asked is not it.
 "lvlmoves": [layer("Rule one", "Rule two"), h("the task"), req("model-five", "xhigh"), a("One."), h("after xhigh"),
              req("model-six", "medium"), a("Two."), req("model-tiny", "low", "compact"),
              req("model-tiny", "low", isSidechain=True), h("after medium"), q("typed mid-turn"),
              req("model-six", "xhigh"), a("Three.")],
 "lvlsteady": [layer("Rule one"), req("model-five", "xhigh", "repl_main_thread:outputStyle:custom"), a("Done."), h("steady")],
 # Replies with no request recorded, and a request that names no effort: not known, not a default.
 "lvlnoreq": [layer("Rule one"), a("Done."), h("no request")],
 "lvlnoeff": [layer("Rule one"), req("model-tiny", None), a("Done."), h("no effort")],
 "lvlodd": [layer("Rule one"), {"type": "api-request", "querySource": "repl_main_thread", "params": None}, a("Done."), h("odd record")],
}
for sid, recs in S.items():
    with open(os.path.join(sys.argv[1], sid + ".jsonl"), "w", encoding="utf-8") as fh:
        for r in recs:
            fh.write(json.dumps(dict(r, sessionId=sid, cwd="/home/u/eps"), ensure_ascii=False, separators=(",", ":")) + "\n")
PY
run --projects-dir "$V" --out "$TMP/v1"; expect_exit "the corpus is written" 0 "$rc"
CV=$(all "$TMP/v1")
expect_says "RED: a turn carries the model and effort of the reply it answers" "$CV" $'### lvlmoves.2 · eps · 2026-12-24 · L1 · model-five xhigh\nASSISTANT: One.'
expect_says "RED: …the nearest request before it, not the first of the file, nor one after" "$CV" "### lvlmoves.3 · eps · 2026-12-24 · L1 · model-six medium"
expect_says "RED: …a turn typed mid-turn as well" "$CV" "### lvlmoves.4 · eps · 2026-12-24 · L1 · model-six medium"
expect_says "RED: the first turn answers nothing yet: not known" "$CV" "### lvlmoves.1 · eps · 2026-12-24 · L1 · level unknown"
expect_says "RED: a main thread with an output style is the main thread" "$CV" " · model-five xhigh"$'\nASSISTANT: Done.\nOWNER: steady'
expect_says "RED: no request recorded ⇒ unknown, no default" "$CV" $'· level unknown\nASSISTANT: Done.\nOWNER: no request'
expect_says "RED: a request that names no effort: its model, and unknown" "$CV" $'· model-tiny unknown\nASSISTANT: Done.\nOWNER: no effort'
expect_says "RED: a request of another shape breaks nothing" "$CV" "OWNER: odd record"
expect_says "RED: the summary counts turns per level, with the models" "$OUT" "$(printf '\txhigh\t2 turn(s) — model-five 2')"
expect_says "RED: …each level" "$OUT" "$(printf '\tmedium\t2 turn(s) — model-six 2')"
expect_says "RED: …and the ones not known, with how many came before any reply" "$OUT" "$(printf '\tunknown\t4 turn(s) — 1 before the first reply of the session')"
expect_says "RED: the table names a column per level, the highest first" "$OUT" "$(printf 'delivered\tsessions\tturns\txhigh\tmedium\tunknown\trule')"
# Rule one: five sessions, eight turns. lvlmoves is in all three columns and once in `sessions`.
expect_says "RED: a session with two levels is counted once in the total" "$OUT" "$(printf '\t5\t8\t2/2\t1/2\t4/4\tRule one')"
expect_says "RED: …and in each of its levels" "$OUT" "$(printf '\t1\t4\t1/1\t1/2\t1/1\tRule two')"
expect_says "…and the output says how to read that" "$OUT" "a session that changed its level is in each of its columns and once in \`sessions\`"
printf 'lvlmoves.3 lvlmoves.4 lvlmoves.2\n' > "$TMP/vids"
run --projects-dir "$V" --out "$TMP/v2" --only "$TMP/vids"
expect_says "RED: a pick is counted by level too" "$OUT" "kept by level: xhigh 1, medium 2"
expect_says "…against the whole corpus" "$OUT" "$(printf '\t5\t8\t2/2\t1/2\t4/4\tRule one')"

printf 'nothing here\n' > "$TMP/noids"
run --out "$TMP/o8" --only "$TMP/noids"
expect_exit "an --only file with no ids ⇒ exit 2" 2 "$rc"

printf '\nretro-corpus: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
