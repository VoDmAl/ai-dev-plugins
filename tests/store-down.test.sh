#!/bin/bash
# store-down.test.sh — a store that cannot be reached is named so, never read as empty.
#
# Field question (crystal vdm-store-unreachable): ~/.claude/vdm becomes a link to a folder
# on another volume, and for a while after a login the volume is not there. Every reader
# took that for emptiness: `check` said «no pending messages», an intercom session closed
# itself on it, `register` said «registered», the shared rules did not load in silence.
#
# Four ways not to be there (a link in the parent, a configured root on a volume that is
# not mounted, a file in its place, a folder closed to this user), and one that is none of
# them: a new machine, whose store the first writer makes.
#
# And what is moved into the store is written in its own folder first: `mv` from another
# volume is a copy over a file others read.
#
# No commit anywhere. Run: bash tests/store-down.test.sh   (exit 0 = all pass)

set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ VDX_HOST CLAUDE_CODE_SESSION_ID CLAUDE_PROJECT_DIR TMUX TMUX_PANE \
      EVAL_VDX_FOCUSED EVAL_VDX_INTERCOM EVAL_VDX_HQ VDM_INTERCOM_ROOT CLAUDE_CONFIG_DIR \
      ECHELON_BIN ECHELON_HOME 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Overridable, so the suite can be watched go red on a copy: the folder of the plugins.
PLUGINS="${VDM_PLUGINS:-$REPO_ROOT/plugins}"
S="$PLUGINS/vdm/scripts"; IC="$S/intercom.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3"$'\n'"      got: $2" ;; esac; }
says_not() { [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there; assert silence instead"; return; }; case "$2" in *"$3"*) bad "$1" "output should not mention: $3" ;; *) ok "$1" ;; esac; }

command -v jq >/dev/null 2>&1 || { echo "store-down: jq is required" >&2; exit 1; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t storedown)
trap 'chmod -R u+rwx "${TMP:?}"; rm -rf "${TMP:?}"' EXIT
TMP="$(cd "$TMP" && pwd -P)"
mkdir -p "$TMP/bin"
printf '#!/bin/sh\necho "vdx $*" >> "$HOME/vdx.log"\n' > "$TMP/bin/vdx"; chmod +x "$TMP/bin/vdx"
export PATH="$TMP/bin:$PATH"
GONE=/nonexistent-volume-vdm/claude-vdm
mkrepo() { mkdir -p "$1"; git -C "$1" init -q .; git -C "$1" remote add origin "https://example.com/acme/${1##*/}.git"; }

# at <case> — a HOME and a TMPDIR of its own, the project hop-a in it.
at() {
  export HOME="$TMP/$1/home" TMPDIR="$TMP/$1/tmp"; A="$TMP/$1/hop-a"; ST="$HOME/.claude/vdm/intercom"
  [ -d "$A" ] || { mkdir -p "$HOME/.claude" "$TMPDIR"; mkrepo "$A"; }
}
ic()   { OUT="$( cd "$A" && bash "$IC" "$@" 2>&1 )"; RC=$?; }
mail() { OUT="$( cd "$A" && VDX_INTERCOM=1 bash "$IC" "$@" 2>&1 )"; RC=$?; }
hook() { local s="$1" p="$2"; shift 2; OUT="$( cd "$A" && printf '%s' "$p" | bash "$S/$s" "$@" 2>&1 )"; RC=$?; }

# every <case> <what the reason names> — each reader over that store. The cases share
# nothing — a HOME each — so they run side by side; each one's lines go to its own file,
# printed and counted in `gather`.
CASES=""
beside_others() { CASES="$CASES $1"; ( PASS=0; FAIL=0; every "$@"; printf '%s %s\n' "$PASS" "$FAIL" > "$TMP/$1.n" ) > "$TMP/$1.log" 2>&1 & }
gather() {
  local c p f
  wait
  for c in $CASES; do
    cat "$TMP/$c.log"; p=0; f=1   # a case that did not come to its end is a failure
    [ ! -f "$TMP/$c.n" ] || read -r p f < "$TMP/$c.n"
    PASS=$((PASS+p)); FAIL=$((FAIL+f))
  done
}
every() {
  local c
  printf '\n[%s]\n' "$1"
  at "$1"
  : > "$HOME/vdx.log"
  for c in "check" "check --count" "whoami" "register" "directory" "resolve hop-b" "role access-layer" \
           "open-set --json" "sent" "send hop-b x-one" "send hop-b x-two --first-contact" "take abc" \
           "pickup abc" "claim abc" "reply abc --done d --ball b"; do
    # shellcheck disable=SC2086
    ic $c
    case "$RC $OUT" in
      "6 "*"${c%% *}: not done — the letter store is unavailable: "*"$2"*) ok "RED: $c: unavailable, exit 6, the path named" ;;
      *) bad "RED: $c: unavailable, exit 6, the path named" "rc=$RC: $OUT" ;;
    esac
  done
  mail close
  eq "RED: close does not end an intercom session" "$RC/$(cat "$HOME/vdx.log")" "6/"
  says "RED: …and tells it to stay" "$OUT" "This intercom session is not done"
  eq "stdout is empty: code that reads the count or the JSON gets no answer, not a zero" \
     "$(cd "$A" && { bash "$IC" check --count; bash "$IC" open-set --json; } 2>/dev/null)" ""
  hook intercom-identity-check.sh '{"session_id":"s1","source":"startup"}'
  says "RED: the start line names it" "$OUT" "The letter store is unavailable: "
  says "RED: …and where it leads" "$OUT" "$2"
  says_not "RED: …and asks for no registration" "$OUT" "INCOMPLETE"
  says "the machine is still read from it" "$OUT" "🪪 You are \`hop-a\` on \`"
  hook intercom-reminder.sh '{"session_id":"s1","prompt":"x"}'
  eq "a session told at its start is not told again" "$OUT" ""
  hook intercom-reminder.sh '{"session_id":"s2","prompt":"x"}'
  says "RED: a session it left meanwhile is told" "$OUT" "The letter store is unavailable: "
  hook intercom-reminder.sh '{"session_id":"s2","prompt":"x"}'
  eq "…once" "$OUT" ""
}

