#!/bin/bash
# intercom-setup.sh — the fixture shared by tests/intercom.test.sh and its parts.
#
# Sourced, never run. The suite was one file, and a commit that touched intercom.sh
# waited about 14 minutes for it (docs/tasks/intercom-suite-split/workitem.md). Now
# it is intercom.test.sh and parts beside it, intercom-<part>.test.sh, run side by
# side. What a part needs from the sections that used to run before it, it asks for
# by name:
#
#   ic_hops          three agents hop-a, hop-b, hop-c, and the body of a letter
#   ic_sessions      sessions of theirs: live, busy, dead, foreign
#   ic_owner_at_b11  the owner's last turn, in hop-b-11 at 10:20
#   ic_no_sessions   the same place with nobody live in it
#
# A fixture that did not come up fails quietly here: "does not mention X" passes on
# the answer about a recipient that is not there. So each of these stops the part,
# red, when it is not in place.
#
# The scrub of the git session and the git config line stay in every part, at its
# top: tests/gates-harness-isolation.test.sh asks them of each suite by itself.
#
# Everything runs against a scratch store (VDM_INTERCOM_ROOT) and scratch git
# repos with fake remotes; the real ~/.claude/vdm/intercom is never touched.

# Nor the caller's SIGPIPE: Claude Code's `!` starts commands with it ignored, a
# pre-commit run from there passes that on, and every command here would inherit
# it — the cut-short cases below would then test the other disposition than the
# one they name, and each call of the script would restart itself. So the suite
# starts from the default and asks for the ignored one explicitly (cut_short ign).
trap ':' PIPE
if [ -z "$(trap -p PIPE)" ] && [ -z "${_IC_TEST_SIGPIPE:-}" ] && command -v perl >/dev/null 2>&1; then
  _IC_TEST_SIGPIPE=1 exec perl -e '$SIG{PIPE} = "DEFAULT"; exec @ARGV or die "$!\n"' "$BASH" "$0" "$@"
fi
trap - PIPE


REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Overridable so the suite can be pointed at a PRE-CHANGE copy of the plugin and
# watched go red — a test that has never failed is the defect it was written
# against. The script resolves its library and its template relative to itself,
# so one variable swaps the whole implementation.
IC="${INTERCOM_BIN:-$REPO_ROOT/plugins/vdm/scripts/intercom.sh}"
HOOK="${INTERCOM_HOOK:-$REPO_ROOT/plugins/vdm/scripts/intercom-identity-check.sh}"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
says() {
  case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3"$'\n'"      got: $2" ;; esac
}
says_not() {
  # An empty haystack contains nothing, so absence there proves nothing
  # (tests/harness-asserts.test.sh). Silence is asserted as silence.
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there; assert silence instead"; return; }
  case "$2" in *"$3"*) bad "$1" "output should not mention: $3" ;; *) ok "$1" ;; esac
}
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
# cut_short dfl|ign <command…> — the reader is gone before the first line of
# output (`| true`), so a cut cannot fall after the work. dfl: SIGPIPE at its
# default; ign: ignored from the start, as Claude Code's `!` runs commands.
cut_short() {
  local mode="$1"; shift
  if [ "$mode" = ign ]; then
    bash -c "trap '' PIPE; exec \"\$@\"" _ "$@" 2>&1 | true
  else
    "$@" 2>&1 | true
  fi
}

if ! command -v jq >/dev/null 2>&1; then
  printf 'intercom tests need jq — skipping (0 assertions).\n'
  exit 0
fi

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t intercom)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

export VDM_INTERCOM_ROOT="$TMP/store"
export VDM_INTERCOM_SYNC_CHECK=off   # nor this machine's Syncthing
export HOME="$TMP/home"          # so ~/.claude/vdm-plugins.json cannot leak in
mkdir -p "$HOME"
# Nor this machine's vdx: with no project key (intercom-session-no-key) a send
# names the recipient's intercom session start wherever a vdx with the machine
# limit is on PATH, and that would decide every wake below. A vdx that answers no
# version is "no vdx", about which a send says nothing; a section that means a
# start puts its own shim in front ($VX).
NOVDX="$TMP/novdx"; mkdir -p "$NOVDX"
printf '#!/bin/sh\nexit 1\n' > "$NOVDX/vdx"; chmod +x "$NOVDX/vdx"
export PATH="$NOVDX:$PATH"
# This machine as intercom names it: the identity of $HOME, the `on` of the
# session-start line, the `taken:` mark.
machine="$( { scutil --get LocalHostName 2>/dev/null || hostname -s 2>/dev/null || echo localhost; } \
  | LC_ALL=C tr '[:upper:]' '[:lower:]' | sed -e 's|[^a-z0-9._-]|-|g' -e 's|-\{2,\}|-|g' -e 's|^-||' -e 's|-$||')"

mkrepo() {  # mkrepo <dir> <remote-url>
  mkdir -p "$1"
  git -C "$1" init -q .
  git -C "$1" config user.email t@t; git -C "$1" config user.name t
  [ -n "${2:-}" ] && git -C "$1" remote add origin "$2"
}

