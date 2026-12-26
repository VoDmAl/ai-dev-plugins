#!/bin/bash
# intercom-help.test.sh — `--help` to any intercom command is a question: it prints that
# command's part of `help` and changes nothing; and a word that begins with a dash is
# never taken for the letter's name or its addressee.
#
# Field case (crystal tooling-false-signals, #5; 2026-12-25): `send <to> --help` took
# `--help` for the slug, cut the dashes, and laid an empty letter `help` in the
# recipient's inbox, exit 0.
#
# "Nothing changed" is the whole store compared by content, registry included. The
# commands are read from the dispatcher itself, so a new one is covered the day it lands.
#
# No commit anywhere. Run: bash tests/intercom-help.test.sh   (exit 0 = all pass)
#
# @see plugins/vdm/scripts/intercom.sh

set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ VDX_HOST CLAUDE_CODE_SESSION_ID TMUX TMUX_PANE \
      EVAL_VDX_FOCUSED EVAL_VDX_INTERCOM EVAL_VDX_HQ 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Overridable, so the suite can be watched go red on a copy of the plugin.
PLUGIN="${VDM_PLUGIN:-$REPO_ROOT/plugins/vdm}"
IC="$PLUGIN/scripts/intercom.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3"$'\n'"      got: $2" ;; esac; }

command -v jq >/dev/null 2>&1 || { printf 'intercom-help tests need jq — skipping (0 assertions).\n'; exit 0; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t intercomhelp)
trap 'rm -rf "${TMP:?}"' EXIT
TMP="$(cd "$TMP" && pwd -P)"
export VDM_INTERCOM_ROOT="$TMP/store" HOME="$TMP/home" TMPDIR="$TMP/tmp"
export VDM_INTERCOM_SYNC_CHECK=off   # nor this machine's Syncthing
S="$VDM_INTERCOM_ROOT"
mkdir -p "$HOME" "$TMPDIR" "$TMP/bin"
# Every call of vdx is written down: a refused letter wakes nobody.
printf '#!/bin/sh\necho "$@" >> "%s"\nexit 1\n' "$TMP/vdx.log" > "$TMP/bin/vdx"; chmod +x "$TMP/bin/vdx"
export PATH="$TMP/bin:$PATH"

mkrepo() { mkdir -p "$1"; git -C "$1" init -q .; git -C "$1" remote add origin "https://example.com/acme/$2.git"; }
mkrepo "$TMP/alpha" alpha
mkrepo "$TMP/beta" beta
a() { ( cd "$TMP/alpha" && bash "$IC" "$@" 2>&1 ); }
b() { ( cd "$TMP/beta" && bash "$IC" "$@" 2>&1 ); }
a register --name 'the alpha' --describe 'Alpha' >/dev/null
b register --name 'the beta' --describe 'Beta' >/dev/null
printf 'Please count the rows. Run it with --help first.\n' > "$TMP/body.md"
b send alpha brief --title 'Count the rows' --body "$TMP/body.md" >/dev/null
# The very name the old code made of `--help`: a letter that is there to be hit.
b send alpha help --title 'A letter named help' --body "$TMP/body.md" >/dev/null
b send alpha help-ask --title 'And its question' --body "$TMP/body.md" >/dev/null
a send beta mine --title 'Mine' --body "$TMP/body.md" >/dev/null
eq "the canary: letters lie in both inboxes" "$(ls "$S/alpha" "$S/beta" | grep -c '[.]md$')" "4"

snap() { ( cd "$S" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do printf '%s ' "$f"; cksum < "$f"; done ); }
cp -R "$S" "$TMP/keep"
restore() { rm -rf "${TMP:?}/store"; cp -R "$TMP/keep" "$TMP/store"; }
# same <what> <before> — the store is as it was; put back when it is not.
same() { if [ "$(snap)" = "$2" ]; then ok "$1"; else bad "$1" "$(diff <(printf '%s\n' "$2") <(snap) | head -4)"; restore; fi; }
BASE="$(snap)"

# helped <command shown> <args…> — help of that command, exit 0, not a byte changed.
helped() {
  local c="$1" out rc; shift
  out="$(a "$@")"; rc=$?
  if [ "$rc" -eq 0 ] && [[ "$out" == "  intercom $c "* ]] && [ "$(grep '^  intercom ' <<<"$out" | awk '{print $2}' | sort -u)" = "$c" ]; then
    ok "RED: $* prints the help of $c alone, exit 0"
  else bad "RED: $* prints the help of $c alone, exit 0" "rc=$rc: $(printf '%s' "$out" | head -2)"; fi
  same "…and nothing changed" "$BASE"
}
# refused <why> <args…> — non-zero, the reason named, not a byte changed, nobody woken.
refused() {
  local why="$1" out rc; shift
  : > "$TMP/vdx.log"
  out="$(a "$@")"; rc=$?
  says "RED: $*: refused, saying why" "$out" "$why"
  if [ "$rc" -ne 0 ]; then ok "…with a failing exit"; else bad "…with a failing exit" "rc=0"; fi
  same "…nothing changed" "$BASE"
  eq "…and nobody is woken" "$(cat "$TMP/vdx.log")" ""
}