at link;  ln -s "$GONE" "$HOME/.claude/vdm"
at root;  printf '{"intercom":{"root":"/nonexistent-volume-vdm/store"}}' > "$HOME/.claude/vdm-plugins.json"
at file;  mkdir -p "$HOME/.claude/vdm"; : > "$ST"
at half;  mkdir -p "$ST"; ln -s "$GONE" "$ST/_registry"
beside_others link "home/.claude/vdm is a link to $GONE"
beside_others file "home/.claude/vdm/intercom is not a folder"
beside_others half "_registry is a link to $GONE"
if [ "$(id -u)" != 0 ]; then
  beside_others root "/nonexistent-volume-vdm/store is not there"
  at closed; mkdir -p "$ST"; chmod 000 "$ST"
  beside_others closed "home/.claude/vdm/intercom cannot be read"
  at inbox; mkdir -p "$ST/hop-a"; chmod 000 "$ST/hop-a"
  beside_others inbox "home/.claude/vdm/intercom/hop-a cannot be read"
fi
gather

printf '\n[the turn, the close, the way back]\n'
at link
batch='{"session_id":"s3","hook_event_name":"PostToolBatch"}'
clos='{"session_id":"s3","hook_event_name":"PreToolUse","tool_input":{"command":"vdx ai --close"}}'
export VDX_INTERCOM=1
hook intercom-midturn.sh "$batch"; eq "the running turn is not told" "$OUT" ""
eq "RED: the last look is not moved: what comes meanwhile is newer than it" "$(find "$TMPDIR" -path '*midturn*' -name s3)" ""
hook intercom-midturn.sh "$clos" --close-guard
says "RED: a bare vdx ai --close is held" "$OUT" '"permissionDecision":"deny"'
says "RED: …for the store" "$OUT" "the letter store is unavailable: "
if printf '%s' "$OUT" | jq -e . >/dev/null 2>&1; then ok "…in JSON"; else bad "…in JSON" "$OUT"; fi
hook intercom-midturn.sh "$clos" --close-guard; eq "…once" "$OUT" ""
hook intercom-identity-check.sh '{"session_id":"s4","source":"startup"}'
says "RED: an intercom session is told not to end" "$OUT" "Do not end this session"
unset VDX_INTERCOM
hook intercom-midturn.sh "${clos/s3/s5}" --close-guard; eq "a session its owner sits at closes" "$OUT" ""
rm "$HOME/.claude/vdm"; mkdir -p "$ST/hop-a"
hook intercom-reminder.sh '{"session_id":"s1","prompt":"x"}'
says "RED: the store is back: the session that was told is told" "$OUT" "can be read again"
hook intercom-reminder.sh '{"session_id":"s1","prompt":"x"}'; eq "…once" "$OUT" ""
hook intercom-reminder.sh '{"session_id":"s9","prompt":"x"}'; eq "a session that was told nothing hears nothing" "$OUT" ""

