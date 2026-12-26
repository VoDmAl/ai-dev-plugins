#!/bin/bash
# owner-write.test.sh — installing the file of facts about the owner (hq-lessons-core, DL #20).
#
# The file reaches every session on the machine, parallel sessions and two
# machines write it, and it had no history: each assertion is one way a fact is
# lost without a word — written over a newer file, over a change in transit, by a
# candidate that is not one, by a line that fell out — or kept wrong beside its
# correction. The facts here are made up (Critical Rule 7).
#
# Run: bash tests/owner-write.test.sh   (exit 0 = all pass)
#
# @see plugins/vdm/scripts/owner-write.py, plugins/vdm/lib/layer_write.py

set -u

unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Overridable so the suite can be pointed at a copy of the plugin and watched go red.
PLUGIN="${OWNER_WRITE_PLUGIN:-$REPO_ROOT/plugins/vdm}"
WRITER="$PLUGIN/scripts/owner-write.py"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3 — got: $2" ;; esac; }
same() { if cmp -s "$2" "$3"; then ok "$1"; else bad "$1" "$2 is not $3"; fi; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t ownerwrite)
trap 'chmod -R u+rw "${TMP:?}" 2>/dev/null; rm -rf "${TMP:?}"' EXIT
export VDM_OWNER_SYNC_CHECK=off
w() { OUT=$(python3 "$WRITER" "$@" 2>&1); rc=$?; }
# home <name> — an empty machine of its own: no file, no history.
home() { export HOME="$TMP/$1"; DIR="$HOME/.claude/vdm"; LIVE="$DIR/owner.md"; HIST="$DIR/history"; mkdir -p "$HOME"; }
kept() { find "$HIST" -name "$1-*.md" 2>/dev/null | wc -l | tr -d ' '; }
# seeded <name> — …with the three-line file every case starts from.
seeded() { home "$1"; mkdir -p "$DIR"; cp "$TMP/orig.md" "$LIVE"; chmod 640 "$LIVE"; }
# refused <what> <code> — the last call's code, the file as it was, no version kept
refused() {
  eq "RED: $1 ⇒ exit $2" "$rc" "$2"
  same "…the file is untouched" "$LIVE" "$TMP/orig.md"
  eq "…and no version is kept" "$(kept owner)" "0"
}

A='- Reads dates as YYYY-MM-DD: write them so to them.'
B='- Prefers a letter to a chat message for anything with a deadline.'
B2='- Prefers a chat message to a letter.'
C='- Любит короткие списки: не больше пяти строк в одном.'
printf '# About the owner\n\n<!-- one line per fact -->\n\n%s\n%s\n' "$A" "$B" > "$TMP/orig.md"
{ cat "$TMP/orig.md"; printf '%s\n' "$C"; } > "$TMP/add.md"
printf '# About the owner\n\n%s\n%s\n' "$A" "$B2" > "$TMP/correct.md"
printf '%s\n' "$C" > "$TMP/only-new.md"

echo "== the fingerprint =="
home none; w --hash
eq "\`absent\` when there is no file" "$OUT" "absent"
seeded refusals; w --hash; H="$OUT"
eq "RED: --hash prints the file's sha256" "$H" "$(shasum -a 256 "$LIVE" | cut -d' ' -f1)"
w --base "$H"; refused "no candidate named" 2

echo "== a candidate that is not one =="
w --base "$H" "$TMP/no-such.md"; refused "a candidate that is not there" 2
says "…said" "$OUT" "cannot read the candidate"
w --base "$H" "$TMP"; refused "a directory" 2
: > "$TMP/empty.md"; w --base "$H" "$TMP/empty.md"; refused "an empty file" 2
says "…said" "$OUT" "has no fact in it"
printf '# About the owner\n\n<!-- one line per fact -->\n' > "$TMP/title.md"
w --base "$H" "$TMP/title.md" --gone 2; refused "a title and a comment only, both lines named" 2
printf -- '- \377\376\n' > "$TMP/binary.md"; w --base "$H" "$TMP/binary.md"; refused "a file that is no text" 2
says "…said to be the candidate's fault" "$OUT" "cannot read the candidate"
cp "$TMP/add.md" "$TMP/locked.md"; chmod 000 "$TMP/locked.md"
if [ -r "$TMP/locked.md" ]; then ok "unreadable candidate — skipped: this user can read anything"
else w --base "$H" "$TMP/locked.md"; refused "a candidate that cannot be read" 2; fi

echo "== over a newer version =="
w --base 0000 "$TMP/add.md"; refused "a stale fingerprint" 3
says "…saying what to do" "$OUT" "read it again"
w --base absent "$TMP/add.md"; refused "\`absent\` over a file that is there" 3
printf '#!/bin/sh\nexit 1\n' > "$TMP/coming"; printf '#!/bin/sh\nexit 3\n' > "$TMP/unknown"
printf '#!/bin/sh\nprintf -- "- A neighbour wrote this.\\n" > "$2"\n' > "$TMP/neighbour"
chmod +x "$TMP/coming" "$TMP/unknown" "$TMP/neighbour"
VDM_OWNER_SYNC_CHECK="$TMP/coming" w --base "$H" "$TMP/add.md"; refused "Syncthing has changes on the way" 4
seeded conflict; : > "$DIR/owner.sync-conflict-20261226-120000-ABCDEFG.md"
w --base "$H" "$TMP/add.md"; refused "a conflict copy beside the file" 4
says "…named, with the file to merge it into" "$OUT" "owner.sync-conflict-20261226-120000-ABCDEFG.md — another machine's edit is not in the text the rewrite was made from; merge it into owner.md"
seeded raced
VDM_OWNER_SYNC_CHECK="$TMP/neighbour" w --base "$H" "$TMP/add.md"
eq "RED: written by another session during the checks ⇒ exit 3" "$rc" "3"
eq "…its text stands" "$(cat "$LIVE")" "- A neighbour wrote this."
eq "…and no version is kept" "$(kept owner)" "0"

