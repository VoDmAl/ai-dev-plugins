#!/bin/bash
# session-level.test.sh — which model and effort a session's replies ran on
# (crystal learn-retro-see-effort).
#
# `/vdm:learn` asks before it writes a rule: a failure at a level below the one
# asked for is told apart from a failure at that level. Each fact here is a way
# to tell it wrong: the first level of a session taken for the one the failed
# reply ran on; a request of a side thread taken for the reply's; a level made up
# where the transcript holds none; a level compared with a setting nobody has.
#
# vdx is a stub that prints the one line the script reads; no session is started.
#
# Run: bash tests/session-level.test.sh   (exit 0 = all pass)
#
# @see plugins/vdm/scripts/session-level.py, plugins/vdm/lib/reply_level.py

set -u

# Scrub git's per-invocation environment (see gates-harness-isolation.test.sh):
# run from inside a pre-commit gate, a harness inherits the commit's index.
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID CLAUDE_EFFORT CLAUDE_CONFIG_DIR 2>/dev/null || true

# Nor the machine's git config: git 2.54 runs a hook declared there
# (`hook.<name>.command`) on every commit, a fixture's included — the case is
# in tests/gates.test.sh.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Overridable so the suite can be pointed at a copy and watched go red.
LEVEL="${SESSION_LEVEL_BIN:-$REPO_ROOT/plugins/vdm/scripts/session-level.py}"
SKILLS="$REPO_ROOT/plugins/vdm/skills"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "no «$3» in: ${2:0:400}" ;; esac; }
says_not() { [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there"; return; }; case "$2" in *"$3"*) bad "$1" "should not say «$3»: $2" ;; *) ok "$1" ;; esac; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t sessionlevel)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" TZ=UTC
P="$HOME/.claude/projects/-home-u-zeta"; mkdir -p "$P" "$TMP/zeta" "$TMP/bin" "$TMP/none"

python3 - "$P" "$TMP/zeta" <<'PY'
import json, os, sys
root, cwd = sys.argv[1:]
def req(at, model, effort, source="repl_main_thread", **kw):
    return dict({"type": "api-request", "timestamp": "2026-12-24T%s:00.336Z" % at, "querySource": source,
                 "params": {"model": model, "output_config": {"effort": effort}}}, **kw)
def said(text):
    return {"type": "assistant", "message": {"content": [{"type": "text", "text": text}]}}
def start(kind):
    return {"type": "attachment", "attachment": {"type": "hook_success", "hookEvent": "SessionStart", "content": "",
            "stdout": "[intercom] 🪪 You are `zeta` on `m-one` — aka: zeta. " + kind}}
S = {
 "aaaa1111-moves": [req("10:00", "model-five", "xhigh"), req("10:30", "model-five", "xhigh"), req("12:00", "model-six", "medium"),
                    req("12:10", "model-tiny", "low", "compact"), req("12:20", "model-tiny", "low", isSidechain=True),
                    said('it quotes "type":"api-request" and nothing else'), req("14:00", "model-six", "xhigh")],
 "bbbb2222-steady": [req("10:00", "model-six", "medium"), req("11:00", "model-six", "medium")],
 "cccc3333-none": [said("Done.")],
 "dddd4444-mail": [start("📮 Intercom session"), req("10:00", "model-six", "medium")],
 "eeee5555-high": [req("10:00", "model-six", "xhigh")],
 "ffff6666-odd": [req("10:00", "model-six", "turbo")],
 "aaaa1111-twin": [req("10:00", "model-six", "high")],
}
for sid, recs in S.items():
    with open(os.path.join(root, sid + ".jsonl"), "w", encoding="utf-8") as fh:
        fh.write("not json, with \"api-request\" in it\n")
        for r in recs:
            fh.write(json.dumps(dict(r, sessionId=sid, cwd=cwd), ensure_ascii=False, separators=(",", ":")) + "\n")
PY
# The stub: the plan `vdx ai <folder> --dry-run` prints; for an intercom session the
# condition's own --effort comes after the profile's, and the last one wins.
cat > "$TMP/bin/vdx" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$VDX_LOG"
[ -z "${VDX_FAILS-}" ] || { echo "vdx ai: no such project" >&2; exit 2; }
extra=""; case " $* " in *" --intercom "*) extra=" --effort high" ;; esac
echo "vdx ai — $2"
echo "  profile:  --effort low is in no plan"
echo "  agent:    VDX_FOCUSED=1 claude --dangerously-skip-permissions ${VDX_FLAGS---effort xhigh}$extra"
SH
chmod +x "$TMP/bin/vdx"; export VDX_LOG="$TMP/vdx.log"; : > "$VDX_LOG"
# With vdx, and without it: the python that runs the script, and the system's tools.
PY3="$(command -v python3)"; ln -s "$PY3" "$TMP/none/python3"
run()  { OUT=$(PATH="$TMP/bin:$TMP/none:/usr/bin:/bin" python3 "$LEVEL" "$@" 2>&1); rc=$?; }
bare() { OUT=$(PATH="$TMP/none:/usr/bin:/bin" python3 "$LEVEL" "$@" 2>&1); rc=$?; }

echo "== the reply that failed =="
run aaaa1111-moves --at 2026-12-24T10:45:00Z
eq "a level found ⇒ exit 0" "$rc" 0
says "RED: the nearest request before the time" "$OUT" "session aaaa1111 · model-five · effort xhigh"
run aaaa1111-moves --at 2026-12-24T13:00:00Z
says "RED: …after the level changed inside the session, the new one" "$OUT" "session aaaa1111 · model-six · effort medium"
says_not "RED: …and no side request's" "$OUT" "model-tiny"
run aaaa1111-moves --at "2026-12-24 13:00"
says "RED: a time without a zone is the machine's own" "$OUT" "effort medium"
run aaaa1111-moves --at 2026-12-24T09:00:00Z
eq "RED: no request before the time ⇒ exit 1" "$rc" 1
says "RED: …not known, and no default named" "$OUT" "level unknown"
says_not "RED: …nor compared" "$OUT" "asked for"
run cccc3333-none
eq "RED: a transcript with no request ⇒ exit 1" "$rc" 1
says "…not known" "$OUT" "level unknown"

echo "== the whole session =="
run bbbb2222-steady
says "RED: one level all through: one line" "$OUT" "session bbbb2222 · model-six · effort medium"
says_not "…and no question of time" "$OUT" "--at"
run aaaa1111-moves
says "RED: it changed ⇒ each stretch with its time" "$OUT" "2026-12-24 12:00 UTC · model-six · effort medium"
says "…the first" "$OUT" "2026-12-24 10:00 UTC · model-five · effort xhigh"
says "RED: …and how to ask for the reply that failed" "$OUT" "--at <time of the reply>"
run "$P/bbbb2222-steady.jsonl"
says "a transcript by its path" "$OUT" "session bbbb2222 · model-six · effort medium"
run bbbb2222
says "RED: the eight characters a corpus id has are enough" "$OUT" "session bbbb2222 · model-six · effort medium"
run aaaa1111
eq "RED: …unless two sessions begin with them ⇒ exit 2" "$rc" 2
says "…and both are named" "$OUT" "aaaa1111-twin"
run nosuch00
eq "no such session ⇒ exit 2" "$rc" 2
run '../../x*'
eq "RED: a name that is no session id ⇒ exit 2" "$rc" 2
run bbbb2222 --at yesterday
eq "a time that is none ⇒ exit 2" "$rc" 2

echo "== this session =="
OUT=$(CLAUDE_CODE_SESSION_ID=bbbb2222-steady PATH="$TMP/none:/usr/bin:/bin" python3 "$LEVEL" 2>&1)
says "RED: with no argument, the session that asks" "$OUT" "session bbbb2222 · model-six · effort medium"
OUT=$(CLAUDE_CODE_SESSION_ID=bbbb2222-steady CLAUDE_EFFORT=xhigh PATH="$TMP/none:/usr/bin:/bin" python3 "$LEVEL" 2>&1)
says "RED: …its level now is the harness's own word" "$OUT" "now · model-six · effort xhigh"
says "…beside what it ran on before" "$OUT" "2026-12-24 10:00 UTC · model-six · effort medium"
OUT=$(CLAUDE_CODE_SESSION_ID=no-transcript CLAUDE_EFFORT=high PATH="$TMP/none:/usr/bin:/bin" python3 "$LEVEL" 2>&1); rc=$?
says "RED: no transcript here: the harness's word alone" "$OUT" "model unknown · effort high"
eq "…exit 0" "$rc" 0
bare
eq "RED: neither a session nor a level ⇒ exit 2" "$rc" 2
OUT=$(CLAUDE_CODE_SESSION_ID=bbbb2222-steady CLAUDE_EFFORT=xhigh PATH="$TMP/none:/usr/bin:/bin" python3 "$LEVEL" --at 2026-12-24T10:30:00Z 2>&1)
says "RED: an earlier reply of this session is read, not taken for now" "$OUT" "session bbbb2222 · model-six · effort medium"

echo "== the level asked for =="
: > "$VDX_LOG"
run bbbb2222
says "RED: below the profile ⇒ said" "$OUT" "asked for: xhigh (the vdx profile as it stands now) — this ran BELOW it"
eq "RED: …asked of vdx for the session's project, and nothing is started" "$(cat "$VDX_LOG")" "ai $TMP/zeta --no-input --dry-run"
run eeee5555
says "RED: at the profile's level ⇒ named, no verdict" "$OUT" "asked for: xhigh (the vdx profile as it stands now)"
says_not "…of being below" "$OUT" "BELOW"
run aaaa1111-moves
says "RED: a session that ran below for a while" "$OUT" "asked for: xhigh (the vdx profile as it stands now) — part of this ran BELOW it"
run dddd4444
says "RED: an intercom session is held to an intercom session's level" "$OUT" "asked for: high ("
run ffff6666
says "RED: a level of no known rank is named and not judged" "$OUT" "asked for: xhigh"
says_not "…so" "$OUT" "BELOW"
bare bbbb2222
eq "RED: no vdx ⇒ the level is named" "$rc" 0
says "…as it is" "$OUT" "session bbbb2222 · model-six · effort medium"
says_not "RED: …and compared with nothing" "$OUT" "asked for"
export VDX_FLAGS=""; run bbbb2222; unset VDX_FLAGS
says_not "RED: a profile that asks for no level ⇒ compared with nothing" "$OUT" "asked for"
export VDX_FAILS=1; run bbbb2222; unset VDX_FAILS
eq "RED: vdx refuses ⇒ the level is named all the same" "$rc" 0
says_not "…and compared with nothing" "$OUT" "asked for"

echo "== the skills call it =="
CALL='"${CLAUDE_PLUGIN_ROOT}/scripts/session-level.py"'
LEARN=$(cat "$SKILLS/learn/SKILL.md"); FOLD=$(cat "$SKILLS/learn/fold-lesson.md"); RETRO=$(cat "$SKILLS/retro/SKILL.md")
says "RED: learn, at the cause" "$LEARN" "$CALL"
says "RED: retro, for the level asked for" "$RETRO" "$CALL"
says "RED: the subagent that folds a lesson is given the level" "$FOLD" "effort"
says_not "RED: the format of a transcript is in the code, not in learn" "$LEARN" "output_config"
says_not "…nor in retro" "$RETRO" "output_config"
[ -x "$LEVEL" ] && ok "RED: a skill runs it by its path: it is executable" || bad "RED: a skill runs it by its path: it is executable"

printf '\nsession-level: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