printf '\n[rules, facts about the owner]\n'
at rules; ln -s "$GONE" "$HOME/.claude/vdm"
hook shared-rules.sh '{}'
says "RED: the layer is unavailable" "$OUT" "Cross-project rules NOT loaded, the layer is unavailable: $HOME/.claude/vdm is a link to $GONE"
hook shared-rules.sh '{}' --part 2; eq "…said by one output of the two" "$OUT" ""
hook shared-rules.sh '' --measure; eq "RED: --measure does not call it a layer without rules" "$RC" "1"
hook owner-facts.sh '{}'
says "RED: the facts too" "$OUT" "Facts about the owner NOT loaded, the file is unavailable: $HOME/.claude/vdm is a link to $GONE"
rm "$HOME/.claude/vdm"; mkdir "$HOME/.claude/vdm"; ln -s "$GONE/rules.md" "$HOME/.claude/vdm/rules.md"
hook shared-rules.sh '{}'
says "RED: the file itself a link that leads nowhere" "$OUT" "rules.md is a link to $GONE/rules.md"
if [ "$(id -u)" != 0 ]; then
  rm "$HOME/.claude/vdm/rules.md"; chmod 555 "$HOME/.claude/vdm"
  hook shared-rules.sh '{}'; eq "a folder nobody may write, without the file: there are no rules" "$OUT" ""
fi

printf '\n[a new machine]\n'
at new
hook shared-rules.sh '{}'; eq "no rules: silence" "$OUT" ""
hook owner-facts.sh '{}'; eq "no facts: silence" "$OUT" ""
ic check; eq "check: empty, and says so" "$RC/${OUT%% for *}" "0/📭 intercom: no pending messages"
ic register --name 'hop a'; says "register: registered" "$OUT" "registered: hop-a"
eq "…and it is on disk" "$(jq -r '.names[0]' "$ST/_registry/hop-a.json")" "hop a"
ic send hop-b x --first-contact; eq "a first letter goes" "$RC/$([ -f "$ST/hop-b/x.md" ] && echo there)" "0/there"
ic send hop-c y; says "an unknown agent is an unknown agent" "$OUT" "no agent is registered as"
hook intercom-identity-check.sh '{"session_id":"n1","source":"startup"}'; says "the start line asks for what is missing" "$OUT" "INCOMPLETE"

printf '\n[a registry that cannot be written]\n'
if [ "$(id -u)" != 0 ]; then
  chmod 555 "$ST/_registry"
  ic register --name 'other'; eq "RED: register does not say registered" "$RC" "1"
  says "RED: …it says it is not" "$OUT" "not registered — cannot read or write its entry"
  for c in "names add other" "describe other" "roles add access-layer"; do
    # shellcheck disable=SC2086
    ic $c; says "RED: $c: nothing written, and said" "$OUT" "nothing written"
  done
  ic check; eq "check goes on: riding along, it asks nothing" "$RC" "0"
  mkrepo "$TMP/new/hop-n"
  OUT="$( cd "$TMP/new/hop-n" && . "$S/intercom-common.sh" && intercom_register --implicit 2>&1; echo "rc=$?" )"
  eq "…a registration that rides along fails in silence" "$OUT" "rc=0"
  chmod 755 "$ST/_registry"
fi

