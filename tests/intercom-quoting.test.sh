#!/bin/bash
# intercom-quoting.test.sh — a printed command carries the text it was given.
#
# Field case (2026-11-22, a site's content agent): an outcome sent as
# `reply --done "…"` reached its reader without four dollar amounts. In double
# quotes the shell reads `$145` as a parameter before the script starts, so the
# script gets spoiled text and cannot notice. The examples taught that form, and
# an assistant repeats the form it is shown. Two halves here (crystal
# shell-dollar-in-double-quotes):
#
#   the texts    no example puts free text in double quotes;
#   the output   a line printed with a value already in it is executed, by bash
#                and by zsh, and the value arrives whole — apostrophe, `$`,
#                backquote and double quote included.
#
# No commit anywhere. Run: bash tests/intercom-quoting.test.sh   (exit 0 = all pass)
#
# @see plugins/vdm/scripts/intercom.sh, plugins/vdm/scripts/intercom-identity-check.sh

set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ VDX_HOST CLAUDE_CODE_SESSION_ID TMUX TMUX_PANE 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Overridable, so the suite can be watched go red on a copy of the plugin.
PLUGIN="${VDM_PLUGIN:-$REPO_ROOT/plugins/vdm}"
README="${VDM_README:-$REPO_ROOT/README.md}"
IC="$PLUGIN/scripts/intercom.sh"
HOOK="$PLUGIN/scripts/intercom-identity-check.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }

command -v jq >/dev/null 2>&1 || { printf 'intercom-quoting tests need jq — skipping (0 assertions).\n'; exit 0; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t intercomquoting)
trap 'rm -rf "$TMP"' EXIT
TMP="$(cd "$TMP" && pwd -P)"
export VDM_INTERCOM_ROOT="$TMP/store" HOME="$TMP/home" TMPDIR="$TMP/tmp"
export VDM_INTERCOM_SYNC_CHECK=off   # nor this machine's Syncthing
mkdir -p "$HOME" "$TMPDIR" "$TMP/bin"
# No vdx of this machine, and `intercom` / `/vdm:intercom` as a printed line names them.
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/vdx"
printf '#!/bin/bash\nexec bash "%s" "$@"\n' "$IC" > "$TMP/bin/intercom"
chmod +x "$TMP/bin/vdx" "$TMP/bin/intercom"
export PATH="$TMP/bin:$PATH"

mkrepo() { mkdir -p "$1"; git -C "$1" init -q .; git -C "$1" remote add origin "https://example.com/acme/$2.git"; }

SHELLS="bash"
if command -v zsh >/dev/null 2>&1; then SHELLS="bash zsh"; else printf '  – no zsh here: the printed lines run in bash alone\n'; fi
# run_line <shell> <dir> <line> — a printed line, run as the assistant's shell would.
run_line() {
  local f=""; [ "$1" != zsh ] || f="-f"
  ( cd "$2" && "$1" ${f:+"$f"} -c "$3" 2>&1 )
}
# printed <output> <fixed text> — the first line that holds the text, from it on.
printed() { printf '%s\n' "$1" | grep -F -- "$2" | head -1 | sed -e 's/^[[:space:]]*//'; }