# --- what a part asks for ------------------------------------------------------

# ic_need <what> <test…> — the fixture came up, or the part stops here, red.
ic_need() {
  local what="$1"; shift
  "$@" && return 0
  printf '  ✗ fixture: %s\n' "$what"; exit 1
}

# The clock of every fixture, and where the harness keeps its transcripts.
PROJ="$HOME/.claude/projects"
NOW_EPOCH="$(python3 -c 'import calendar,time; print(calendar.timegm(time.strptime("2026-10-04T11:00:00Z","%Y-%m-%dT%H:%M:%SZ")))')"
REM="$(dirname "$IC")/intercom-reminder.sh"

# The machine's own vdx and tmux must not decide a case: a section that means one
# puts the shim in front ($VX, $TP).
VX="$TMP/vdx-shim"; mkdir -p "$VX"
printf '#!/bin/sh\n[ "$1" = --version ] && { [ -n "${VDX_SHIM_VERSION-0.63.0}" ] && echo "${VDX_SHIM_VERSION-0.63.0}"; exit 0; }\necho "$*" >> "%s/vdx.log"\n' "$TMP" > "$VX/vdx"
chmod +x "$VX/vdx"
TX="$TMP/tmux-stub"; mkdir -p "$TX/panes" "$TMP/arr-tmp"
cat > "$TX/tmux" <<'STUB'
#!/bin/bash
sock="" pane="" fmt=""
while [ $# -gt 0 ]; do
  case "$1" in -S) sock="$2"; shift 2 ;; -t) pane="$2"; shift 2 ;; -*|display-message) shift ;; *) fmt="$1"; shift ;; esac
done
[ "$sock" = "$TMUX_STUB_DIR/sock" ] || exit 1
f="$TMUX_STUB_DIR/panes/${pane#%}"
case "$fmt" in *vdx_stays*) f="$f.stays" ;; *vdx_by*) f="$f.by" ;; esac   # @vdx_stays from <pane>.stays, @vdx_by from <pane>.by
[ -f "$f" ] && cat "$f"
exit 0
STUB
chmod +x "$TX/tmux"
settopic() { printf '%s\n' "$2" > "$TX/panes/$1"; }    # settopic <pane> <topic>
TP="$TX:$PATH"

mksock() { python3 -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$1"; }
mksession() {  # mksession <file> <pid> <cwd> <name> <status> <socket> [<sessionId>]
  jq -n --argjson pid "$2" --arg cwd "$3" --arg name "$4" --arg st "$5" --arg sock "$6" --arg sid "${7:-sid-$4}" \
    '{pid:$pid, sessionId:$sid, cwd:$cwd, name:$name, kind:"interactive", status:$st,
      messagingSocketPath:$sock, peerProtocol:1}' > "$SESS/$1"
}

turn() {  # turn <dir> <sessionId> <cwd> <timestamp> [<origin>] — one turn in a fixture transcript
  mkdir -p "$PROJ/$1"
  printf '{"type":"user","timestamp":"%s","sessionId":"%s","cwd":"%s","turnOrigin":"%s","message":{"role":"user","content":"x"}}\n' \
    "$4" "$2" "$3" "${5:-human}" >> "$PROJ/$1/$2.jsonl"
}
wake_out() { ( cd "$TMP/hop-a" && CLAUDE_CODE_SESSION_ID=self-sid VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-b "$1" --waits "the fixture waits" --body "$B/live.md" 2>&1 ); }

stamp() {  # stamp <session file> <status> <minutes before NOW_EPOCH>
  jq --arg st "$2" --argjson ms "$(( (NOW_EPOCH - $3 * 60) * 1000 ))" '.status = $st | .statusUpdatedAt = $ms' \
    "$SESS/$1" > "$SESS/$1.tmp" && mv "$SESS/$1.tmp" "$SESS/$1"
}

# A stand-in process is killed by its part, never waited out. Its half hour is a margin:
# side by side at load 40 a part ran 331 s (2026-12-26), and 300 s made it read as gone.
hq_sleeper() {  # hq_sleeper [VAR=1] — a process with that environment, in HQ_SLEEPER
  env "$@" python3 -c 'import time; time.sleep(1800)' & HQ_SLEEPER=$!; disown "$HQ_SLEEPER" 2>/dev/null || true
  local i
  for i in 1 2 3 4 5 6 7 8 9 10; do
    { [ -r "/proc/$HQ_SLEEPER/environ" ] || ps -wwE -p "$HQ_SLEEPER" -o command= 2>/dev/null | grep -q 'time.sleep'; } && break
    python3 -c 'import time; time.sleep(0.2)'
  done
}

tl()    { printf '%s\n' "$1" | grep -A3 "/$2.md"; }
# arrblk <arrival context> <words of a block's header> — the lines of that block of
# the arrival line, up to the next [intercom] header.
arrblk() { printf '%s\n' "$1" | awk -v h="$2" 'index($0, h) { f = 1; next } /^\[intercom\]/ { f = 0 } f'; }