printf '\n[what is moved into the store is written beside its place]\n'
at beside
cat > "$TMP/bin/mv" <<SH
#!/bin/bash
for a; do case "\$a" in -*) ;; *) [ -n "\${s:-}" ] && d="\$a" || s="\$a" ;; esac; done
case "\$d" in "$ST"/*) printf '%s %s\n' "\$s" "\$d" >> "$TMP/mv.log" ;; esac
exec /bin/mv "\$@"
SH
chmod +x "$TMP/bin/mv"; : > "$TMP/mv.log"
letter() { mkdir -p "$ST/$1"; printf -- '---\nintercom: v1\nfrom: hop-b\nto: %s\ncreated: 2026-01-01T00:00:00Z\nslug: %s\nstatus: pending\n---\n\n# T\n\nstatus: pending\n' "$1" "$2" > "$ST/$1/$2.md"; }
B="$TMP/beside/hop-b"; mkrepo "$B"; ( cd "$B" && bash "$IC" register --name b --describe B ) >/dev/null 2>&1
ic register --name a --describe A; ic names add aa; ic describe 'A two'; ic roles add access-layer
letter hop-a one; letter hop-a two; letter old-a three
ic pickup one; ic reply two --done d --ball b; ic claim old-a --force
jq '.paths = ["", "/x"]' "$ST/_registry/hop-b.json" > "$TMP/e" && cp "$TMP/e" "$ST/_registry/hop-b.json"
( cd "$B" && . "$S/intercom-common.sh" && intercom_registry_repair hop-b )
eq "the repair took place" "$(jq -c .paths "$ST/_registry/hop-b.json")" '["/x"]'
eq "the archived letter: status in the envelope alone" "$(grep -c '^status: done' "$ST/hop-a/_done/one.md")/$(grep -c '^status: pending' "$ST/hop-a/_done/one.md")" "1/1"
eq "the claimed one is addressed here" "$(grep -c '^to: hop-a' "$ST/hop-a/three.md")" "1"
n="$(grep -c . "$TMP/mv.log")"
if [ "$n" -ge 9 ]; then ok "canary: $n moves into the store were seen"; else bad "canary: moves into the store" "$n: $(cat "$TMP/mv.log")"; fi
eq "RED: none of them from \$TMPDIR" "$(grep -c "^$TMPDIR/" "$TMP/mv.log")" "0"
eq "nothing temporary stays" "$(find "$ST" "$TMPDIR" -name '*intercom*tmp*' -o -name 'intercom.*' | grep -v '/intercom$')" ""
# What a run cut short leaves behind.
for d in hop-a _registry; do printf 'x' > "$ST/$d/.intercom-tmp.OLD"; touch -t 202601010000 "$ST/$d/.intercom-tmp.OLD"; printf 'x' > "$ST/$d/.intercom-tmp.NEW"; done
ic check --count; eq "a temporary file left behind is no letter" "$OUT" "1"
ic directory; says "…and no agent" "$OUT" "2 agent(s)"
ic pickup three; ic names add aaa
eq "RED: the next write into the folder clears the old one, and not one in use" \
   "$(ls "$ST/hop-a/"/.intercom-tmp.* | sed 's/.*tmp//') $(ls "$ST/_registry"/.intercom-tmp.* | sed 's/.*tmp//')" ".NEW .NEW"
rm "$TMP/bin/mv"

printf '\n[vdm-comms]\n'
if command -v python3 >/dev/null 2>&1; then
  C="$PLUGINS/vdm-comms/scripts"; at link2; ln -s "$GONE" "$HOME/.claude/vdm"
  mkdir -p "$A/comms"; L="$A/comms/2026-01-01-x-out.md"; echo text > "$L"
  export VDM_LETTER_VERSIONS_ROOT="$HOME/.claude/vdm/letter-versions"
  OUT="$(printf '{"session_id":"c","tool_name":"Write","tool_input":{"file_path":"%s"}}' "$L" | python3 "$C/comms_versions.py")"
  says "RED: a version not kept says which link leads nowhere" "$OUT" "home/.claude/vdm is a link to $GONE"
  OUT="$(python3 "$C/comms-versions.py" list "$L" 2>&1)"; RC=$?
  eq "RED: list: not «no versions kept»" "$RC/${OUT%%:*}" "3/the kept versions are unavailable"
  unset VDM_LETTER_VERSIONS_ROOT
  who() { python3 - "$C" <<'PY' 2>&1
import sys; sys.path.insert(0, sys.argv[1])
import comms_people as p
for f in (lambda: p.role_holder("access-layer"), lambda: p.registry_entry("hop-q")):
    try: f()
    except p.Unresolved as e: print(type(e).__name__, e)
PY
  }
  OUT="$(who)"
  says "RED: no directory to read is not «no access layer here»" "$OUT" "Unresolved the intercom directory is unavailable: "
  says "RED: …nor an HQ without a directory" "$OUT" "but the intercom directory is unavailable: "
  at new2; says "a machine without the store has no access layer" "$(who)" "NoAccessLayer "
fi

printf '\nstore-down: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