printf '\n[no example teaches double quotes around free text]\n'
scan() { python3 - "$@" <<'PYEOF'
import re, sys
FLAGS = (r"--(?:done|ball|note|question|word|option|waits|work|do|run|title|topic|miss|missed|name|"
         r"describe|leave-notes|owner-word|from-agent|focused)[ =]\s*")
VERBS = r"(?:intercom(?:\.sh)?|/vdm:intercom|`)\s*(?:send|waits|topic|ball-home|describe|resolve)(?: (?:<[^>]*>|%s\S*))?\s+"
n = 0
for path in sys.argv[1:]:
    text = open(path, encoding="utf-8").read()
    for m in re.finditer("(?:%s|%s)" % (FLAGS, VERBS) + r'\\*"(?![$)])[^\n]{0,40}', text):
        n += 1
        print("%s:%d: %s" % (path.rsplit("/", 1)[-1], text[:m.start()].count("\n") + 1, " ".join(m.group().split())))
print("TOTAL %d" % n)
PYEOF
}
for f in "$PLUGIN"/scripts/intercom.sh "$PLUGIN"/scripts/intercom-common.sh "$PLUGIN"/scripts/intercom-reminder.sh \
         "$PLUGIN"/scripts/intercom-midturn.sh "$HOOK" "$PLUGIN/scripts/rules-write.py" \
         "$PLUGIN"/skills/intercom/SKILL.md "$PLUGIN"/skills/intercom/references/*.md \
         "$PLUGIN"/skills/wrap/SKILL.md "$PLUGIN"/skills/learn/SKILL.md "$README"; do
  out="$(scan "$f")"
  # The script's own calls pass titles and marks of its own to cmd_send: code, not examples.
  out="$(printf '%s\n' "$out" | grep -v '^TOTAL' | grep -vE ': --(title|waits) "(\$|the letter )')"
  if [ -z "$out" ]; then ok "$(basename "$(dirname "$f")")/$(basename "$f")"
  else bad "$(basename "$(dirname "$f")")/$(basename "$f")" "in double quotes: $(printf '%s\n' "$out" | head -3 | tr '\n' ';')"; fi
done
printf 'x --done "<what>" y\n' > "$TMP/teaches.md"
case "$(scan "$TMP/teaches.md")" in *'TOTAL 1'*) ok "control: the scan sees one that does" ;; *) bad "control: the scan sees one that does" ;; esac
for t in "$PLUGIN/skills/intercom/SKILL.md" "$IC"; do
  if grep -qF 'ree text goes in single quotes' "$t" && grep -qF "<<'EOF'" "$t"; then ok "RED: $(basename "$t") says what to do with an apostrophe and a \$"
  else bad "RED: $(basename "$t") says what to do with an apostrophe and a \$" "no rule beside the examples"; fi
done

printf '\n[a printed line with a value in it still carries that value]\n'
mkrepo "$TMP/hop-a" hop-a; mkrepo "$TMP/hop-b" hop-b; mkrepo "$TMP/hop-c" hop-c
for r in a b c; do ( cd "$TMP/hop-$r" && bash "$IC" register --name "n$r" --describe "d" >/dev/null 2>&1 ); done
canary="$(cd "$TMP/hop-a" && bash "$IC" resolve nb 2>/dev/null)"
eq "canary: the fixture's agents resolve" "$canary" "hop-b"

i=0
for sh in $SHELLS; do
  i=$((i + 1))
  # `touch` is what a backquote would run; the amount is what `$` would eat.
  evil="it's \$145 for \"$sh\" \`touch $TMP/ran\`"
  for shape in refusal misroute; do
    name="$evil $shape"
    if [ "$shape" = refusal ]; then
      out="$(cd "$TMP/hop-a" && bash "$IC" send "$name" "s$i" 2>&1)"
      line="$(printed "$out" "intercom send" | sed 's/<identity>.*/hop-b/')"
      run_line "$sh" "$TMP/hop-a" "$line" >/dev/null
      eq "RED: $sh: the resend line of an unknown name delivers and records it whole" \
        "$(cd "$TMP/hop-a" && bash "$IC" resolve "$name" 2>/dev/null)" "hop-b"
      eq "RED: $sh: …and the letter keeps the words" \
        "$(jq -nr --arg f "$(sed -n 's/^to_input: //p' "$VDM_INTERCOM_ROOT/hop-b/s$i.md" 2>/dev/null)" '$f | contains("$145")')" "true"
    else
      ( cd "$TMP/hop-b" && bash "$IC" names add "$name" >/dev/null 2>&1 )
      eq "$sh: canary: the name is hop-b's" "$(cd "$TMP/hop-a" && bash "$IC" resolve "$name" 2>/dev/null)" "hop-b"
      out="$(cd "$TMP/hop-a" && bash "$IC" send "$name" "m$i" --to hop-c 2>&1)"
      line="$(printed "$out" "move the name: " | sed 's/.*move the name: //')"
      run_line "$sh" "$TMP/hop-a" "$line" >/dev/null
      eq "RED: $sh: the line that moves a name moves it whole" \
        "$(cd "$TMP/hop-a" && bash "$IC" resolve "$name" 2>/dev/null)" "hop-c"
      for verb in "names add" "register --name"; do
        out="$(cd "$TMP/hop-b" && bash "$IC" $verb "$name" 2>&1)"
        line="$(printed "$out" "intercom names rm" | sed -e 's/.*(\(intercom names rm\)/\1/' -e 's/) or pick another name\.$//' -e 's/)\.$//')"
        run_line "$sh" "$TMP/hop-b" "$line" >/dev/null
        eq "RED: $sh: the removal \`$verb\` names removes it whole" \
          "$(cd "$TMP/hop-a" && bash "$IC" resolve "$name" 2>/dev/null)" ""
        ( cd "$TMP/hop-c" && bash "$IC" names add "$name" >/dev/null 2>&1 )
      done
    fi
  done

  # The default registration of the start line: the README's heading and the folder's
  # name, both the project's own words.
  d="$TMP/it's \$9 $sh"
  mkrepo "$d" "plain-$sh"
  printf '# Don'"'"'t pay $145 — `touch %s/ran` "now"\n' "$TMP" > "$d/README.md"
  ctx="$(cd "$d" && printf '{"session_id":"t","source":"startup"}' | bash "$HOOK" | jq -r '.hookSpecificOutput.additionalContext')"
  line="$(printed "$ctx" "/vdm:intercom register --name" | sed 's|^/vdm:||')"
  run_line "$sh" "$d" "$line" >/dev/null
  reg="$VDM_INTERCOM_ROOT/_registry/plain-$sh.json"
  eq "RED: $sh: the start line's registration keeps the heading whole" \
    "$(jq -r '.description' "$reg" 2>/dev/null)" "Don't pay \$145 — \`touch $TMP/ran\` \"now\""
  eq "RED: $sh: …and the folder's name" "$(jq -r '.names[0]' "$reg" 2>/dev/null)" "it's \$9 $sh"

  # The outcome line a crystal carries, filled in as an assistant does: words in
  # place of the placeholder, the quotes left as printed.
  ( cd "$TMP/hop-b" && printf 'b\n' > "$TMP/b.md" && bash "$IC" send hop-a "brief-$sh" --body "$TMP/b.md" >/dev/null 2>&1 )
  out="$(cd "$TMP/hop-a" && bash "$IC" pickup "brief-$sh" --grow 2>&1)"
  line="$(printed "$out" "intercom reply brief-$sh --done" | sed -e 's/.*\(intercom reply\)/\1/' -e 's/<what was done>/a year is $145, a term $85/' \
          -e 's/<url>/https:\/\/example.com/' -e 's/<who holds[^>]*>/nobody — closed/' -e 's/`*$//')"
  run_line "$sh" "$TMP/hop-a" "$line" >/dev/null
  if grep -qF 'a year is $145, a term $85' "$VDM_INTERCOM_ROOT/hop-b/brief-$sh-outcome.md" 2>/dev/null; then ok "RED: $sh: the outcome line of pickup --grow keeps the amounts"
  else bad "RED: $sh: the outcome line of pickup --grow keeps the amounts" "$(grep -m1 'a year' "$VDM_INTERCOM_ROOT/hop-b/brief-$sh-outcome.md" 2>&1) ← $line"; fi
done
if [ ! -e "$TMP/ran" ]; then ok "RED: no value was run as a command"; else bad "RED: no value was run as a command" "a backquote inside a name or a heading ran"; fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