note_out() { ( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID="$1" VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-b "$2" --waits "the fixture waits" --body "$B/live.md" 2>&1 ); }

ic_hops() {  # three agents that write to each other, and what they write
  mkrepo "$TMP/hop-a" "git@example.com:acme/hop-a.git"
  mkrepo "$TMP/hop-b" "git@example.com:acme/hop-b.git"
  mkrepo "$TMP/hop-c" "git@example.com:acme/hop-c.git"
  ( cd "$TMP/hop-a" && bash "$IC" register --name "hop-a" --describe "first hop"  >/dev/null 2>&1 )
  ( cd "$TMP/hop-b" && bash "$IC" register --name "hop-b" --describe "second hop" >/dev/null 2>&1 )
  ( cd "$TMP/hop-c" && bash "$IC" register --name "hop-c" --describe "third hop"  >/dev/null 2>&1 )
  local h
  for h in hop-a hop-b hop-c; do ic_need "$h is registered" [ -s "$VDM_INTERCOM_ROOT/_registry/$h.json" ]; done
  B="$TMP/bodies"; mkdir -p "$B"
  printf 'The body.\n' > "$B/live.md"
}

ic_sessions() {  # the sessions of hop-a, hop-b and hop-b-2: live, busy, dead, no socket, a sync copy
  unset CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR 2>/dev/null || true
  SESS="$HOME/.claude/sessions"; mkdir -p "$SESS"
  # Unix socket paths are capped near 104 bytes on macOS — keep them short.
  SOCKS="$(mktemp -d /tmp/icsock.XXXXXX)"
  # The live session of the fixtures below lives until the EXIT trap kills it, not for
  # a time: the sections that read it come some 800 lines on, and under load (about 30,
  # 2026-12-05) they came after 300 s — twelve checks of live sessions then read it as
  # gone, on the old code as on the new, and the pre-commit refused a commit for it.
  sleep 3600 & LIVE_PID=$!; disown "$LIVE_PID" 2>/dev/null || true   # no "Terminated" line at exit
  sh -c 'exit 0' & DEAD_PID=$!; wait "$DEAD_PID" 2>/dev/null
  trap 'kill "$LIVE_PID" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT
  mksock "$SOCKS/a.sock"; mksock "$SOCKS/b.sock"; mksock "$SOCKS/c.sock"
  mkdir -p "$TMP/hop-b/sub" "$TMP/hop-b-2"
  mksession live-b.json   "$LIVE_PID" "$TMP/hop-b"     hop-b-11        idle "$SOCKS/b.sock"
  mksession busy-b.json   "$LIVE_PID" "$TMP/hop-b/sub" hop-b-22        busy "$SOCKS/b.sock"
  mksession dead-b.json   "$DEAD_PID" "$TMP/hop-b"     hop-b-dead      idle "$SOCKS/b.sock"
  mksession nosock-b.json "$LIVE_PID" "$TMP/hop-b"     hop-b-nosock    idle "$SOCKS/missing.sock"
  mksession "4825.sync-conflict-20260914-163252-N223K43.json" "$LIVE_PID" "$TMP/hop-b" hop-b-conflict idle "$SOCKS/b.sock"
  mksession self-b.json   "$LIVE_PID" "$TMP/hop-b"     hop-b-self      idle "$SOCKS/b.sock" self-sid
  mksession sib.json      "$LIVE_PID" "$TMP/hop-b-2"   hop-b2-sibling  idle "$SOCKS/c.sock"
  mksession live-a.json   "$LIVE_PID" "$TMP/hop-a"     hop-a-33        idle "$SOCKS/a.sock"
  kill -0 "$LIVE_PID" 2>/dev/null || ic_need "the live session's process runs" false
  ic_need "the live session's socket is there" [ -S "$SOCKS/b.sock" ]
  ic_need "the live session's file is there" [ -s "$SESS/live-b.json" ]
}

ic_no_sessions() {  # the clock and the sockets of ic_sessions, and nobody live
  ic_sessions
  rm -f "${SESS:?}"/*.json
  mkdir -p "$PROJ"
}

# Where the section "one session wakes" leaves the owner: typing last in hop-b-11 at
# 10:20; hop-b-22 had its later turn from another session.
ic_owner_at_b11() {
  turn hb   "sid-hop-b-11" "$TMP/hop-b"     "2026-10-04T09:00:00Z"
  turn hb   "sid-hop-b-22" "$TMP/hop-b/sub" "2026-10-04T08:00:00Z"
  turn hb   "sid-hop-b-22" "$TMP/hop-b/sub" "2026-10-04T10:30:00Z" peer
  turn hb-2 "sid-sibling"  "$TMP/hop-b-2"   "2026-10-04T10:40:00Z"
  turn hb   "sid-hop-b-11" "$TMP/hop-b"     "2026-10-04T10:20:00Z"
  ic_need "the owner's turns are there" [ -s "$PROJ/hb/sid-hop-b-11.jsonl" ]
}

ic_done() {  # the summary and the verdict: the last line of every part
  printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
  [ "$FAIL" -eq 0 ]
}