echo "== past the budget =="
seeded budget
{ cat "$TMP/orig.md"; i=1; while [ $i -le 30 ]; do printf -- '- Факт номер %02d, выдуманный и длинный, чтобы выйти за бюджет вывода.\n' $i; i=$((i+1)); done; } > "$TMP/long.md"
w --base "$H" "$TMP/long.md"; refused "a candidate that does not fit" 5
says "…with the hook's own words" "$OUT" "did not fit"

echo "== a line that goes has to be meant =="
w --base "$H" "$TMP/only-new.md"; refused "the one new line in place of the file" 6
says "…showing what goes" "$OUT" "  goes: $A"
says "…every line of it" "$OUT" "  goes: $B"
says "…and what is new" "$OUT" "  new:  $C"
w --base "$H" "$TMP/correct.md"; refused "a corrected line, not named" 6
says "…with the number to name" "$OUT" "--gone 1"
w --base "$H" "$TMP/only-new.md" --gone 1; refused "two lines go, one is named" 6
w --base "$H" "$TMP/add.md" --gone 1; refused "a correction that left the wrong fact standing" 6
says "…said" "$OUT" "old one still stands"
printf '%s  \n%s\n%s\n' "$B" "$A" "$A" > "$TMP/order.md"
w --base "$H" "$TMP/order.md"
eq "another order, a trailing blank, a line twice: nothing goes ⇒ written" "$rc" "0"

echo "== a write keeps what it replaced =="
seeded write
VDM_OWNER_SYNC_CHECK="$TMP/unknown" w --base "$H" "$TMP/correct.md" --gone 1 --session abcdef1234
eq "RED: a corrected line, named ⇒ written, exit 0" "$rc" "0"
says "…Syncthing's \"cannot tell\" is said, by this writer's name" "$OUT" "owner-write: Syncthing cannot tell"
same "…the file is the candidate, byte for byte" "$LIVE" "$TMP/correct.md"
eq "RED: …its mode is kept" "$(python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$LIVE")" "0o640"
same "RED: …the replaced version is in history, under the session's tag" "$(find "$HIST" -name 'owner-*-abcdef12.md')" "$TMP/orig.md"
says "…the answer names the line that went" "$OUT" "  gone: $B"
says "…and the size" "$OUT" "of 2000 bytes"
undo=$(printf '%s\n' "$OUT" | sed -n 's/^owner-write: to put it back: //p')
OUT=$(bash -c "${undo:-false}" 2>&1); rc=$?
eq "RED: the printed line runs as it is" "$rc" "0"
same "RED: …and puts the previous version back" "$LIVE" "$TMP/orig.md"

echo "== two files, one history =="
seeded shared; mkdir -p "$HIST"
for i in 1 2 3; do printf 'v%s\n' $i > "$HIST/rules-2026010${i}T000000Z-aaaaaaaa.md"; done
gone=0
for i in 1 2 3 4; do
  { cat "$TMP/orig.md"; printf -- '- Version %s.\n' $i; } > "$TMP/v.md"
  VDM_OWNER_HISTORY_KEEP=2 w --base "$(python3 "$WRITER" --hash)" "$TMP/v.md" --gone $gone --session s$i
  gone=1
done
eq "RED: only the last 2 versions of the facts are kept" "$(kept owner)" "2"
eq "RED: …and none of the layer's went" "$(kept rules)" "3"
printf '## Rule one\n\nThe first rule.\n' > "$DIR/rules.md"
printf '## Rule one\n\nThe first rule, again.\n' > "$TMP/rules.md"
RW="$PLUGIN/scripts/rules-write.py"
VDM_RULES_SYNC_CHECK=off VDM_RULES_HISTORY_KEEP=1 python3 "$RW" --base "$(python3 "$RW" --hash)" "$TMP/rules.md" >/dev/null 2>&1
eq "RED: the layer's writer keeps its last 1" "$(kept rules)" "1"
eq "RED: …and none of the facts' went" "$(kept owner)" "2"

echo "== the first write, and a file that cannot be used =="
home first; w --base absent "$TMP/add.md"
eq "RED: no file yet, nor its directory ⇒ written" "$rc" "0"
same "…the candidate is installed" "$LIVE" "$TMP/add.md"
home first-raced; mkdir -p "$DIR"; VDM_OWNER_SYNC_CHECK="$TMP/neighbour" w --base absent "$TMP/add.md"
eq "RED: …unless another session made it during the checks ⇒ exit 3" "$rc" "3"
eq "…its text stands" "$(cat "$LIVE")" "- A neighbour wrote this."
home dangling; mkdir -p "$DIR"; ln -s "$TMP/gone-volume/owner.md" "$LIVE"
w --base absent "$TMP/add.md"
eq "RED: a link to a file that is not there is not \`absent\` ⇒ exit 2" "$rc" "2"
[ -L "$LIVE" ] && ok "…and the link stands" || bad "…and the link stands"
home dir; mkdir -p "$LIVE"; w --hash
eq "RED: a directory in its place ⇒ exit 2, no traceback" "$rc" "2"
says "…said" "$OUT" "cannot be used"

echo "== wiring =="
[ -x "$WRITER" ] && ok "the writer is executable" || bad "the writer is not executable"
says "RED: the learn skill leads to it" "$(cat "$PLUGIN/skills/learn/SKILL.md")" '"${CLAUDE_PLUGIN_ROOT}/scripts/owner-write.py" --base <fingerprint> <copy>'

printf '\nowner-write: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