printf '\n[--help alone, to every command the dispatcher knows]\n'
cmds="$(awk '/^case "\$sub" in/ { on = 1 } on && /\) +cmd_/ { s = $1; sub(/\)$/, "", s); print s }' "$IC")"
n="$(grep -c . <<<"$cmds")"
if [ "$n" -ge 25 ]; then ok "the dispatcher is read: $n commands"; else bad "the dispatcher is read" "$n"; fi
while IFS= read -r line; do
  main=""
  for w in ${line//|/ }; do
    # An alias answers with the command it stands for, the one `help` lists.
    [ -n "$main" ] || main="$w"
    helped "$main" "$w" --help
  done
done <<<"$cmds"
helped send send -h

printf '\n[--help where a letter, a name or a value that is no free text stands]\n'
helped send send beta --help
helped send send beta new-letter --help
helped send send beta new-letter --title 'A title' --help
helped send send beta new-letter --at --help
helped reply reply brief --help
helped reply reply brief --done 'x' --ball 'nobody — closed' --help
helped reply reply brief --slug --help
helped ask ask brief --help
helped ask ask brief --question 'Which?' --help
helped step step brief --help
helped answer answer brief --help
helped pickup pickup brief --help
helped take take brief --help
helped release release brief --help
helped claim claim beta --help
helped waits waits beta/mine --help
helped topic topic beta/mine --help
helped ball-home ball-home brief --help

printf '\n[a word with a dash is neither a letter nor an addressee]\n'
refused "unknown option '--colour'" send beta --colour
refused "unknown option '-x'"       send beta -x --title 'T' --body "$TMP/body.md"
refused "unknown option '--title'"  send beta --title 'T'
refused "unknown option '--colour'" send --colour beta
refused "unknown option '--colour'" send --colour slug --to beta
refused "unknown option '--colour'" pickup --colour
refused "unknown option '--help-ask'" pickup --help-ask
refused "unknown option '-x'"       reply brief --done 'x' --ball 'nobody — closed' --slug -x
refused "unknown option '-x'"       ask brief --question 'Which?' --slug -x
refused "unknown option '-x'"       step brief --do 'Look' --slug -x
refused "unknown option '-x'"       answer brief --word 'Yes' --slug -x
refused "reply: "                   reply --colour
refused "ask: "                     ask --colour
refused "unknown subcommand"        frobnicate --help

printf '\n[free text may be any word, --help too]\n'
out="$(a send beta t1 --title --help --body "$TMP/body.md")"
eq "send --title --help: the title" "$(grep -m1 '^# ' "$S/beta/t1.md" 2>/dev/null)" "# --help"
says "…and the body that holds the word goes whole" "$(cat "$S/beta/t1.md" 2>/dev/null)" "Run it with --help first."
a send beta t2 --title 'T' --body "$TMP/body.md" --waits --help >/dev/null
says "send --waits --help" "$(cat "$S/beta/t2.md" 2>/dev/null)" 'waits: "--help"'
a release brief --note --help >/dev/null
says "release --note --help" "$(grep '^deferred:' "$S/alpha/brief.md")" "--help"
a reply brief --done --help --ball --help >/dev/null
says "reply --done --help --ball --help goes out" "$(cat "$S/beta/brief-outcome.md" 2>/dev/null)" "--help"
eq "…and the letter is archived" "$(ls "$S/alpha/_done" 2>/dev/null)" "brief.md"
out="$(a ask help --question --help)"
case "$out" in "  intercom ask "*) bad "ask --question --help is a question asked" "$out" ;; *) ok "ask --question --help is a question asked" ;; esac
out="$(a answer help --word --help)"
says "answer --word --help is a word to check" "$out" "is not a question for the user"
restore

printf '\n[control: what is documented still writes]\n'
a send beta plain --title 'Plain' --body "$TMP/body.md" >/dev/null; rc=$?
eq "send" "$rc $(grep -m1 '^# ' "$S/beta/plain.md")" "0 # Plain"
a reply brief --done 'Counted' --ball 'nobody — closed' >/dev/null; rc=$?
eq "reply" "$rc $(ls "$S/alpha/_done")" "0 brief.md"
a pickup help >/dev/null; rc=$?
eq "pickup" "$rc $(ls "$S/alpha/_done" | tr '\n' ' ')" "0 brief.md help.md "

printf '\nintercom-help: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
